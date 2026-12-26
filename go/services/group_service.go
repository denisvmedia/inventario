package services

import (
	"context"
	"errors"
	"log/slog"
	"os"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/go-extras/errx"
	errxtrace "github.com/go-extras/errx/stacktrace"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

var (
	ErrGroupNotActive = errx.NewSentinel("group is not active")
	ErrLastAdmin      = errx.NewSentinel("cannot remove the last admin from a group")
	ErrLastOwner      = errx.NewSentinel("cannot remove the last owner from a group")
	// ErrLastMember signals that RemoveMember / LeaveGroup refused to
	// drop the group to zero memberships (#1652). Distinct from
	// ErrLastOwner so the FE can render different copy ("you're the
	// last member — delete the group instead" vs. "you're the last
	// owner — transfer ownership first"). Defense-in-depth: even if
	// the role taxonomy drifts so the owner check passes vacuously,
	// the member-count invariant still blocks the leave.
	ErrLastMember        = errx.NewSentinel("cannot remove the last member from a group")
	ErrInviteExpired     = errx.NewSentinel("invite has expired")
	ErrInviteAlreadyUsed = errx.NewSentinel("invite has already been used")
	// ErrInviteNotByEmail is returned when the resend path is called on an
	// invite created via the legacy token-only flow (invitee_email is nil
	// — there's no address to resend to).
	ErrInviteNotByEmail = errx.NewSentinel("invite was not created with an email address")
	// ErrInviteEmailMismatch is returned when an invite was addressed to a
	// specific email (invitee_email != nil, the #1533 email-flow path) and
	// the registering or accepting user's email doesn't match. Legacy
	// copy-paste invites (invitee_email == nil) skip this check — the
	// admin handed the URL to whoever they meant to invite. See #1221.
	ErrInviteEmailMismatch = errx.NewSentinel("user email does not match invitee email on invite")
	// ErrInviteOwnerRole is returned for an invite with the owner role. An
	// invite gives any role below it; an owner makes a member an owner with
	// UpdateMemberRole.
	ErrInviteOwnerRole = errx.NewSentinel("an invite cannot give the owner role")
	ErrAlreadyMember   = errx.NewSentinel("user is already a member of this group")
	ErrNotGroupMember  = errx.NewSentinel("user is not a member of this group")
	ErrNotGroupAdmin   = errx.NewSentinel("user is not an admin of this group")
	// ErrGroupOwnerRequired is returned when a member who is not an owner
	// asks to make a member an owner, to change the role of an owner, or to
	// remove an owner.
	ErrGroupOwnerRequired  = errx.NewSentinel("only an owner can make a member an owner, change the role of an owner, or remove an owner")
	ErrInvalidConfirmation = errx.NewSentinel("invalid deletion confirmation")
	// ErrInvalidPassword is distinct from ErrInvalidConfirmation so the
	// frontend can render different copy ("wrong group name" vs. "wrong
	// password"). See spec #1219 §12.
	ErrInvalidPassword  = errx.NewSentinel("invalid password")
	ErrInviteNotInGroup = errx.NewSentinel("invite does not belong to this group")
	// ErrTooManyGroupMemberships is returned when CreateGroup, AddMember
	// or AcceptInvite would push a user past MaxGroupMembershipsPerUser.
	ErrTooManyGroupMemberships = errx.NewSentinel("user already belongs to the maximum number of groups")
	// ErrTenantMismatch is returned by AdminAddMember when the target
	// user's tenant differs from the group's tenant (#1749). A group
	// membership crosses no tenant boundary: on PostgreSQL the RLS
	// policy on group_memberships keys on tenant_id, so a cross-tenant
	// row would either fail the WITH CHECK clause or — worse, on the
	// in-memory backend — silently violate isolation. The admin
	// add-member path crosses tenants by construction (a system admin
	// is not scoped to one tenant), so the check is explicit here
	// rather than delegated to RLS.
	ErrTenantMismatch = errx.NewSentinel("user and group belong to different tenants")
	// ErrInvalidGroupSection is returned when a list of hidden sections names
	// a section outside models.AllGroupSections.
	ErrInvalidGroupSection = errx.NewSentinel("unknown group section")
)

// GroupOption sets a group setting as CreateGroup or UpdateGroup writes the
// group, in the same write as the rest of the change. UpdateGroup writes only
// the settings registry.GroupDetails carries, so an option for another column
// needs a field there as well.
type GroupOption func(*models.LocationGroup) error

// WithHiddenSections sets the sections the group hides for all its members.
// The list replaces the current one; it is checked against
// models.AllGroupSections and stored without duplicates. Pass no sections to
// show every section.
func WithHiddenSections(sections ...models.GroupSection) GroupOption {
	return func(g *models.LocationGroup) error {
		list := models.GroupSections(sections)
		if err := list.Validate(); err != nil {
			return errxtrace.Classify(ErrInvalidGroupSection, errx.Attrs("hidden_sections", sections, "reason", err.Error()))
		}
		g.HiddenSections = list.Normalize()
		return nil
	}
}

func applyGroupOptions(g *models.LocationGroup, opts []GroupOption) error {
	for _, opt := range opts {
		if err := opt(g); err != nil {
			return err
		}
	}
	return nil
}

// DefaultMaxGroupMembershipsPerUser caps how many groups a single
// user may belong to (#1388). Enforced by CreateGroup / AddMember /
// AcceptInvite — the three paths that mint new memberships. The cap
// applies tenant-wide and includes pending_deletion groups: a group
// holds resources until purged, so it should keep counting against
// the quota until then.
//
// The default of 3 matches the issue thread; runtime callers read it
// via MaxGroupMembershipsPerUser() so the e2e harness (and any
// install that wants a different cap) can override via the
// `INVENTARIO_RUN_MAX_GROUP_MEMBERSHIPS_PER_USER` env var. Setting
// the var to 0 disables the cap entirely — used by the e2e stack
// where parallel tests pile dozens of groups onto the shared admin
// user.
const DefaultMaxGroupMembershipsPerUser = 3

const maxGroupMembershipsEnvVar = "INVENTARIO_RUN_MAX_GROUP_MEMBERSHIPS_PER_USER"

var (
	maxGroupMembershipsOnce  sync.Once
	maxGroupMembershipsValue int
)

// MaxGroupMembershipsPerUser returns the active cap. A return value
// of 0 means the cap is disabled (every membership write skips the
// check). The env var is read once on first call and cached for the
// life of the process.
func MaxGroupMembershipsPerUser() int {
	maxGroupMembershipsOnce.Do(func() {
		raw := os.Getenv(maxGroupMembershipsEnvVar)
		if raw == "" {
			maxGroupMembershipsValue = DefaultMaxGroupMembershipsPerUser
			return
		}
		parsed, err := strconv.Atoi(raw)
		if err != nil || parsed < 0 {
			maxGroupMembershipsValue = DefaultMaxGroupMembershipsPerUser
			return
		}
		maxGroupMembershipsValue = parsed
	})
	return maxGroupMembershipsValue
}

// GroupService handles business logic for location groups, memberships, and invites.
type GroupService struct {
	groupRegistry      registry.LocationGroupRegistry
	membershipRegistry registry.GroupMembershipRegistry
	inviteRegistry     registry.GroupInviteRegistry
	// userRegistry is optional; when nil, EnsureDefaultGroup degrades to a
	// no-op. The auth-aware bootstrap wires it in so CreateGroup, AcceptInvite
	// and RemoveMember can promote a deterministic membership to default for
	// the affected user (#1592). Tests that don't care about the default-group
	// invariant can construct the service without it via NewGroupService.
	userRegistry registry.UserRegistry
}

// NewGroupService creates a new GroupService without default-group auto-promotion.
// Call SetUserRegistry to enable the EnsureDefaultGroup invariant (#1592).
func NewGroupService(
	groupRegistry registry.LocationGroupRegistry,
	membershipRegistry registry.GroupMembershipRegistry,
	inviteRegistry registry.GroupInviteRegistry,
) *GroupService {
	return &GroupService{
		groupRegistry:      groupRegistry,
		membershipRegistry: membershipRegistry,
		inviteRegistry:     inviteRegistry,
	}
}

// SetUserRegistry enables EnsureDefaultGroup auto-promotion (#1592). When set,
// CreateGroup / AcceptInvite / RemoveMember will keep the user's
// default_group_id pointing at one of their memberships whenever possible.
func (s *GroupService) SetUserRegistry(userRegistry registry.UserRegistry) {
	s.userRegistry = userRegistry
}

// CreateGroup creates a new location group and adds the creator as its admin.
// An empty groupCurrency falls back to USD so memory-backed registries (which
// don't apply DB defaults) still produce a valid group — commodity validation
// would otherwise trip on an empty currency. `description` is an optional
// free-form one-liner (issue #1647); the empty string means "no description".
// opts set further settings in the same insert, for example
// WithHiddenSections(models.GroupSectionWarranties) for a group that starts
// with warranties hidden; without them the group hides nothing.
func (s *GroupService) CreateGroup(ctx context.Context, tenantID, userID, name, icon, description string, groupCurrency models.Currency, opts ...GroupOption) (*models.LocationGroup, error) {
	maxMemberships := MaxGroupMembershipsPerUser()
	// Pre-check the cap before creating the group so we don't have to
	// roll back a successful group insert when the user is already at
	// the cap. The hard, race-safe enforcement happens further down in
	// CreateUnderCap when the membership row is actually inserted.
	// `cap == 0` disables the limit (env override; see
	// MaxGroupMembershipsPerUser doc).
	if maxMemberships > 0 {
		count, err := s.membershipRegistry.CountByUser(ctx, tenantID, userID)
		if err != nil {
			return nil, errxtrace.Wrap("failed to count user memberships", err)
		}
		if count >= maxMemberships {
			return nil, errxtrace.Classify(ErrTooManyGroupMemberships)
		}
	}

	slug, err := models.GenerateGroupSlug()
	if err != nil {
		return nil, errxtrace.Wrap("failed to generate group slug", err)
	}

	if groupCurrency == "" {
		groupCurrency = models.Currency("USD")
	}

	group := models.LocationGroup{
		TenantAwareEntityID: models.TenantAwareEntityID{
			TenantID: tenantID,
		},
		Slug:           slug,
		Name:           name,
		Icon:           icon,
		Description:    description,
		Status:         models.LocationGroupStatusActive,
		CreatedBy:      userID,
		GroupCurrency:  groupCurrency,
		HiddenSections: models.GroupSections{},
	}
	if err := applyGroupOptions(&group, opts); err != nil {
		return nil, err
	}

	created, err := s.groupRegistry.Create(ctx, group)
	if err != nil {
		return nil, errxtrace.Wrap("failed to create group", err)
	}

	// Add creator as owner. Post-#1533 the group creator is the sole
	// initial owner — every other role is reachable only via invite or
	// promotion. The two writes aren't wrapped in a single transaction
	// (the registries hold their own DB handles), so if the membership
	// insert fails, compensate by deleting the just-created group —
	// otherwise we'd leak a group with no owner and violate the
	// "≥1 owner per group" invariant.
	membership := models.GroupMembership{
		TenantAwareEntityID: models.TenantAwareEntityID{
			TenantID: tenantID,
		},
		GroupID:      created.ID,
		MemberUserID: userID,
		Role:         models.GroupRoleOwner,
		JoinedAt:     models.DBTime(time.Now()),
	}

	_, overCap, err := s.createMembershipUnderCap(ctx, membership, maxMemberships)
	if overCap {
		// A concurrent CreateGroup beat us to the last seat between the
		// pre-check above and the lock inside CreateUnderCap. Roll back
		// the group we just inserted so the user-visible state matches
		// the cap rejection.
		if delErr := s.groupRegistry.Delete(ctx, created.ID); delErr != nil {
			return nil, errxtrace.Wrap("user hit the group-membership cap (and failed to roll back the group)", delErr)
		}
		return nil, errxtrace.Classify(ErrTooManyGroupMemberships)
	}
	if err != nil {
		if delErr := s.groupRegistry.Delete(ctx, created.ID); delErr != nil {
			return nil, errxtrace.Wrap("failed to create creator membership (and failed to roll back the group)", errors.Join(err, delErr))
		}
		return nil, errxtrace.Wrap("failed to create creator membership", err)
	}

	// Promote the freshly-created membership to the user's default if they
	// don't have a valid one yet (#1592). Failures are logged inside the
	// helper and do not roll back the create — the user can still pick a
	// default later via PATCH /me, and the invariant is restored on the next
	// membership change or by the boot-time backfill.
	s.ensureDefaultGroupBestEffort(ctx, userID)

	return created, nil
}

// GetGroup returns a group by ID.
func (s *GroupService) GetGroup(ctx context.Context, groupID string) (*models.LocationGroup, error) {
	return s.groupRegistry.Get(ctx, groupID)
}

// GetGroupBySlug returns a group by its slug within a tenant.
func (s *GroupService) GetGroupBySlug(ctx context.Context, tenantID, slug string) (*models.LocationGroup, error) {
	return s.groupRegistry.GetBySlug(ctx, tenantID, slug)
}

// UpdateGroup updates group metadata: name, icon and description, plus the
// settings opts carry (WithHiddenSections). `group_currency` is immutable
// here (tracked under #202), the remaining columns are server-managed.
//
// It writes those columns alone, so a deletion, a currency migration or a
// settings change that commits meanwhile is kept. A group that is not active
// gives ErrGroupNotActive.
func (s *GroupService) UpdateGroup(ctx context.Context, groupID, name, icon, description string, opts ...GroupOption) (*models.LocationGroup, error) {
	// The options run on a blank group; the registry writes the settings
	// registry.GroupDetails carries and no other column.
	var settings models.LocationGroup
	if err := applyGroupOptions(&settings, opts); err != nil {
		return nil, err
	}
	details := registry.GroupDetails{Name: name, Icon: icon, Description: description}
	if settings.HiddenSections != nil {
		details.HiddenSections = new(settings.HiddenSections)
	}

	group, applied, err := s.groupRegistry.UpdateDetails(ctx, groupID, details, time.Now())
	if err != nil {
		return nil, err
	}
	if !applied {
		return nil, errxtrace.Classify(ErrGroupNotActive, errx.Attrs("group_id", groupID, "status", group.Status))
	}
	return group, nil
}

// SetHiddenSections replaces the sections the group hides for all its
// members. The list is checked against models.AllGroupSections and stored
// without duplicates; an empty list shows every section. Hiding a section
// keeps its data.
//
// It writes the list alone, so a rename or a deletion that commits meanwhile
// is kept. A group that is not active gives ErrGroupNotActive.
func (s *GroupService) SetHiddenSections(ctx context.Context, groupID string, sections ...models.GroupSection) (*models.LocationGroup, error) {
	var target models.LocationGroup
	if err := WithHiddenSections(sections...)(&target); err != nil {
		return nil, err
	}

	group, applied, err := s.groupRegistry.SetHiddenSections(ctx, groupID, target.HiddenSections, time.Now())
	if err != nil {
		return nil, err
	}
	if !applied {
		return nil, errxtrace.Classify(ErrGroupNotActive, errx.Attrs("group_id", groupID, "status", group.Status))
	}
	return group, nil
}

// InitiateGroupDeletion marks a group as pending_deletion.
// The actual deletion is handled by a background job.
//
// It writes the status alone, so a rename that commits meanwhile cannot undo
// it. A group whose deletion has already started stays as it is and the
// call succeeds.
func (s *GroupService) InitiateGroupDeletion(ctx context.Context, groupID, confirmWord, expectedWord string) error {
	if confirmWord != expectedWord {
		return errxtrace.Classify(ErrInvalidConfirmation)
	}

	group, applied, err := s.groupRegistry.MarkPendingDeletion(ctx, groupID, time.Now())
	if err != nil {
		return err
	}
	if !applied && group.Status != models.LocationGroupStatusPendingDeletion {
		return errxtrace.Classify(ErrGroupNotActive, errx.Attrs("group_id", groupID, "status", group.Status))
	}
	return nil
}

// ListUserGroups returns all active groups the user belongs to. Each returned
// group has its CurrentUserRole populated from the same ListByUser query that
// resolves which groups the user belongs to — no extra round-trip needed for
// /groups consumers that want the role per tile (#1653).
func (s *GroupService) ListUserGroups(ctx context.Context, tenantID, userID string) ([]*models.LocationGroup, error) {
	memberships, err := s.membershipRegistry.ListByUser(ctx, tenantID, userID)
	if err != nil {
		return nil, errxtrace.Wrap("failed to list user memberships", err)
	}

	var groups []*models.LocationGroup
	for _, m := range memberships {
		group, err := s.groupRegistry.Get(ctx, m.GroupID)
		if err != nil {
			// Only swallow NotFound — a membership row can outlive its
			// group during an in-progress deletion. Real errors (DB
			// outage, timeout, etc.) must bubble up instead of being
			// reported as a partial-but-successful list.
			if errors.Is(err, registry.ErrNotFound) {
				continue
			}
			return nil, errxtrace.Wrap("failed to load group for membership", err, errx.Attrs("group_id", m.GroupID))
		}
		if group.IsActive() {
			role := m.Role
			group.CurrentUserRole = &role
			groups = append(groups, group)
		}
	}

	return groups, nil
}

// GetMembership returns a user's membership in a group.
func (s *GroupService) GetMembership(ctx context.Context, groupID, userID string) (*models.GroupMembership, error) {
	return s.membershipRegistry.GetByGroupAndUser(ctx, groupID, userID)
}

// AttachMembersCount populates LocationGroup.MembersCount for a single
// group via an aggregate query. Used by GET /groups/{id} so the sidebar
// (and any other JSON:API consumer) can show `N member(s)` without
// fetching the full members list — see issue #1650.
func (s *GroupService) AttachMembersCount(ctx context.Context, group *models.LocationGroup) error {
	if group == nil {
		return nil
	}
	count, err := s.membershipRegistry.CountByGroup(ctx, group.ID)
	if err != nil {
		return errxtrace.Wrap("failed to count group members", err)
	}
	group.MembersCount = count
	return nil
}

// AttachMembersCounts is the batch variant for GET /groups, populating
// LocationGroup.MembersCount on every group in `groups` with a single
// aggregate round-trip rather than N. Missing group IDs (rows the
// registry returned no count for) are left at zero — see the
// CountByGroups contract.
func (s *GroupService) AttachMembersCounts(ctx context.Context, groups []*models.LocationGroup) error {
	if len(groups) == 0 {
		return nil
	}
	ids := make([]string, 0, len(groups))
	for _, g := range groups {
		if g == nil {
			continue
		}
		ids = append(ids, g.ID)
	}
	counts, err := s.membershipRegistry.CountByGroups(ctx, ids)
	if err != nil {
		return errxtrace.Wrap("failed to count members for groups", err)
	}
	for _, g := range groups {
		if g == nil {
			continue
		}
		g.MembersCount = counts[g.ID]
	}
	return nil
}

// AttachCurrentUserRole populates LocationGroup.CurrentUserRole for a single
// group from the given user's membership in that group. Used by GET /groups/{id}
// so the detail response carries the caller's role without forcing the FE to
// roundtrip the members list (issue #1653). NotFound on the membership lookup
// is swallowed — the realistic case is a race where membership is removed
// concurrently between the requireGroupMember middleware admitting the caller
// and this populate firing; ship a nil role rather than 500.
func (s *GroupService) AttachCurrentUserRole(ctx context.Context, group *models.LocationGroup, tenantID, userID string) error {
	if group == nil {
		return nil
	}
	membership, err := s.membershipRegistry.GetByGroupAndUser(ctx, group.ID, userID)
	if err != nil {
		if errors.Is(err, registry.ErrNotFound) {
			group.CurrentUserRole = nil
			return nil
		}
		return errxtrace.Wrap("failed to load membership for current user", err)
	}
	role := membership.Role
	group.CurrentUserRole = &role
	_ = tenantID // accepted for symmetry with AttachCurrentUserRoles; membership rows are already tenant-scoped via RLS.
	return nil
}

// AttachCurrentUserRoles is the batch variant for GET /groups, populating
// LocationGroup.CurrentUserRole on every group with a single ListByUser
// round-trip rather than N. Groups the user is no longer a member of (a
// race against concurrent removal) are left with a nil role. See issue
// #1653 for the consuming surface (Profile page Groups tab).
func (s *GroupService) AttachCurrentUserRoles(ctx context.Context, groups []*models.LocationGroup, tenantID, userID string) error {
	if len(groups) == 0 {
		return nil
	}
	memberships, err := s.membershipRegistry.ListByUser(ctx, tenantID, userID)
	if err != nil {
		return errxtrace.Wrap("failed to list memberships for current user", err)
	}
	byGroup := make(map[string]models.GroupRole, len(memberships))
	for _, m := range memberships {
		if m == nil {
			continue
		}
		byGroup[m.GroupID] = m.Role
	}
	for _, g := range groups {
		if g == nil {
			continue
		}
		if role, ok := byGroup[g.ID]; ok {
			r := role
			g.CurrentUserRole = &r
		} else {
			g.CurrentUserRole = nil
		}
	}
	return nil
}

// ListMembers returns all members of a group.
func (s *GroupService) ListMembers(ctx context.Context, groupID string) ([]*models.GroupMembership, error) {
	return s.membershipRegistry.ListByGroup(ctx, groupID)
}

// AddMember adds a user to a group with the specified role.
func (s *GroupService) AddMember(ctx context.Context, tenantID, groupID, userID string, role models.GroupRole) (*models.GroupMembership, error) {
	// Check if already a member. Only swallow NotFound — any other error
	// from the registry (DB outage, timeout, etc.) must surface, otherwise
	// we'd silently fall through to create a duplicate membership.
	existing, err := s.membershipRegistry.GetByGroupAndUser(ctx, groupID, userID)
	if err == nil && existing != nil {
		return nil, errxtrace.Classify(ErrAlreadyMember)
	}
	if err != nil && !errors.Is(err, registry.ErrNotFound) {
		return nil, errxtrace.Wrap("failed to look up existing membership", err)
	}

	membership := models.GroupMembership{
		TenantAwareEntityID: models.TenantAwareEntityID{
			TenantID: tenantID,
		},
		GroupID:      groupID,
		MemberUserID: userID,
		Role:         role,
		JoinedAt:     models.DBTime(time.Now()),
	}

	created, overCap, err := s.createMembershipUnderCap(ctx, membership, MaxGroupMembershipsPerUser())
	if overCap {
		return nil, errxtrace.Classify(ErrTooManyGroupMemberships)
	}
	return created, err
}

// AdminAddMember mints a membership on behalf of a system administrator
// (#1749). It is the admin-facing twin of AddMember, with two
// differences that the admin surface requires:
//
//  1. Cross-tenant safety. The system-admin caller is not scoped to a
//     tenant, so the group and the target user are resolved from a
//     cross-tenant registry by the handler and their tenants are passed
//     in explicitly. A mismatch is rejected with ErrTenantMismatch
//     rather than being left for the PostgreSQL RLS WITH CHECK clause
//     (which the in-memory backend does not enforce).
//  2. Membership row tenant. The new row is stamped with groupTenantID
//     (== the target user's tenant once the mismatch check passes), not
//     with whatever tenant the caller happens to sit in.
//
// The membership write still routes through createMembershipUnderCap so
// the per-user cap invariant (ErrTooManyGroupMemberships) stays
// single-sourced — there is no parallel cap code path for admins.
// JoinedAt is a synthetic now(): an admin add is direct, with no invite
// token to carry an acceptance timestamp.
func (s *GroupService) AdminAddMember(
	ctx context.Context,
	groupID, groupTenantID, userID, userTenantID string,
	role models.GroupRole,
) (*models.GroupMembership, error) {
	if groupTenantID != userTenantID {
		return nil, errxtrace.Classify(ErrTenantMismatch)
	}

	// Reject a duplicate up front. Only swallow NotFound — any other
	// registry error must surface, otherwise we'd fall through and try
	// to insert a second membership row.
	existing, err := s.membershipRegistry.GetByGroupAndUser(ctx, groupID, userID)
	if err == nil && existing != nil {
		return nil, errxtrace.Classify(ErrAlreadyMember)
	}
	if err != nil && !errors.Is(err, registry.ErrNotFound) {
		return nil, errxtrace.Wrap("failed to look up existing membership", err)
	}

	membership := models.GroupMembership{
		TenantAwareEntityID: models.TenantAwareEntityID{
			TenantID: groupTenantID,
		},
		GroupID:      groupID,
		MemberUserID: userID,
		Role:         role,
		JoinedAt:     models.DBTime(time.Now()),
	}

	created, overCap, err := s.createMembershipUnderCap(ctx, membership, MaxGroupMembershipsPerUser())
	if overCap {
		return nil, errxtrace.Classify(ErrTooManyGroupMemberships)
	}
	if err != nil {
		return nil, errxtrace.Wrap("failed to create membership", err)
	}

	// Promote the freshly-created membership to the user's default if
	// they don't have a valid one yet (#1592). Best-effort — see
	// ensureDefaultGroupBestEffort.
	s.ensureDefaultGroupBestEffort(ctx, userID)

	return created, nil
}

// RemoveMember removes a user from a group. Enforces two
// independent invariants under a per-group transactional lock
// (#1652, defense-in-depth):
//
//	A) ≥1 owner   — removing the last owner is rejected with
//	   ErrLastOwner. Without an owner no one can delete the group,
//	   transfer ownership, or manage members.
//	B) ≥1 member  — removing the last member of any role is
//	   rejected with ErrLastMember. Catches the case where role data
//	   drifted so the owner check would pass vacuously (e.g. the
//	   sole admin lands in a non-owner role and "leaves" as the
//	   last member). The FE renders this with distinct copy
//	   ("delete the group instead") so the user has a clear path
//	   forward instead of looking at "remove the last owner" advice
//	   that doesn't fit their situation.
//
// The atomic count+delete lives in the registry layer
// (DeleteWithMemberInvariants) so two concurrent leaves on a
// two-member group can't both pass the count check and both commit;
// the registry takes pg_advisory_xact_lock on the group_id (postgres)
// or the shared write lock (memory) around the count+delete.
//
// actor is who removes the member: registry.ActingMember for a user of the
// group, registry.ActingServerAdmin for the back office. The registry reads
// their role under the same lock and refuses with ErrGroupOwnerRequired or
// ErrNotGroupAdmin; registry.GroupActor has the rules.
func (s *GroupService) RemoveMember(ctx context.Context, actor registry.GroupActor, groupID, userID string) error {
	membership, err := s.membershipRegistry.GetByGroupAndUser(ctx, groupID, userID)
	if err != nil {
		if errors.Is(err, registry.ErrNotFound) {
			return errxtrace.Classify(ErrNotGroupMember)
		}
		return errxtrace.Wrap("failed to look up membership", err)
	}

	if err := s.membershipRegistry.DeleteWithMemberInvariants(ctx, actor, membership.ID); err != nil {
		return membershipChangeError(err)
	}

	// Auto-promote a remaining membership to default if the user lost the one
	// they pointed at (#1592). Best-effort — see ensureDefaultGroupBestEffort.
	s.ensureDefaultGroupBestEffort(ctx, userID)
	return nil
}

// membershipChangeError maps the registry's reasons to refuse a removal or a
// role change to the sentinels of this package.
func membershipChangeError(err error) error {
	switch {
	case errors.Is(err, registry.ErrGroupOwnerRequired):
		return errxtrace.Classify(ErrGroupOwnerRequired)
	case errors.Is(err, registry.ErrGroupAdminRequired):
		return errxtrace.Classify(ErrNotGroupAdmin)
	case errors.Is(err, registry.ErrLastOwner):
		return errxtrace.Classify(ErrLastOwner)
	case errors.Is(err, registry.ErrLastMember):
		return errxtrace.Classify(ErrLastMember)
	case errors.Is(err, registry.ErrNotFound):
		return errxtrace.Classify(ErrNotGroupMember)
	default:
		return err
	}
}

// UpdateMemberRole changes a member's role. Enforces the ≥1 owner
// invariant under the SAME per-group lock RemoveMember uses (#1652)
// so a concurrent leave + owner-demotion pair can no longer both
// pass an ownerCount=2 check and both commit, leaving the group
// with zero owners.
//
// actor is who changes the role, as in RemoveMember. Only an owner, or the
// back office, makes a member an owner or changes the role of an owner; the
// registry checks it under the lock.
func (s *GroupService) UpdateMemberRole(ctx context.Context, actor registry.GroupActor, groupID, userID string, newRole models.GroupRole) (*models.GroupMembership, error) {
	membership, err := s.membershipRegistry.GetByGroupAndUser(ctx, groupID, userID)
	if err != nil {
		if errors.Is(err, registry.ErrNotFound) {
			return nil, errxtrace.Classify(ErrNotGroupMember)
		}
		return nil, errxtrace.Wrap("failed to look up membership", err)
	}

	updated, err := s.membershipRegistry.UpdateRoleWithMemberInvariants(ctx, actor, membership.ID, newRole)
	if err != nil {
		return nil, membershipChangeError(err)
	}
	return updated, nil
}

// GetMembershipRole returns the role of the user in the group. Returns
// ErrNotGroupMember when no membership row exists. Used by the role
// middleware to gate request handlers.
func (s *GroupService) GetMembershipRole(ctx context.Context, groupID, userID string) (models.GroupRole, error) {
	m, err := s.membershipRegistry.GetByGroupAndUser(ctx, groupID, userID)
	if err != nil {
		if errors.Is(err, registry.ErrNotFound) {
			return "", errxtrace.Classify(ErrNotGroupMember)
		}
		return "", errxtrace.Wrap("failed to look up membership", err)
	}
	return m.Role, nil
}

// HasRoleAtLeast reports whether the user's role in the group is at
// least minRole. Returns:
//
//   - (true, role, nil)  — user is a member with role >= minRole.
//   - (false, role, nil) — user is a member but their role < minRole;
//     the actual role is returned so callers can branch on tiers.
//   - (false, "",  nil)  — user is NOT a member of the group at all
//     (ErrNotGroupMember was swallowed). Middleware treats this as a
//     plain 403, same as the "below threshold" case.
//   - (false, "",  err)  — registry / infrastructure failure. The
//     middleware surfaces this as 500 rather than 403, mirroring
//     GroupSlugResolverMiddleware, so a DB outage is not silently
//     hidden behind an authorization rejection.
func (s *GroupService) HasRoleAtLeast(ctx context.Context, groupID, userID string, minRole models.GroupRole) (bool, models.GroupRole, error) {
	role, err := s.GetMembershipRole(ctx, groupID, userID)
	if err != nil {
		if errors.Is(err, ErrNotGroupMember) {
			return false, "", nil
		}
		return false, "", err
	}
	return role.AtLeast(minRole), role, nil
}

// IsGroupOwner returns true only when the user's role is exactly
// owner. Use this for ownership-specific gates (delete group).
func (s *GroupService) IsGroupOwner(ctx context.Context, groupID, userID string) bool {
	role, err := s.GetMembershipRole(ctx, groupID, userID)
	if err != nil {
		return false
	}
	return role == models.GroupRoleOwner
}

// ListMembersWithUsers returns the group's memberships joined with the
// user rows so callers can render avatar/name/email without a second
// fetch.
func (s *GroupService) ListMembersWithUsers(ctx context.Context, groupID string) ([]*models.MembershipWithUser, error) {
	return s.membershipRegistry.ListByGroupWithUsers(ctx, groupID)
}

// AdminListMembersWithUsers is the admin-facing twin of
// ListMembersWithUsers (#1756 admin membership editor). It is
// cross-tenant by design: a system administrator is not scoped to a
// tenant, so the membership↔user join routes through the registry's
// explicit RLS-bypass path (ListByGroupWithUsersAdmin) and a group in
// ANY tenant lists fine. By contrast, the non-admin
// ListMembersWithUsers path relies on the normal request authorization
// chain plus the tenant-aware group↔user join; in the Postgres service
// registry it is not DB-layer RLS-scoped. This method is only reachable
// behind the RequireSystemAdmin gate, which is authorization enough for
// the cross-tenant read.
func (s *GroupService) AdminListMembersWithUsers(ctx context.Context, groupID string) ([]*models.MembershipWithUser, error) {
	return s.membershipRegistry.ListByGroupWithUsersAdmin(ctx, groupID)
}

// LeaveGroup removes the current user from a group. Delegates to
// RemoveMember with the user as the actor on their own membership, which
// any role allows, and which enforces the ≥1 owner invariant — leaving as
// the sole owner is rejected with ErrLastOwner. Other members can leave
// freely.
func (s *GroupService) LeaveGroup(ctx context.Context, groupID, userID string) error {
	return s.RemoveMember(ctx, registry.ActingMember(userID), groupID, userID)
}

// CreateInvite is the legacy entry point — token-only invite, role
// defaults to user. New callers should use CreateInviteWithEmail and
// pass an explicit role. Kept here so existing callers keep building.
func (s *GroupService) CreateInvite(ctx context.Context, tenantID, groupID, createdByUserID string, expiresIn time.Duration) (*models.GroupInvite, error) {
	return s.CreateInviteWithEmail(ctx, tenantID, groupID, createdByUserID, models.GroupRoleUser, nil, expiresIn)
}

// CreateInviteWithEmail generates an invite that grants `role` on
// acceptance. When inviteeEmail is non-nil the invite is treated as an
// email-flow invite — the handler is expected to call the EmailService
// after a successful create. inviteeEmail stays nil for the legacy
// copy-paste-token path so admins can invite users without email.
// The owner role is refused with ErrInviteOwnerRole.
func (s *GroupService) CreateInviteWithEmail(
	ctx context.Context,
	tenantID, groupID, createdByUserID string,
	role models.GroupRole,
	inviteeEmail *string,
	expiresIn time.Duration,
) (*models.GroupInvite, error) {
	if expiresIn <= 0 {
		expiresIn = models.DefaultInviteExpiry
	}
	if role == "" {
		role = models.GroupRoleUser
	}
	if role == models.GroupRoleOwner {
		return nil, errxtrace.Classify(ErrInviteOwnerRole)
	}

	token, err := models.GenerateInviteToken()
	if err != nil {
		return nil, errxtrace.Wrap("failed to generate invite token", err)
	}

	invite := models.GroupInvite{
		TenantAwareEntityID: models.TenantAwareEntityID{
			TenantID: tenantID,
		},
		GroupID:      groupID,
		Token:        token,
		CreatedBy:    createdByUserID,
		ExpiresAt:    models.DBTime(time.Now().Add(expiresIn)),
		Role:         role,
		InviteeEmail: inviteeEmail,
	}

	return s.inviteRegistry.Create(ctx, invite)
}

// ResendInvite refreshes the invite's token + expiry so the email
// flow can issue a new link. The original invite row is mutated in
// place (same ID); a fresh token replaces the old one because the old
// one may have leaked. Returns ErrInviteNotByEmail when the invite has
// no invitee_email (the legacy token-only flow has nothing to resend
// — admins can just create a fresh invite or copy the URL again).
// Returns ErrInviteAlreadyUsed when the invite was already accepted.
// Returns ErrInviteNotInGroup when the invite belongs to a different
// group than the URL claims. Returns ErrInviteOwnerRole when the invite
// has the owner role, because nobody could accept it.
func (s *GroupService) ResendInvite(ctx context.Context, groupID, inviteID string, expiresIn time.Duration) (*models.GroupInvite, error) {
	if expiresIn <= 0 {
		expiresIn = models.DefaultInviteExpiry
	}

	invite, err := s.inviteRegistry.Get(ctx, inviteID)
	if err != nil {
		return nil, err
	}
	if invite.GroupID != groupID {
		return nil, errxtrace.Classify(ErrInviteNotInGroup)
	}
	if invite.IsUsed() {
		return nil, errxtrace.Classify(ErrInviteAlreadyUsed)
	}
	if invite.InviteeEmail == nil {
		return nil, errxtrace.Classify(ErrInviteNotByEmail)
	}
	if invite.Role == models.GroupRoleOwner {
		return nil, errxtrace.Classify(ErrInviteOwnerRole)
	}

	token, err := models.GenerateInviteToken()
	if err != nil {
		return nil, errxtrace.Wrap("failed to generate invite token", err)
	}

	invite.Token = token
	invite.ExpiresAt = models.DBTime(time.Now().Add(expiresIn))
	return s.inviteRegistry.Update(ctx, *invite)
}

// GetInviteInfo returns invite details (for display to the invitee).
func (s *GroupService) GetInviteInfo(ctx context.Context, token string) (*models.GroupInvite, *models.LocationGroup, error) {
	invite, err := s.inviteRegistry.GetByToken(ctx, token)
	if err != nil {
		return nil, nil, err
	}

	group, err := s.groupRegistry.Get(ctx, invite.GroupID)
	if err != nil {
		return nil, nil, errxtrace.Wrap("failed to get group for invite", err)
	}

	return invite, group, nil
}

// AcceptInvite accepts an invite link, creating a membership for the user.
// expectedTenantID is the tenant of the authenticated caller — it must match
// the invite's tenant, otherwise we'd create a cross-tenant membership (which
// in memory silently violates isolation and on PostgreSQL fails RLS with a
// confusing error).
//
// When the invite was created with an invitee_email (the #1533 email-flow
// path), userEmail must match invitee_email case-insensitively; otherwise
// ErrInviteEmailMismatch is returned. Legacy token-only invites
// (invitee_email == nil) ignore userEmail — the admin handed the URL to
// whoever they meant to invite. See #1221.
func (s *GroupService) AcceptInvite(ctx context.Context, token, userID, userEmail, expectedTenantID string) (*models.GroupMembership, error) {
	invite, err := s.inviteRegistry.GetByToken(ctx, token)
	if err != nil {
		return nil, err
	}

	if err := validateInviteForAccept(invite, userEmail, expectedTenantID); err != nil {
		return nil, err
	}

	// Check if already a member. Distinguish real failures from NotFound.
	existing, err := s.membershipRegistry.GetByGroupAndUser(ctx, invite.GroupID, userID)
	if err == nil && existing != nil {
		return nil, errxtrace.Classify(ErrAlreadyMember)
	}
	if err != nil && !errors.Is(err, registry.ErrNotFound) {
		return nil, errxtrace.Wrap("failed to look up existing membership", err)
	}

	// The registry refuses a group that is being deleted when it creates the
	// membership. Asking here as well keeps the invite unused.
	group, err := s.groupRegistry.Get(ctx, invite.GroupID)
	if err != nil {
		return nil, errxtrace.Wrap("failed to get group for invite", err)
	}
	if !group.IsActive() {
		return nil, errxtrace.Classify(ErrGroupNotActive, errx.Attrs("group_id", group.ID, "status", group.Status))
	}

	maxMemberships := MaxGroupMembershipsPerUser()
	// Pre-check the cap before consuming the invite — a CAS that
	// succeeds but cannot create a membership is an audit surprise (the
	// invite looks "used" with no member to show for it). The hard,
	// race-safe enforcement happens in CreateUnderCap below; this
	// fast-fail path keeps invites unused on the obvious "user is
	// already at the cap" case. `cap == 0` disables the limit (env
	// override; see MaxGroupMembershipsPerUser doc).
	if maxMemberships > 0 {
		count, err := s.membershipRegistry.CountByUser(ctx, expectedTenantID, userID)
		if err != nil {
			return nil, errxtrace.Wrap("failed to count user memberships", err)
		}
		if count >= maxMemberships {
			return nil, errxtrace.Classify(ErrTooManyGroupMemberships)
		}
	}

	// Atomically mark the invite as used via compare-and-swap. Two concurrent
	// accept requests both pass the IsUsed check above, but only one wins the
	// CAS here — the other gets (false, nil) and is rejected with
	// ErrInviteAlreadyUsed, preventing double-redemption.
	now := models.DBTime(time.Now())
	won, err := s.inviteRegistry.MarkUsed(ctx, invite.ID, userID, now)
	if err != nil {
		return nil, errxtrace.Wrap("failed to mark invite as used", err)
	}
	if !won {
		return nil, errxtrace.Classify(ErrInviteAlreadyUsed)
	}

	// Create membership using the role recorded on the invite. Legacy
	// invites (created before #1533) carry Role = "" via the DB
	// default — fall back to user-tier so they keep working unchanged.
	// validateInviteForAccept has refused the owner role.
	role := invite.Role
	if role == "" {
		role = models.GroupRoleUser
	}
	membership := models.GroupMembership{
		TenantAwareEntityID: models.TenantAwareEntityID{
			TenantID: invite.TenantID,
		},
		GroupID:      invite.GroupID,
		MemberUserID: userID,
		Role:         role,
		JoinedAt:     now,
	}

	created, overCap, err := s.createMembershipUnderCap(ctx, membership, maxMemberships)
	if overCap || err != nil {
		// Best-effort compensating revert of the invite. We can't
		// fully unwind without transactions across registries; surface
		// the primary failure plus any revert error in errors.Join.
		invite.UsedBy = nil
		invite.UsedAt = nil
		_, revertErr := s.inviteRegistry.Update(ctx, *invite)
		if overCap {
			if revertErr != nil {
				return nil, errxtrace.Wrap("user hit the group-membership cap (and failed to revert invite to unused)", revertErr)
			}
			return nil, errxtrace.Classify(ErrTooManyGroupMemberships)
		}
		if revertErr != nil {
			return nil, errxtrace.Wrap("failed to create membership (and failed to revert invite to unused)", errors.Join(err, revertErr))
		}
		return nil, errxtrace.Wrap("failed to create membership", err)
	}

	// Promote the freshly-created membership to the user's default if they
	// don't have a valid one yet (#1592). Best-effort — see
	// ensureDefaultGroupBestEffort.
	s.ensureDefaultGroupBestEffort(ctx, userID)

	return created, nil
}

// validateInviteForAccept enforces the pre-redemption invariants of the
// AcceptInvite flow:
//
//   - tenant match (cross-tenant tokens are masked as not-found so we
//     don't leak the distinction);
//   - invite is not expired;
//   - invite is not already used;
//   - invite does not have the owner role, whatever is stored: only an
//     owner makes a member an owner, and an invite is accepted without one;
//   - #1221: if the invite carries an invitee_email (the #1533
//     email-flow path), the accepting user's email must match it after
//     trim + case-insensitive normalization. Legacy token-only invites
//     (invitee_email == nil) bypass the email check — the admin
//     vouched for whoever they handed the URL to. An invitee_email
//     that normalizes to the empty string (only possible via a direct
//     registry write — the JSON-API binder in createInvite rejects
//     whitespace-only input) is unconditionally rejected: even a
//     caller whose userEmail also normalizes to "" must not match,
//     otherwise a malformed invite would be redeemable for any
//     blank-email caller.
//
// Extracted as a free function so AcceptInvite stays under the gocyclo
// budget while keeping every rejection sentinel grep-friendly.
func validateInviteForAccept(invite *models.GroupInvite, userEmail, expectedTenantID string) error {
	if invite.TenantID != expectedTenantID {
		return errxtrace.Classify(registry.ErrNotFound, errx.Attrs("entity_type", "GroupInvite"))
	}
	if invite.IsExpired() {
		return errxtrace.Classify(ErrInviteExpired)
	}
	if invite.IsUsed() {
		return errxtrace.Classify(ErrInviteAlreadyUsed)
	}
	if invite.Role == models.GroupRoleOwner {
		return errxtrace.Classify(ErrInviteOwnerRole)
	}
	if invite.InviteeEmail == nil {
		return nil
	}
	inviteEmail := strings.ToLower(strings.TrimSpace(*invite.InviteeEmail))
	caller := strings.ToLower(strings.TrimSpace(userEmail))
	// Fail closed on a whitespace-only invitee_email: even if the
	// caller also normalizes to empty, an empty == empty match would
	// silently redeem a malformed invite. The JSON-API binder in
	// createInvite already rejects whitespace input, so reaching this
	// branch implies a direct registry write (or future bypass) — we
	// refuse to redeem it.
	if inviteEmail == "" || inviteEmail != caller {
		return errxtrace.Classify(ErrInviteEmailMismatch)
	}
	return nil
}

// RevokeInviteForGroup verifies the invite belongs to the given group, then deletes it.
// It returns ErrInviteNotInGroup if the invite exists but belongs to a different group.
func (s *GroupService) RevokeInviteForGroup(ctx context.Context, groupID, inviteID string) error {
	invite, err := s.inviteRegistry.Get(ctx, inviteID)
	if err != nil {
		return err
	}

	if invite.GroupID != groupID {
		return errxtrace.Classify(ErrInviteNotInGroup)
	}

	if invite.IsUsed() {
		return errxtrace.Classify(ErrInviteAlreadyUsed, errx.Attrs("detail", "cannot revoke a used invite"))
	}

	return s.inviteRegistry.Delete(ctx, inviteID)
}

// ListActiveInvites returns all non-expired, unused invites for a group.
func (s *GroupService) ListActiveInvites(ctx context.Context, groupID string) ([]*models.GroupInvite, error) {
	return s.inviteRegistry.ListActiveByGroup(ctx, groupID)
}

// IsGroupMember checks if a user is a member of a group. Any error (including
// transient registry failures) is treated as "not a member" — callers that
// need to distinguish a legitimate non-membership from an infrastructure error
// should use CheckGroupMembership instead.
func (s *GroupService) IsGroupMember(ctx context.Context, groupID, userID string) bool {
	_, err := s.membershipRegistry.GetByGroupAndUser(ctx, groupID, userID)
	return err == nil
}

// CheckGroupMembership returns (isMember, err). isMember is true only when a
// membership row exists. err is non-nil only for unexpected/transient failures
// — a missing membership is returned as (false, nil). Use this in HTTP
// middleware so that DB outages surface as 5xx instead of being masked as 403.
func (s *GroupService) CheckGroupMembership(ctx context.Context, groupID, userID string) (bool, error) {
	_, err := s.membershipRegistry.GetByGroupAndUser(ctx, groupID, userID)
	if err == nil {
		return true, nil
	}
	if errors.Is(err, registry.ErrNotFound) {
		return false, nil
	}
	return false, err
}

// IsGroupAdmin checks if a user is an admin of a group.
func (s *GroupService) IsGroupAdmin(ctx context.Context, groupID, userID string) bool {
	membership, err := s.membershipRegistry.GetByGroupAndUser(ctx, groupID, userID)
	if err != nil {
		return false
	}
	return membership.IsAdmin()
}

// EnsureDefaultGroup enforces the #1592 invariant on a single user. See
// EnsureUserDefaultGroup for the full description; this method is the
// service-bound shortcut that uses the GroupService's wired registries.
func (s *GroupService) EnsureDefaultGroup(ctx context.Context, userID string) error {
	if s.userRegistry == nil {
		return errxtrace.Wrap("EnsureDefaultGroup called without a UserRegistry", registry.ErrFieldRequired)
	}
	return EnsureUserDefaultGroup(ctx, s.userRegistry, s.membershipRegistry, userID)
}

// EnsureUserDefaultGroup is the package-level helper that enforces the #1592
// invariant:
//
//	default_group_id is NULL only when the user has zero memberships.
//	As soon as the user has ≥1 membership, exactly one of them is the
//	default.
//
// If default_group_id already points at a current membership, this is a
// no-op. Otherwise:
//   - with ≥1 membership, the deterministic earliest joined_at (ties broken
//     by group_id ascending) is promoted;
//   - with zero memberships, default_group_id is cleared.
//
// Exposed as a free function so the group-purge worker can run it without
// constructing a full GroupService.
func EnsureUserDefaultGroup(ctx context.Context, users registry.UserRegistry, memberships registry.GroupMembershipRegistry, userID string) error {
	if users == nil {
		return errxtrace.Wrap("EnsureUserDefaultGroup called without a UserRegistry", registry.ErrFieldRequired)
	}
	if memberships == nil {
		return errxtrace.Wrap("EnsureUserDefaultGroup called without a GroupMembershipRegistry", registry.ErrFieldRequired)
	}
	if userID == "" {
		return errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "userID"))
	}

	user, err := users.Get(ctx, userID)
	if err != nil {
		return errxtrace.Wrap("failed to load user", err)
	}

	rows, err := memberships.ListByUser(ctx, user.TenantID, userID)
	if err != nil {
		return errxtrace.Wrap("failed to list memberships", err)
	}

	chosen := pickDefaultMembership(rows)

	switch {
	case chosen == nil:
		if user.DefaultGroupID == nil {
			return nil
		}
		user.DefaultGroupID = nil
	case user.DefaultGroupID != nil && membershipExistsForGroup(rows, *user.DefaultGroupID):
		return nil
	default:
		groupID := chosen.GroupID
		user.DefaultGroupID = &groupID
	}

	if _, err := users.UpdateFields(ctx, *user, registry.UserFieldDefaultGroupID); err != nil {
		return errxtrace.Wrap("failed to persist default_group_id", err)
	}
	return nil
}

