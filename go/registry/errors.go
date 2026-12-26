package registry

import (
	"slices"
	"strings"

	"github.com/go-extras/errx"
)

var (
	ErrNotFound           = errx.NewSentinel("not found")
	ErrCannotDelete       = errx.NewSentinel("cannot delete")
	ErrInvalidConfig      = errx.NewSentinel("invalid config")
	ErrInvalidInput       = errx.NewSentinel("invalid input")
	ErrFieldRequired      = errx.NewSentinel("field required")
	ErrAlreadyExists      = errx.NewSentinel("already exists")
	ErrEmailAlreadyExists = errx.NewSentinel("email already exists")
	ErrSlugAlreadyExists  = errx.NewSentinel("slug already exists")
	ErrBadDataStructure   = errx.NewSentinel("bad data structure")
	ErrDeleted            = errx.NewSentinel("deleted", ErrNotFound)

	// ErrDomainAlreadyExists is returned when a tenant write would give a
	// domain to a second tenant. tenants.domain is unique.
	ErrDomainAlreadyExists = errx.NewSentinel("domain already exists")

	ErrGroupCurrencyNotSet      = errx.NewSentinel("group currency not set")
	ErrInvalidSettingName       = errx.NewSentinel("invalid setting name")
	ErrUserContextRequired      = errx.NewSentinel("user context required")
	ErrResourceLimitExceeded    = errx.NewSentinel("resource limit exceeded")
	ErrConcurrencyLimitExceeded = errx.NewSentinel("concurrency limit exceeded")
	ErrTooManyRequests          = errx.NewSentinel("too many requests")

	// ErrTagInUse signals that a tag still has commodity / file
	// references and DeleteAtomic was invoked with force=false. Returned
	// alongside the populated TagUsage so callers can render the
	// breakdown without a second round-trip. Defined here (not in
	// services) so registry implementations can return it directly from
	// inside the lock-protected delete path.
	ErrTagInUse = errx.NewSentinel("tag is in use")

	// ErrItemTypeInUse signals that items of the group, those in Trash
	// included, still have the item type a delete names, and the delete
	// gave no type to move them to (#2802).
	ErrItemTypeInUse = errx.NewSentinel("item type is in use")

	// ErrLastItemType signals a delete of the only item type of a group. A
	// group always keeps one, so that an item can always be given a type.
	ErrLastItemType = errx.NewSentinel("cannot delete the last item type of a group")

	// ErrUnknownItemType signals an item write whose type is not a slug of
	// one of the group's item types.
	ErrUnknownItemType = errx.NewSentinel("unknown item type")

	// ErrCustomFieldInUse signals a delete of a custom field that items, in
	// Trash or not, have a value for, without consent to delete the values
	// (#2803).
	ErrCustomFieldInUse = errx.NewSentinel("custom field is in use")

	// ErrInvalidCustomFieldValue classifies a CustomFieldValueError: an
	// item write with a custom field value its field refuses, or one for a
	// field the group does not have.
	ErrInvalidCustomFieldValue = errx.NewSentinel("invalid custom field value")

	// ErrItemTypeLimit signals a create in a group that already has
	// models.MaxItemTypesPerGroup item types.
	ErrItemTypeLimit = errx.NewSentinel("the group has the most item types it can keep")

	// ErrLoanAlreadyOpen signals that a commodity already has an open
	// (returned_at IS NULL) loan and the service refused to create a
	// second one. The handler maps it to 409 Conflict so the FE can
	// surface the existing loan instead of stacking duplicates.
	ErrLoanAlreadyOpen = errx.NewSentinel("commodity already has an open loan")

	// ErrLoanAlreadyReturned signals that a return-loan call hit a row
	// whose returned_at is already set. Idempotent return is intentionally
	// NOT supported — the FE should refresh and stop offering the
	// "Mark returned" button when the loan closes.
	ErrLoanAlreadyReturned = errx.NewSentinel("loan already returned")

	// ErrServiceAlreadyOpen signals that a commodity already has an open
	// (returned_at IS NULL) commodity_services row and the service refused
	// to create a second one. Mirrors ErrLoanAlreadyOpen for the service
	// (#1508) sibling feature.
	ErrServiceAlreadyOpen = errx.NewSentinel("commodity already has an open service")

	// ErrServiceAlreadyReturned signals that a return-service call hit a
	// row whose returned_at is already set. Same idempotency stance as
	// ErrLoanAlreadyReturned.
	ErrServiceAlreadyReturned = errx.NewSentinel("service already returned")

	// ErrCommodityAlreadyOut signals that a holding-creating call (start
	// loan or send for service) found a different OPEN holding kind on
	// the same commodity. The service layer enforces this cross-kind
	// invariant so the FE can render a meaningful 409 ("already at Apple
	// Service since 2026-03-12" / "already lent to X since Y") instead of
	// stacking a parallel hold. The companion error message includes the
	// existing holding's kind so the apiserver can hand back the right
	// payload shape.
	ErrCommodityAlreadyOut = errx.NewSentinel("commodity is already out (open loan or service)")

	// ErrMigrationInFlight signals that a currency migration row in
	// pending or running state already exists for the target group, and
	// CurrencyMigrationRegistry.Create refused to insert a second one.
	// At the schema level this is the partial unique index
	// idx_currency_migrations_group_in_flight; at the API layer the
	// apiserver maps this to 409 currency_migration.migration_in_progress.
	ErrMigrationInFlight = errx.NewSentinel("currency migration already in flight for group")

	// ErrAcquisitionAlreadySet signals that the migrationops.SetAcquisition
	// runtime guard refused to overwrite a row whose acquisition_price /
	// acquisition_currency were already set. Indicates a programming
	// error (the worker should only fill on the first Case-A migration);
	// surfaced as a 5xx with this sentinel for diagnosis.
	ErrAcquisitionAlreadySet = errx.NewSentinel("commodity acquisition columns already set; refusing to overwrite")

	// ErrPreviewTokenInvalid signals that VerifyPreviewToken could not
	// validate the HMAC signature (forged, tampered, or signed with a
	// different key). Maps to 422 currency_migration.token_invalid.
	ErrPreviewTokenInvalid = errx.NewSentinel("preview token signature invalid")

	// ErrPreviewTokenExpired signals that the preview token's embedded
	// expiry is in the past. Maps to 409 currency_migration.preview_expired.
	ErrPreviewTokenExpired = errx.NewSentinel("preview token expired")

	// ErrLastOwner signals that DeleteWithMemberInvariants or a user purge
	// refused to remove the only owner row in a group. Mirrors the user-facing
	// invariant in services.ErrLastOwner (which wraps this on its way
	// to the handler). Living at the registry layer lets the
	// transactional delete path return it directly from under the
	// per-group lock without re-classifying through the service.
	// #1652.
	ErrLastOwner = errx.NewSentinel("cannot remove the last owner from a group")

	// ErrGroupNotActive refuses a new member of a group that is being
	// deleted: whoever joins it would lose it moments later.
	ErrGroupNotActive = errx.NewSentinel("group is not active")

	// ErrGroupHasOtherMembers signals that ClaimPrivateGroups refused to
	// mark a group for deletion because somebody else is a member of it.
	ErrGroupHasOtherMembers = errx.NewSentinel("group has other members")

	// ErrUserOwnsContent refuses to delete a user who created content that
	// neither goes with them nor passes to another member of its group.
	ErrUserOwnsContent = errx.NewSentinel("the user still owns content")

	// ErrLastMember signals that DeleteWithMemberInvariants or a user purge
	// refused to drop the group to zero memberships. Defense-in-depth companion
	// to ErrLastOwner: even if the role taxonomy ever drifts and the
	// owner check passes vacuously (e.g. the leaving user lands in a
	// non-owner role on a single-member group), the member-count
	// invariant still blocks the leave. #1652.
	ErrLastMember = errx.NewSentinel("cannot remove the last member from a group")

	// ErrGroupOwnerRequired signals that a GroupActor who is not an owner of
	// the group asked for a change only an owner makes: to make a member an
	// owner, to change the role of an owner, or to remove an owner.
	ErrGroupOwnerRequired = errx.NewSentinel("only an owner can make a member an owner, change the role of an owner, or remove an owner")

	// ErrGroupAdminRequired signals that a GroupActor who is neither an
	// administrator nor an owner of the group asked to manage its members.
	// The routes check the role before the request gets this far, so a caller
	// sees it when their role changed in the meantime.
	ErrGroupAdminRequired = errx.NewSentinel("only an administrator or an owner can manage the members of a group")

	// ErrNotAGroupMember signals that APITokenRegistry.Create refused a
	// token limited to a group its user is not a member of. The check
	// runs under the group's membership lock, so a removal that commits
	// after the service's own membership check still stops the insert.
	ErrNotAGroupMember = errx.NewSentinel("user is not a member of the group")

	// ErrLastSystemAdmin signals that
	// SystemAdminGrantRegistry.RevokeAtomic refused to drop the
	// platform's system-admin count to zero. Defined at the registry
	// layer so both backends (postgres + memory) can return the same
	// sentinel from inside the lock-protected revoke path, and so the
	// CLI / future HTTP callers branch on a single identity. The CLI
	// exposes the override via `--allow-zero`; the HTTP path will never
	// expose it. #1745 / #1784.
	ErrLastSystemAdmin = errx.NewSentinel("cannot revoke the last system administrator")

	// ErrBackofficeUserNotFound is returned by BackofficeUserRegistry
	// lookups when no row matches the supplied id / email. Distinct
	// sentinel from ErrNotFound so callers in the back-office plane
	// (issue #1785) can render messages targeted at platform operators
	// without conflating with regular user/tenant misses.
	ErrBackofficeUserNotFound = errx.NewSentinel("backoffice user not found", ErrNotFound)

	// ErrBackofficeEmailAlreadyExists is returned by
	// BackofficeUserRegistry.Create when the lowercased email collides
	// with an existing row. Email is unique platform-wide for back-office
	// identities (no tenant_id to partition on), so this is the canonical
	// duplicate-create error for that table.
	ErrBackofficeEmailAlreadyExists = errx.NewSentinel("backoffice user email already exists", ErrEmailAlreadyExists)

	// ErrInvalidBackofficeRole is returned by BackofficeUserRegistry.Create
	// / Update when the supplied role is not one of the closed-set values
	// declared on models.BackofficeRole. The model's ValidateWithContext
	// catches this on the happy path; the registry-level check is a
	// defense-in-depth guard for callers that skip model validation.
	ErrInvalidBackofficeRole = errx.NewSentinel("invalid backoffice role")

	// ErrBackofficeRefreshTokenNotFound is returned by
	// BackofficeRefreshTokenRegistry lookups when no row matches the
	// supplied id / hash. Distinct from ErrNotFound so the back-office
	// refresh handler can render a back-office-specific message and so
	// callers branching on the sentinel never confuse a tenant-side
	// refresh-token miss with a back-office one. Wraps ErrNotFound so
	// generic NOT FOUND handlers still match.
	ErrBackofficeRefreshTokenNotFound = errx.NewSentinel("backoffice refresh token not found", ErrNotFound)

	// ErrBackofficeMFASecretNotFound is returned by
	// BackofficeUserMFASecretRegistry lookups when no row matches the
	// supplied back-office user id. Wraps ErrNotFound so generic NOT
	// FOUND handlers still match. The login flow uses this branch to
	// decide whether to issue a 501 (MFAEnforced=true, no secret) vs.
	// a MFA challenge (MFAEnforced=true, secret present).
	ErrBackofficeMFASecretNotFound = errx.NewSentinel("backoffice MFA secret not found", ErrNotFound)

	// ErrDraftRevisionConflict is returned when a draft save or promotion
	// names a revision other than the draft's current one: another tab or
	// device saved the draft in between. The handler maps it to 409 with
	// the current revision so the client can reload instead of overwriting
	// newer input (#2812).
	ErrDraftRevisionConflict = errx.NewSentinel("the draft was changed by another save")

	// ErrRevisionConflict is returned by CommodityRegistry.Update when the
	// context names an expected revision (WithExpectedRevision) and the item
	// has been written since: the caller's edit started from an older state
	// and would undo the change made in between (#2981).
	ErrRevisionConflict = errx.NewSentinel("the item changed since it was read")

	// ErrSettingsConflict is returned by TenantRegistry.SetSettingsKey when
	// the key's stored revision is not the one the caller expected.
	ErrSettingsConflict = errx.NewSentinel("the tenant setting changed since it was read")

	// ErrDraftPromoted is returned when a save, a discard, an attachment or
	// a promotion with another promotion key reaches a draft that has
	// already become an item (#2812).
	ErrDraftPromoted = errx.NewSentinel("the draft has already been turned into an item")

	ErrDeliveryAssetNotFound = errx.NewSentinel("the delivery's asset is missing or in Trash")

	// ErrDraftDiscarded is returned when a save, a promotion, an attachment
	// or a create with its client key reaches a draft whose discard has
	// begun (#2812).
	ErrDraftDiscarded = errx.NewSentinel("the draft is being discarded")

	// ErrIntakeSourceChanged is returned when the intake worker stores the
	// outcome of a scan for a source that has moved on since it was claimed:
	// it was put back in the queue by the stuck sweep and claimed again, or
	// its session was deleted. The outcome is dropped (#2810).
	ErrIntakeSourceChanged = errx.NewSentinel("the intake source changed while it was scanned")

	// ErrFailedJobNotRetryable is returned when a retry reaches a job type
	// that cannot be run again safely, such as a restore that may have
	// written part of its backup (#1307). Such a job can only be discarded.
	ErrFailedJobNotRetryable = errx.NewSentinel("this kind of job cannot be retried")

	// ErrUnknownFailedJobType is returned for a worker type that has no
	// failed-jobs adapter (#1307).
	ErrUnknownFailedJobType = errx.NewSentinel("unknown failed job type")

	// ErrIntakeSourceBusy is returned when a rescan reaches a source that is
	// still waiting for or in a scan, also one canceled while its scan runs
	// (#2810).
	ErrIntakeSourceBusy = errx.NewSentinel("the intake source is waiting for a scan")

	// ErrIntakeSourceHasDrafts is returned when a rescan reaches a source
	// with a product that already has its draft: a rescan would replace the
	// product and leave the draft without it (#2810).
	ErrIntakeSourceHasDrafts = errx.NewSentinel("drafts were already made from the intake source")

	// ErrIntakeCandidateFinished is returned when a review change reaches a
	// detected product that already has its draft (#2810).
	ErrIntakeCandidateFinished = errx.NewSentinel("the detected product already has its draft")

	// ErrIntakeQueueFull is returned when a new intake session would put
	// more of the group's sources in the scan queue than the limit allows
	// (#2810).
	ErrIntakeQueueFull = errx.NewSentinel("the scan queue of the group is full")
)

