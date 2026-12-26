package memory

import (
	"context"
	"errors"
	"slices"
	"time"

	"github.com/go-extras/errx"
	errxtrace "github.com/go-extras/errx/stacktrace"
	"github.com/google/uuid"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

var _ registry.GroupMembershipRegistry = (*GroupMembershipRegistry)(nil)

type baseGroupMembershipRegistry = Registry[models.GroupMembership, *models.GroupMembership]

type GroupMembershipRegistry struct {
	*baseGroupMembershipRegistry
	// userRegistry, when set, allows ListByGroupWithUsers to resolve the
	// joined user rows. The memory backend has no SQL JOIN to use, so it
	// needs a reference to look users up. Tests that construct the
	// registry directly (without going through NewFactorySet) and don't
	// exercise the join can leave this nil — ListByGroupWithUsers will
	// return memberships with a nil User field, mirroring "row missing
	// from join" semantics rather than panicking.
	userRegistry registry.UserRegistry
	// groups, when set, is where Create and CreateUnderCap read the status of
	// the group and ClaimPrivateGroups changes it. Its lock is only taken
	// while this registry's lock is held, never the other way around. A
	// registry constructed on its own, as in tests, adds members to any group.
	groups *LocationGroupRegistry
	// departure removes what a member leaves behind in the group, set by
	// setMemberDeparture; nil leaves it.
	departure *memberDeparture
}

// setMemberDeparture wires the cleanup DeleteWithMemberInvariants runs
// after it deletes a membership.
func (r *GroupMembershipRegistry) setMemberDeparture(d *memberDeparture) {
	r.departure = d
}

func NewGroupMembershipRegistry() *GroupMembershipRegistry {
	return &GroupMembershipRegistry{
		baseGroupMembershipRegistry: NewRegistry[models.GroupMembership, *models.GroupMembership](),
	}
}

// SetUserRegistry wires the user registry used by ListByGroupWithUsers.
// Called by NewFactorySet once both registries exist; safe to skip in
// targeted tests that don't touch the join path.
func (r *GroupMembershipRegistry) SetUserRegistry(u registry.UserRegistry) {
	r.userRegistry = u
}

// SetLocationGroupRegistry wires the registry of the groups the memberships
// belong to. Called by NewFactorySet.
func (r *GroupMembershipRegistry) SetLocationGroupRegistry(groups *LocationGroupRegistry) {
	r.groups = groups
}

// Create adds a member to an active group.
func (r *GroupMembershipRegistry) Create(ctx context.Context, membership models.GroupMembership) (*models.GroupMembership, error) {
	r.lock.Lock()
	defer r.lock.Unlock()

	if err := r.checkGroupActiveLocked(ctx, membership.GroupID); err != nil {
		return nil, err
	}
	membership.SetID(uuid.New().String())
	return r.createLocked(ctx, membership)
}

// checkGroupActiveLocked refuses a new member of a group that is being
// deleted or is gone. The caller holds r.lock, as ClaimPrivateGroups does
// while it counts the members and changes the status.
func (r *GroupMembershipRegistry) checkGroupActiveLocked(ctx context.Context, groupID string) error {
	if r.groups == nil {
		return nil
	}
	group, err := r.groups.Get(ctx, groupID)
	if err != nil {
		return errxtrace.Wrap("failed to check the status of the group", err, errx.Attrs("group_id", groupID))
	}
	if !group.IsActive() {
		return errxtrace.Classify(registry.ErrGroupNotActive, errx.Attrs("group_id", groupID, "status", group.Status))
	}
	return nil
}

// ClaimPrivateGroups counts the members and changes the status of the groups
// under the registry lock (see
// registry.GroupMembershipRegistry.ClaimPrivateGroups).
func (r *GroupMembershipRegistry) ClaimPrivateGroups(ctx context.Context, tenantID, userID string, groupIDs []string) error {
	if tenantID == "" || userID == "" {
		return registry.ErrFieldRequired
	}
	r.lock.Lock()
	defer r.lock.Unlock()

	for pair := r.items.Oldest(); pair != nil; pair = pair.Next() {
		m := pair.Value
		if m.MemberUserID != userID && slices.Contains(groupIDs, m.GroupID) {
			return errxtrace.Classify(registry.ErrGroupHasOtherMembers, errx.Attrs("group_id", m.GroupID, "user_id", userID))
		}
	}
	if r.groups == nil {
		return nil
	}
	for _, groupID := range groupIDs {
		if _, _, err := r.groups.MarkPendingDeletion(ctx, groupID, time.Now()); err != nil && !errors.Is(err, registry.ErrNotFound) {
			return err
		}
	}
	return nil
}

func (r *GroupMembershipRegistry) GetByGroupAndUser(_ context.Context, groupID, userID string) (*models.GroupMembership, error) {
	r.lock.RLock()
	defer r.lock.RUnlock()

	for pair := r.items.Oldest(); pair != nil; pair = pair.Next() {
		m := pair.Value
		if m.GroupID == groupID && m.MemberUserID == userID {
			v := *m
			return &v, nil
		}
	}

	return nil, registry.ErrNotFound
}

func (r *GroupMembershipRegistry) ListByGroup(_ context.Context, groupID string) ([]*models.GroupMembership, error) {
	r.lock.RLock()
	defer r.lock.RUnlock()

	var memberships []*models.GroupMembership
	for pair := r.items.Oldest(); pair != nil; pair = pair.Next() {
		m := pair.Value
		if m.GroupID == groupID {
			v := *m
			memberships = append(memberships, &v)
		}
	}

	return memberships, nil
}

func (r *GroupMembershipRegistry) ListByUser(_ context.Context, tenantID, userID string) ([]*models.GroupMembership, error) {
	r.lock.RLock()
	defer r.lock.RUnlock()

	var memberships []*models.GroupMembership
	for pair := r.items.Oldest(); pair != nil; pair = pair.Next() {
		m := pair.Value
		if m.MemberUserID == userID && m.TenantID == tenantID {
			v := *m
			memberships = append(memberships, &v)
		}
	}

	return memberships, nil
}

// CountByUser mirrors the postgres SELECT COUNT(*) — the in-memory
// store walks the shared OrderedMap, but callers see the same
// interface (a single int) so cap-check code is uniform across
// backends.
func (r *GroupMembershipRegistry) CountByUser(_ context.Context, tenantID, userID string) (int, error) {
	r.lock.RLock()
	defer r.lock.RUnlock()

	count := 0
	for pair := r.items.Oldest(); pair != nil; pair = pair.Next() {
		m := pair.Value
		if m.MemberUserID == userID && m.TenantID == tenantID {
			count++
		}
	}
	return count, nil
}

// CreateUnderCap mirrors the postgres atomic cap-check + insert. The
// memory backend takes the shared write lock for the duration of the
// count + create, so two concurrent callers serialize against each
// other (equivalent to the postgres advisory lock + tx). Returns
// (nil, true, nil) when the cap is already met.
func (r *GroupMembershipRegistry) CreateUnderCap(ctx context.Context, membership models.GroupMembership, maxMemberships int) (*models.GroupMembership, bool, error) {
	if maxMemberships <= 0 {
		return nil, false, registry.ErrFieldRequired
	}

	r.lock.Lock()
	defer r.lock.Unlock()

	if err := r.checkGroupActiveLocked(ctx, membership.GroupID); err != nil {
		return nil, false, err
	}

	count := 0
	for pair := r.items.Oldest(); pair != nil; pair = pair.Next() {
		m := pair.Value
		if m.MemberUserID == membership.MemberUserID && m.TenantID == membership.TenantID {
			count++
		}
		if m.GroupID == membership.GroupID && m.MemberUserID == membership.MemberUserID {
			return nil, false, registry.ErrAlreadyExists
		}
	}
	if count >= maxMemberships {
		return nil, true, nil
	}

	// Reuse the embedded Registry's Create through a helper that
	// doesn't take the lock again (we already hold it). Falling back
	// to a manual insert keeps this path symmetric with how Create
	// stamps IDs / timestamps via the shared store.
	created, err := r.createLocked(ctx, membership)
	if err != nil {
		return nil, false, err
	}
	return created, false, nil
}

// createLocked stores the membership. The caller holds r.lock and has
// checked the group.
func (r *GroupMembershipRegistry) createLocked(_ context.Context, m models.GroupMembership) (*models.GroupMembership, error) {
	if m.ID == "" {
		m.SetID(uuid.New().String())
	}
	if m.GetUUID() == "" {
		m.SetUUID(uuid.New().String())
	}
	stored := m
	r.items.Set(stored.ID, &stored)
	out := stored
	return &out, nil
}

func (r *GroupMembershipRegistry) CountAdminsByGroup(_ context.Context, groupID string) (int, error) {
	r.lock.RLock()
	defer r.lock.RUnlock()

	count := 0
	for pair := r.items.Oldest(); pair != nil; pair = pair.Next() {
		m := pair.Value
		if m.GroupID == groupID && m.IsAdmin() {
			count++
		}
	}

	return count, nil
}

// DeleteWithMemberInvariants atomically counts the group's
// memberships, enforces the two ≥1-owner / ≥1-member invariants, and
// deletes the row — all under the embedded Registry's write lock
// (#1652). The lock is the in-memory equivalent of the postgres
// per-group advisory lock: two goroutines calling this for the same
// group serialize, so a race where both pass the count check and
// both delete is impossible. The role of actor is read under it too.
func (r *GroupMembershipRegistry) DeleteWithMemberInvariants(ctx context.Context, actor registry.GroupActor, membershipID string) error {
	if membershipID == "" {
		return registry.ErrFieldRequired
	}
	if err := actor.Validate(); err != nil {
		return err
	}
	target, err := r.deleteWithMemberInvariants(actor, membershipID)
	if err != nil {
		return err
	}
	// The cleanup runs after the membership lock is released: the stores it
	// changes have their own locks, and the memory backend has no
	// transaction to share.
	if r.departure == nil {
		return nil
	}
	return r.departure.run(ctx, target.TenantID, target.GroupID, target.MemberUserID)
}

// deleteWithMemberInvariants is the count and delete of
// DeleteWithMemberInvariants under the registry lock. It returns the
// deleted membership.
func (r *GroupMembershipRegistry) deleteWithMemberInvariants(actor registry.GroupActor, membershipID string) (*models.GroupMembership, error) {
	r.lock.Lock()
	defer r.lock.Unlock()

	target, ok := r.items.Get(membershipID)
	if !ok {
		return nil, registry.ErrNotFound
	}

	groupID := target.GroupID
	if err := actor.CheckRemoval(r.actorRoleLocked(actor, groupID), target.MemberUserID, target.Role); err != nil {
		return nil, err
	}

	memberCount := 0
	ownerCount := 0
	for pair := r.items.Oldest(); pair != nil; pair = pair.Next() {
		m := pair.Value
		if m.GroupID != groupID {
			continue
		}
		memberCount++
		if m.Role == models.GroupRoleOwner {
			ownerCount++
		}
	}

	// Owner-first ordering so a sole-owner self-leave surfaces the
	// more specific ErrLastOwner ("transfer ownership first"); the
	// member-count fallback only fires when the owner check passes
	// vacuously (role data drift on a single-member group).
	if target.Role == models.GroupRoleOwner && ownerCount <= 1 {
		return nil, registry.ErrLastOwner
	}
	if memberCount <= 1 {
		return nil, registry.ErrLastMember
	}

	r.items.Delete(membershipID)
	return target, nil
}

// deleteUser deletes every membership of the user in the tenant. It deletes
// none of them and returns ErrLastOwner when the user is the only owner of a
// group that has other members, and ErrLastMember when the user is the only
// member of a group.
func (r *GroupMembershipRegistry) deleteUser(tenantID, userID string) error {
	r.lock.Lock()
	defer r.lock.Unlock()

	var own []*models.GroupMembership
	others, otherOwners := map[string]int{}, map[string]int{}
	for pair := r.items.Oldest(); pair != nil; pair = pair.Next() {
		m := pair.Value
		switch {
		case m.MemberUserID != userID:
			others[m.GroupID]++
			if m.Role == models.GroupRoleOwner {
				otherOwners[m.GroupID]++
			}
		case m.TenantID == tenantID:
			own = append(own, m)
		}
	}
	for _, m := range own {
		if m.Role == models.GroupRoleOwner && others[m.GroupID] > 0 && otherOwners[m.GroupID] == 0 {
			return errxtrace.Classify(registry.ErrLastOwner, errx.Attrs("group_id", m.GroupID, "user_id", userID))
		}
	}
	for _, m := range own {
		if others[m.GroupID] == 0 {
			return errxtrace.Classify(registry.ErrLastMember, errx.Attrs("group_id", m.GroupID, "user_id", userID))
		}
	}
	for _, m := range own {
		r.items.Delete(m.ID)
	}
	return nil
}

// actorRoleLocked returns the role actor has in the group, or "" when they
// are not a member of it. The caller holds r.lock.
func (r *GroupMembershipRegistry) actorRoleLocked(actor registry.GroupActor, groupID string) models.GroupRole {
	userID := actor.MemberUserID()
	if userID == "" {
		return ""
	}
	for pair := r.items.Oldest(); pair != nil; pair = pair.Next() {
		m := pair.Value
		if m.GroupID == groupID && m.MemberUserID == userID {
			return m.Role
		}
	}
	return ""
}

// UpdateRoleWithMemberInvariants shares the same write lock as
// DeleteWithMemberInvariants so a concurrent leave + owner-demotion
// pair can no longer both observe ownerCount=2 and both commit —
// they serialize under the registry's mutex (#1652). Postgres uses
// the same pg_advisory_xact_lock key for the same effect.
func (r *GroupMembershipRegistry) UpdateRoleWithMemberInvariants(_ context.Context, actor registry.GroupActor, membershipID string, newRole models.GroupRole) (*models.GroupMembership, error) {
	if membershipID == "" {
		return nil, registry.ErrFieldRequired
	}
	if err := actor.Validate(); err != nil {
		return nil, err
	}
	if err := newRole.Validate(); err != nil {
		return nil, registry.ErrFieldRequired
	}

	r.lock.Lock()
	defer r.lock.Unlock()

	target, ok := r.items.Get(membershipID)
	if !ok {
		return nil, registry.ErrNotFound
	}

	if err := actor.CheckRoleChange(r.actorRoleLocked(actor, target.GroupID), target.Role, newRole); err != nil {
		return nil, err
	}

	if target.Role == models.GroupRoleOwner && newRole != models.GroupRoleOwner {
		ownerCount := 0
		for pair := r.items.Oldest(); pair != nil; pair = pair.Next() {
			m := pair.Value
			if m.GroupID == target.GroupID && m.Role == models.GroupRoleOwner {
				ownerCount++
			}
		}
		if ownerCount <= 1 {
			return nil, registry.ErrLastOwner
		}
	}

	target.Role = newRole
	out := *target
	return &out, nil
}

func (r *GroupMembershipRegistry) CountOwnersByGroup(_ context.Context, groupID string) (int, error) {
	r.lock.RLock()
	defer r.lock.RUnlock()

	count := 0
	for pair := r.items.Oldest(); pair != nil; pair = pair.Next() {
		m := pair.Value
		if m.GroupID == groupID && m.Role == models.GroupRoleOwner {
			count++
		}
	}

	return count, nil
}

// CountByGroup mirrors the postgres SELECT COUNT(*) — the in-memory
// store walks the shared OrderedMap. Used to populate members_count
// on the LocationGroup resource (#1650).
func (r *GroupMembershipRegistry) CountByGroup(_ context.Context, groupID string) (int, error) {
	r.lock.RLock()
	defer r.lock.RUnlock()

	count := 0
	for pair := r.items.Oldest(); pair != nil; pair = pair.Next() {
		m := pair.Value
		if m.GroupID == groupID {
			count++
		}
	}
	return count, nil
}

// CountByGroups walks the membership map once and tallies per-group.
// Pre-seeds the result with zeros for every requested ID so callers
// can treat a missing key as "no rows scanned" rather than ambiguous.
func (r *GroupMembershipRegistry) CountByGroups(_ context.Context, groupIDs []string) (map[string]int, error) {
	out := make(map[string]int, len(groupIDs))
	if len(groupIDs) == 0 {
		return out, nil
	}
	wanted := make(map[string]struct{}, len(groupIDs))
	for _, id := range groupIDs {
		out[id] = 0
		wanted[id] = struct{}{}
	}

	r.lock.RLock()
	defer r.lock.RUnlock()

	for pair := r.items.Oldest(); pair != nil; pair = pair.Next() {
		m := pair.Value
		if _, ok := wanted[m.GroupID]; ok {
			out[m.GroupID]++
		}
	}
	return out, nil
}

func (r *GroupMembershipRegistry) ListByGroupWithUsers(ctx context.Context, groupID string) ([]*models.MembershipWithUser, error) {
	r.lock.RLock()
	var memberships []models.GroupMembership
	for pair := r.items.Oldest(); pair != nil; pair = pair.Next() {
		m := pair.Value
		if m.GroupID == groupID {
			memberships = append(memberships, *m)
		}
	}
	r.lock.RUnlock()

	out := make([]*models.MembershipWithUser, 0, len(memberships))
	for i := range memberships {
		// Take the address of the slice element rather than a loop-
		// local copy. This guarantees a stable pointer per iteration
		// regardless of compiler / Go-version loopvar semantics, and
		// also keeps the heap allocation predictable for the reader.
		var user *models.User
		if r.userRegistry != nil {
			u, err := r.userRegistry.Get(ctx, memberships[i].MemberUserID)
			if err == nil && u != nil {
				user = u
			}
		}
		out = append(out, &models.MembershipWithUser{
			Membership: &memberships[i],
			User:       user,
		})
	}
	return out, nil
}

// ListByGroupWithUsersAdmin is the cross-tenant twin of
// ListByGroupWithUsers (#1756 admin membership editor). The memory
// backend has no row-level security, so the per-group join is already
// cross-tenant — this simply delegates. The dedicated method exists so
// the registry interface stays symmetric with the postgres backend,
// which DOES need a distinct RLS-bypass code path.
func (r *GroupMembershipRegistry) ListByGroupWithUsersAdmin(ctx context.Context, groupID string) ([]*models.MembershipWithUser, error) {
	return r.ListByGroupWithUsers(ctx, groupID)
}