// ensureDefaultGroupBestEffort runs EnsureDefaultGroup, logs any error, and
// returns to the caller. Used in CreateGroup / AcceptInvite / RemoveMember
// where the primary write has already succeeded — we don't want a transient
// registry blip to surface as a 5xx after the membership is real, because the
// next interaction (or the boot-time backfill) will re-establish the
// invariant. The slog warning makes the silent swallow observable in
// production logs so the operator can spot a hot loop of failed promotions.
func (s *GroupService) ensureDefaultGroupBestEffort(ctx context.Context, userID string) {
	if s.userRegistry == nil {
		return
	}
	if err := s.EnsureDefaultGroup(ctx, userID); err != nil {
		slog.WarnContext(ctx, "failed to reconcile default_group_id (best-effort)",
			"user_id", userID,
			"error", err,
		)
	}
}

// pickDefaultMembership picks the deterministic membership to promote: the
// earliest joined_at, ties broken by ascending group_id. Returns nil if the
// slice is empty.
func pickDefaultMembership(memberships []*models.GroupMembership) *models.GroupMembership {
	if len(memberships) == 0 {
		return nil
	}
	candidates := make([]*models.GroupMembership, 0, len(memberships))
	for _, m := range memberships {
		if m == nil {
			continue
		}
		candidates = append(candidates, m)
	}
	if len(candidates) == 0 {
		return nil
	}
	sort.Slice(candidates, func(i, j int) bool {
		if !candidates[i].JoinedAt.Equal(candidates[j].JoinedAt) {
			return candidates[i].JoinedAt.Before(candidates[j].JoinedAt)
		}
		return candidates[i].GroupID < candidates[j].GroupID
	})
	return candidates[0]
}

