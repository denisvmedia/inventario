package registry

import (
	"slices"

	"github.com/go-extras/errx"
	errxtrace "github.com/go-extras/errx/stacktrace"

	"go.5x5.cz/inventario/models"
)

// GroupActor names who asks to change a membership of a group, and decides
// what they may change. DeleteWithMemberInvariants and
// UpdateRoleWithMemberInvariants of GroupMembershipRegistry take one. The
// zero value names nobody, and Validate refuses it.
//
// A member manages the group by their role in it: an administrator manages
// every member who is not an owner, and only an owner makes a member an
// owner, changes the role of an owner or removes an owner. The backend reads
// that role under the same per-group lock it makes the change under, so the
// actor carries the user and not a role.
type GroupActor struct {
	memberUserID string
	serverAdmin  bool
}

// ActingMember is a user who acts by their role in the group.
func ActingMember(userID string) GroupActor {
	return GroupActor{memberUserID: userID}
}

// ActingServerAdmin is an administrator of the whole server, who acts from
// the back office and needs no role in the group.
func ActingServerAdmin() GroupActor {
	return GroupActor{serverAdmin: true}
}

// MemberUserID returns the user whose role in the group decides what the
// actor may do, or "" for an administrator of the server.
func (a GroupActor) MemberUserID() string {
	return a.memberUserID
}

// Validate returns ErrFieldRequired when the actor names nobody.
func (a GroupActor) Validate() error {
	if a.memberUserID == "" && !a.serverAdmin {
		return errxtrace.Classify(ErrFieldRequired, errx.Attrs("field_name", "Actor"))
	}
	return nil
}

// CheckRemoval returns an error when the actor may not remove the member
// targetUserID, whose role is targetRole. actorRole is the role MemberUserID
// has in the group, or "" when they are not a member. Anybody may remove
// themselves, which is leaving the group.
func (a GroupActor) CheckRemoval(actorRole models.GroupRole, targetUserID string, targetRole models.GroupRole) error {
	if a.memberUserID != "" && a.memberUserID == targetUserID {
		return nil
	}
	return a.checkManages(actorRole, targetRole)
}

// CheckRoleChange returns an error when the actor may not change a member's
// role from targetRole to newRole. actorRole is as in CheckRemoval.
func (a GroupActor) CheckRoleChange(actorRole, targetRole, newRole models.GroupRole) error {
	return a.checkManages(actorRole, targetRole, newRole)
}

// checkManages returns an error when the actor may not manage members with
// each of the given roles.
func (a GroupActor) checkManages(actorRole models.GroupRole, roles ...models.GroupRole) error {
	if err := a.Validate(); err != nil {
		return err
	}
	if a.serverAdmin || actorRole == models.GroupRoleOwner {
		return nil
	}
	if !actorRole.AtLeast(models.GroupRoleAdmin) {
		return errxtrace.Classify(ErrGroupAdminRequired)
	}
	if slices.Contains(roles, models.GroupRoleOwner) {
		return errxtrace.Classify(ErrGroupOwnerRequired)
	}
	return nil
}
