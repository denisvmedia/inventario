package services

import (
	"context"
	"errors"
	"log/slog"
	"slices"

	"github.com/go-extras/errx"
	errxtrace "github.com/go-extras/errx/stacktrace"

	"go.5x5.cz/inventario/internal/blobkeys"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// pgForeignKeyViolationCode is the Postgres SQLSTATE returned when a DELETE is
// rejected by a NO ACTION / RESTRICT foreign-key constraint (a child row still
// references the parent). It is the stable wire value across both drivers this
// project links (pgx's *pgconn.PgError and lib/pq's *pq.Error), so the predicate
// below matches it via the shared SQLState() interface rather than importing a
// driver-specific concrete type.
const pgForeignKeyViolationCode = "23503"

// accountDeletionAttempts is how often DeleteAccount goes through its steps
// before it gives up with ErrAccountGroupsChanged. It starts again only when
// a shared group became private in the middle of an attempt, and the next
// attempt deletes that group, so a second attempt is nearly always enough.
const accountDeletionAttempts = 5

var (
	// ErrAccountSoleOwnerOfSharedGroup is returned by DeleteAccount when the
	// user is the only OWNER of a group that still has OTHER members. Erasing
	// the account would leave that shared group ownerless (and therefore
	// undeletable by anyone), so deletion is refused until the user promotes
	// another owner or transfers ownership. Surfaces as 422 auth.delete.last_owner.
	ErrAccountSoleOwnerOfSharedGroup = errx.NewSentinel("cannot delete account: you are the sole owner of a shared group — transfer ownership first")

	// ErrAccountStillOwnsContent is returned by DeleteAccount when the user still
	// owns content (items, files, file links, places, exports) authored in a
	// RETAINED group. Those rows carry a NOT NULL created_by_user_id FK to
	// users(id) and are the user's own, so they are neither purged nor handed
	// over, and the account cannot be erased unilaterally. A row that is
	// handed over (a group the user created, tags, item history, …) counts too
	// when its retained group has no other member to take it. It is raised up-front by the read-only pre-check
	// (abort-before-mutate) and, as a TOCTOU backstop, by the final users-row
	// delete's foreign-key violation. Surfaces as 422 auth.delete.owns_content.
	//
	// The message is intentionally STATIC: it is rendered into the 422 response
	// body, so it must never carry the raw DB error text (which would leak the
	// schema / constraint name). The raw cause is logged, never wrapped in.
	ErrAccountStillOwnsContent = errx.NewSentinel("cannot delete account: you still own content in a shared group that cannot be erased unilaterally")

	// ErrAccountGroupsChanged is returned by DeleteAccount when in each of its
	// attempts another shared group lost its last other member. The account
	// keeps its sign-in methods, its sessions and the memberships in the
	// groups that remain, and the user can ask for the deletion again.
	// Surfaces as 409 auth.delete.groups_changed.
	ErrAccountGroupsChanged = errx.NewSentinel("cannot delete account: your groups changed while it was being deleted, try again")
)

// AccountDeletionService orchestrates the immediate, self-service hard-deletion
// of a single user's account (GDPR right-to-erasure, #2147). It reuses the
// existing per-group purge machinery (#2158/#2095/#2115) rather than
// re-implementing the FK-safe delete order:
//
//  1. CLASSIFY every group the user belongs to:
//     - PRIVATE  (the user is the only member)            -> collect for purge
//     - SOLE-OWNER-OF-SHARED (owner, other members exist,
//     and the user is the only owner)                   -> abort with
//     ErrAccountSoleOwnerOfSharedGroup (delete nothing)
//     - otherwise (co-owner ≥2 owners, or non-owner)      -> leave untouched;
//     the membership row is removed by UserPurger in step 3.
//     1.5. PRE-CHECK content ownership (read-only). If the user authored content in
//     a RETAINED group, or a row to hand over in a RETAINED group with no other
//     member, abort with ErrAccountStillOwnsContent — mutating nothing. When
//     such a group became private after step 1, start again there instead.
//  2. For each PRIVATE group, run GroupPurgeService.purgeGroup (blobs ->
//     GroupPurger -> invites -> location_groups row).
//  3. UserPurger.PurgeUserDependents: deletes the user's auth/identity and
//     personal rows (memberships, invites, item reminders, drafts, saved
//     views, ...) and hands the group rows they created in retained groups
//     (the groups themselves, item history, loans, service records,
//     maintenance, item types, ...) to another member. Every other row that
//     references the user is one the pre-check in step 1.5 refused on. It
//     counts the members of the user's groups again under their locks, and
//     deletes nothing when another member left after step 1: the result is
//     ErrAccountSoleOwnerOfSharedGroup when the user is now the only owner of
//     a group with other members. When the user is now alone in a group, start
//     again at step 1, which finds that group private, so that step 2 deletes
//     it.
//  4. UserRegistry.Delete. A foreign-key violation here (SQLSTATE 23503) means a
//     concurrent request re-created user-owned content after the pre-check (a
//     TOCTOU race) -> ErrAccountStillOwnsContent. Any other error -> 500.
//  5. Delete the stored profile photo, which is not a file row and so is not
//     covered by the group purge.
//
// A deletion that has to start again accountDeletionAttempts times gives up
// with ErrAccountGroupsChanged.
//
// The classify-first / pre-check-first / abort-before-mutating ordering is the
// safety contract: the sole-owner-of-shared and the still-owns-content
// rejections of steps 1 and 1.5 touch nothing. The ones of steps 3 and 4 are
// for what changed since; the private groups are gone by then.
type AccountDeletionService struct {
	factorySet *registry.FactorySet
	purger     *GroupPurgeService
	avatars    *AvatarService
}

// NewAccountDeletionService constructs the orchestrator. The GroupPurgeService
// is reused for the per-group purge sequence; both it and the factory set are
// required. avatars removes the profile photo; nil leaves it in storage.
func NewAccountDeletionService(factorySet *registry.FactorySet, purger *GroupPurgeService, avatars *AvatarService) *AccountDeletionService {
	return &AccountDeletionService{factorySet: factorySet, purger: purger, avatars: avatars}
}

// DeleteAccount hard-deletes the user identified by (tenantID, userID) per the
// sequence documented on AccountDeletionService, and starts it again when a
// shared group became private in the middle. Re-authentication is verified by
// the HTTP handler before this is called; this method owns only the
// classification + purge + delete.
func (s *AccountDeletionService) DeleteAccount(ctx context.Context, tenantID, userID string) error {
	if s.factorySet == nil || s.purger == nil || s.factorySet.UserContentOwnershipChecker == nil {
		return errxtrace.Wrap("AccountDeletionService is not configured", registry.ErrFieldRequired)
	}
	if tenantID == "" {
		return errxtrace.Wrap("tenantID required", registry.ErrFieldRequired)
	}
	if userID == "" {
		return errxtrace.Wrap("userID required", registry.ErrFieldRequired)
	}

	for range accountDeletionAttempts {
		err := s.deleteAccountOnce(ctx, tenantID, userID)
		if !errors.Is(err, registry.ErrLastMember) {
			return err
		}
		slog.InfoContext(ctx, "account deletion: a shared group became private, starting again",
			"user_id", userID, "tenant_id", tenantID, "group_id", registry.RefusedGroupID(err))
	}
	return errxtrace.Classify(ErrAccountGroupsChanged)
}

// deleteAccountOnce goes through the sequence documented on
// AccountDeletionService once. It returns registry.ErrLastMember, with the
// user's sign-in methods and memberships untouched, when the user was left
// alone in a group that step 1 found shared.
func (s *AccountDeletionService) deleteAccountOnce(ctx context.Context, tenantID, userID string) error {
	// 1) Classify the user's memberships. Aborts (touching nothing) when the
	// user is the sole owner of a still-shared group.
	privateGroupIDs, err := s.classifyGroups(ctx, tenantID, userID)
	if err != nil {
		return err
	}

	// 1.5) Up-front content-ownership pre-check (abort BEFORE mutating). The
	// private groups in privateGroupIDs are purged wholesale below, so content
	// there does not block deletion. But any content the user authored in a
	// RETAINED group — or a row to hand over in a RETAINED group that has no
	// other member — carries a NOT NULL FK to users(id) that cannot be orphaned. If any
	// such row exists, refuse the delete now, mutating nothing, rather than
	// discovering it at the final DELETE FROM users (which would leave a
	// half-erased account). This mirrors the abort-before-mutate contract of the
	// sole-owner-of-shared case above. The final-delete FK→sentinel mapping in
	// step 4 remains a backstop for the TOCTOU window between here and there.
	owns, err := s.factorySet.UserContentOwnershipChecker.HasRetainedOwnedContent(ctx, tenantID, userID, privateGroupIDs)
	if err != nil {
		return errxtrace.Wrap("failed to pre-check retained owned content", err)
	}
	if owns {
		return s.ownsContentRefusal(ctx, tenantID, userID, privateGroupIDs)
	}

	// The photo's key lives on the users row, so it is read now, before
	// anything is mutated, and deleted after step 4 drops the row.
	user, err := s.factorySet.UserRegistry.Get(ctx, userID)
	if err != nil {
		return errxtrace.Wrap("failed to load the user", err)
	}
	// The same goes for the personal data export archives: their rows go in
	// step 3, their blobs after step 4.
	exportKeys, err := s.personalDataExportKeys(ctx, userID)
	if err != nil {
		return err
	}

	// 2) Purge each PRIVATE group via the existing per-group sequence.
	for _, gid := range privateGroupIDs {
		group, err := s.factorySet.LocationGroupRegistry.Get(ctx, gid)
		if err != nil {
			return errxtrace.Wrap("failed to load private group for purge", err)
		}
		if err := s.purger.purgeGroup(ctx, group); err != nil {
			return errxtrace.Wrap("failed to purge private group", err)
		}
	}

	// 3) Purge the user's auth/identity dependent rows (and any remaining
	// membership rows in groups left untouched in step 1). ErrLastMember
	// passes through to DeleteAccount, which starts again.
	if err := s.factorySet.UserPurger.PurgeUserDependents(ctx, tenantID, userID); err != nil {
		if errors.Is(err, registry.ErrLastOwner) {
			return errxtrace.Classify(ErrAccountSoleOwnerOfSharedGroup)
		}
		return errxtrace.Wrap("failed to purge user dependents", err)
	}

	// 4) Drop the users row. The up-front pre-check in step 1.5 already refused
	// the delete if the user still owns retained content, so this DELETE should
	// succeed. It remains a TOCTOU backstop: if a concurrent request created
	// user-owned content in a retained group between the pre-check and here, the
	// NOT NULL created_by_user_id FK rejects the DELETE with SQLSTATE 23503 —
	// translate ONLY that to the typed sentinel so the handler returns 422
	// auth.delete.owns_content. Any OTHER error (a transient infra blip, a
	// connection drop) is returned as the wrapped original so the handler maps
	// it to 500 instead of a misleading permanent 422. Crucially, the sentinel's
	// message is STATIC (see ErrAccountStillOwnsContent) and the raw DB error is
	// kept only as a log line — it must never reach the client body, which would
	// leak the schema/constraint name.
	if err := s.factorySet.UserRegistry.Delete(ctx, userID); err != nil {
		if isForeignKeyViolation(err) {
			slog.WarnContext(ctx, "account deletion: users-row delete rejected by FK (still owns content)",
				"user_id", userID, "tenant_id", tenantID, "error", err)
			return errxtrace.Classify(ErrAccountStillOwnsContent)
		}
		return errxtrace.Wrap("failed to delete user row", err)
	}

	// 5) The account is gone, so a photo left behind would be a personal image
	// nobody can see or remove. Best effort: the erasure itself has succeeded.
	if s.avatars != nil && user.AvatarPath != nil {
		s.avatars.DeleteStored(ctx, *user.AvatarPath)
	}
	s.deletePersonalDataExportArchives(ctx, userID, exportKeys)

	return nil
}

// ownsContentRefusal is the answer to a pre-check that found content of the
// user outside of privateGroupIDs. A group that the last other member left
// after the user's groups were classified is private and goes with the
// account, so it is no reason to refuse: the answer is registry.ErrLastMember,
// which starts the deletion again.
func (s *AccountDeletionService) ownsContentRefusal(ctx context.Context, tenantID, userID string, privateGroupIDs []string) error {
	current, err := s.classifyGroups(ctx, tenantID, userID)
	if err != nil {
		return err
	}
	for _, groupID := range current {
		if !slices.Contains(privateGroupIDs, groupID) {
			return errxtrace.Classify(registry.ErrLastMember, errx.Attrs("group_id", groupID, "user_id", userID))
		}
	}
	return errxtrace.Classify(ErrAccountStillOwnsContent)
}

// deletePersonalDataExportArchives deletes the archives of a deleted
// account: a copy of the user's data outlives the account no longer than
// this. Best effort; the export worker's hourly sweep removes any archive a
// failure here leaves behind.
func (s *AccountDeletionService) deletePersonalDataExportArchives(ctx context.Context, userID string, keys []string) {
	for _, key := range keys {
		if err := s.purger.fileService.DeletePhysicalFile(ctx, key); err != nil {
			slog.WarnContext(ctx, "account deletion: failed to delete a personal data export archive",
				"user_id", userID, "error", err)
		}
	}
}

// personalDataExportKeys returns the blob keys of the user's personal data
// export archives (#2177), the deterministic key of every export whatever its
// status: one being built when the account goes still writes there.
func (s *AccountDeletionService) personalDataExportKeys(ctx context.Context, userID string) ([]string, error) {
	if s.factorySet.PersonalDataExportRegistry == nil || s.purger.fileService == nil {
		return nil, nil
	}
	exports, err := s.factorySet.PersonalDataExportRegistry.ListByUserID(ctx, userID)
	if err != nil {
		return nil, errxtrace.Wrap("failed to list personal data exports", err)
	}
	keys := make([]string, 0, len(exports))
	for _, e := range exports {
		// The export's own tenant, not the caller's: a user moved to another
		// tenant may still have an export from before the move.
		keys = append(keys, blobkeys.BuildPersonalDataExportBlobKey(e.TenantID, e.ID))
	}
	return keys, nil
}

// isForeignKeyViolation reports whether err is a Postgres foreign-key violation
// (SQLSTATE 23503). It reads the code through the SQLState() interface that both
// linked drivers expose (pgx *pgconn.PgError, lib/pq *pq.Error), so it stays
// driver-agnostic and pulls in neither concrete type. The memory backend never
// raises this — its Delete is a map operation — so a false here on memory is
// correct (a leftover row is a logic error surfaced as 500, not an FK 422).
func isForeignKeyViolation(err error) bool {
	if err == nil {
		return false
	}
	var sqlStater interface{ SQLState() string }
	if errors.As(err, &sqlStater) {
		return sqlStater.SQLState() == pgForeignKeyViolationCode
	}
	return false
}

// classifyGroups walks every group the user is a member of and returns the IDs
// of the PRIVATE groups (user is the only member) that must be purged. It
// returns ErrAccountSoleOwnerOfSharedGroup, and no IDs, when the user is the
// only owner of a group that still has other members.
func (s *AccountDeletionService) classifyGroups(ctx context.Context, tenantID, userID string) ([]string, error) {
	privateGroupIDs, soleOwnedGroupID, err := ClassifyMemberships(ctx, s.factorySet.GroupMembershipRegistry, tenantID, userID)
	if err != nil {
		return nil, err
	}
	if soleOwnedGroupID != "" {
		return nil, errxtrace.Classify(ErrAccountSoleOwnerOfSharedGroup)
	}
	return privateGroupIDs, nil
}

// ClassifyMemberships walks every group userID is a member of and finds the
// ones that keep the user from being deleted. It returns the groups where the
// user is the only member: self-service account deletion deletes them first,
// and an operator's delete refuses. It stops at the first group where the user
// is the only owner while other members remain, returning its ID as
// soleOwnedGroupID and no private groups: deleting the user would leave that
// group with members and no owner, so both refuse.
func ClassifyMemberships(ctx context.Context, memberships registry.GroupMembershipRegistry, tenantID, userID string) (privateGroupIDs []string, soleOwnedGroupID string, err error) {
	userMemberships, err := memberships.ListByUser(ctx, tenantID, userID)
	if err != nil {
		return nil, "", errxtrace.Wrap("failed to list user memberships", err)
	}

	privateGroupIDs = make([]string, 0, len(userMemberships))
	for _, m := range userMemberships {
		if m == nil || m.GroupID == "" {
			continue
		}

		groupMembers, err := memberships.ListByGroup(ctx, m.GroupID)
		if err != nil {
			return nil, "", errxtrace.Wrap("failed to list group members", err)
		}

		// Re-validate the user's membership against the freshly-listed members:
		// it may have been revoked between ListByUser and ListByGroup. If the
		// user is no longer a member, skip — don't classify (or purge) a group
		// the caller just left.
		current := membershipForUser(groupMembers, userID)
		if current == nil {
			continue
		}

		// PRIVATE group: the user is the only member -> purge the whole group.
		if len(groupMembers) == 1 {
			privateGroupIDs = append(privateGroupIDs, m.GroupID)
			continue
		}

		// Shared group: only block when the user is its SOLE owner. A
		// co-owner (≥2 owners) or a non-owner member leaves the group intact;
		// the membership row is dropped by UserPurger. Use the freshly-read
		// role rather than the (possibly stale) ListByUser row.
		if current.Role != models.GroupRoleOwner {
			continue
		}
		if countOwners(groupMembers) <= 1 {
			return nil, m.GroupID, nil
		}
	}

	return privateGroupIDs, "", nil
}

// membershipForUser returns the membership in members naming userID as the
// member, or nil if the user is not currently a member (e.g. the membership
// was revoked concurrently between ListByUser and ListByGroup).
func membershipForUser(members []*models.GroupMembership, userID string) *models.GroupMembership {
	for _, m := range members {
		if m != nil && m.MemberUserID == userID {
			return m
		}
	}
	return nil
}

// countOwners returns the number of memberships with the owner role.
func countOwners(members []*models.GroupMembership) int {
	ownerCount := 0
	for _, m := range members {
		if m == nil {
			continue
		}
		if m.Role == models.GroupRoleOwner {
			ownerCount++
		}
	}
	return ownerCount
}