// membershipExistsForGroup is true when any membership row points at groupID.
func membershipExistsForGroup(memberships []*models.GroupMembership, groupID string) bool {
	for _, m := range memberships {
		if m != nil && m.GroupID == groupID {
			return true
		}
	}
	return false
}

// MaxGroupMembershipsPerUser cap enforcement
//
// The cap is enforced at the membership-write boundary (registry's
// CreateUnderCap), not in this service file: putting the count + insert
// in the same DB transaction with a per-(tenant, user) advisory lock
// closes the time-of-check-to-time-of-use window two concurrent
// CreateGroup / AddMember / AcceptInvite calls would otherwise exploit.
//
// CreateGroup / AcceptInvite still pre-check via CountByUser so we
// don't pay a group insert + delete (or invite CAS + revert) on the
// hot "user is already at the cap" rejection. Pending-deletion groups
// still count toward the cap: a group holds resources (and the user's
// seat) until the purge worker removes the row.

// createMembershipUnderCap routes the membership write through the
// registry's atomic cap path, or — when the cap is disabled (`cap
// <= 0`) — falls back to a plain Create so the e2e harness and any
// install with no per-user limit can mint memberships freely.
//
// The registry refuses a group whose deletion has started, under the lock
// that starts it, and this returns ErrGroupNotActive for it.
func (s *GroupService) createMembershipUnderCap(ctx context.Context, membership models.GroupMembership, maxMemberships int) (*models.GroupMembership, bool, error) {
	var (
		created *models.GroupMembership
		overCap bool
		err     error
	)
	if maxMemberships <= 0 {
		created, err = s.membershipRegistry.Create(ctx, membership)
	} else {
		created, overCap, err = s.membershipRegistry.CreateUnderCap(ctx, membership, maxMemberships)
	}
	if errors.Is(err, registry.ErrGroupNotActive) {
		return nil, false, errxtrace.Classify(ErrGroupNotActive, errx.Attrs("group_id", membership.GroupID))
	}
	return created, overCap, err
}