// RefusedGroupID returns the ID of the group that made UserPurger refuse with
// ErrLastOwner or ErrLastMember, or ClaimPrivateGroups with
// ErrGroupHasOtherMembers. It is the group_id attribute of the error, or ""
// for an error without one.
func RefusedGroupID(err error) string {
	for _, attr := range errx.ExtractAttrs(err) {
		if id, ok := attr.Value.(string); ok && attr.Key == "group_id" {
			return id
		}
	}
	return ""
}

// CustomFieldValueError lists the custom field values of an item write that
// the registries refuse, keyed by field ID: a value its field does not
// accept, a field the group does not have, or a link to an item that is not
// another live item of the group. It matches ErrInvalidCustomFieldValue.
type CustomFieldValueError struct {
	Fields map[string]error
}

func (e *CustomFieldValueError) Error() string {
	ids := make([]string, 0, len(e.Fields))
	for id := range e.Fields {
		ids = append(ids, id)
	}
	slices.Sort(ids)
	parts := make([]string, 0, len(ids))
	for _, id := range ids {
		parts = append(parts, id+": "+e.Fields[id].Error())
	}
	return "invalid custom field values: " + strings.Join(parts, "; ")
}

func (*CustomFieldValueError) Is(target error) bool {
	return target == ErrInvalidCustomFieldValue
}
