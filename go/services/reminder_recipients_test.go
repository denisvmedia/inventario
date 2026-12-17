package services_test

import (
	"context"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/services"
)

// addMember adds a user with role to the env's group.
func (e *itemReminderEnv) addMember(c *qt.C, email string, role models.GroupRole) *models.User {
	c.Helper()
	bg := context.Background()
	user, err := e.fs.UserRegistry.Create(bg, models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{TenantID: e.user.TenantID},
		Email:               email,
		Name:                string(role),
		IsActive:            true,
	})
	c.Assert(err, qt.IsNil)
	_, err = e.fs.GroupMembershipRegistry.Create(bg, models.GroupMembership{
		TenantAwareEntityID: models.TenantAwareEntityID{TenantID: e.user.TenantID},
		GroupID:             e.group.ID,
		MemberUserID:        user.ID,
		Role:                role,
	})
	c.Assert(err, qt.IsNil)
	return user
}

// setRole changes the role of the env's own user in its group.
func (e *itemReminderEnv) setRole(c *qt.C, role models.GroupRole) {
	c.Helper()
	bg := context.Background()
	members, err := e.fs.GroupMembershipRegistry.ListByGroup(bg, e.group.ID)
	c.Assert(err, qt.IsNil)
	for _, m := range members {
		if m.MemberUserID == e.user.ID {
			m.Role = role
			_, err := e.fs.GroupMembershipRegistry.Update(bg, *m)
			c.Assert(err, qt.IsNil)
			return
		}
	}
	c.Fatalf("no membership for %s", e.user.ID)
}

func (e *itemReminderEnv) addExpiringItem(c *qt.C, now time.Time) {
	c.Helper()
	expires := dateOffset(now, 30)
	_, err := e.regSet.CommodityRegistry.Create(e.ctx, models.Commodity{
		Name:              "Fridge",
		ShortName:         "fridge",
		Type:              models.CommodityTypeWhiteGoods,
		Status:            models.CommodityStatusInUse,
		Count:             1,
		WarrantyExpiresAt: &expires,
	})
	c.Assert(err, qt.IsNil)
}

func (e *itemReminderEnv) addDueSchedule(c *qt.C, now time.Time) {
	c.Helper()
	_, err := e.regSet.MaintenanceScheduleRegistry.Create(e.ctx, models.MaintenanceSchedule{
		CommodityID:  e.commodity.ID,
		Title:        "Clean the filter",
		IntervalDays: 90,
		NextDueAt:    dateOffset(now, 7),
		Enabled:      true,
	})
	c.Assert(err, qt.IsNil)
}

func recipients(sends []sentTo) []string {
	out := make([]string, 0, len(sends))
	for _, s := range sends {
		out = append(out, s.To)
	}
	return out
}

// An owner is an admin too (GroupMembership.IsAdmin), so a group's owner
// gets the warranty and maintenance reminders next to its admins.
func TestReminderRecipients_OwnerAndAdmin(t *testing.T) {
	now := time.Date(2026, 11, 25, 9, 0, 0, 0, time.UTC)

	t.Run("warranty", func(t *testing.T) {
		c := qt.New(t)
		env := newItemReminderEnv(c)
		env.addMember(c, "boss@example.com", models.GroupRoleOwner)
		env.addMember(c, "member@example.com", models.GroupRoleUser)
		env.addExpiringItem(c, now)

		email := &recordingEmailService{}
		_, err := services.NewWarrantyReminderService(env.fs, email, urlBuilder).RemindOnce(env.ctx, now)
		c.Assert(err, qt.IsNil)
		c.Assert(recipients(warrantySends(email)), qt.DeepEquals, []string{"boss@example.com", "owner@example.com"})
	})

	t.Run("maintenance", func(t *testing.T) {
		c := qt.New(t)
		env := newItemReminderEnv(c)
		env.addMember(c, "boss@example.com", models.GroupRoleOwner)
		env.addMember(c, "member@example.com", models.GroupRoleUser)
		env.addDueSchedule(c, now)

		email := &recordingMaintenanceEmailService{}
		_, err := services.NewMaintenanceReminderService(env.fs, email, urlBuilder).RemindOnce(env.ctx, now)
		c.Assert(err, qt.IsNil)
		c.Assert(recipients(maintenanceSends(email)), qt.DeepEquals, []string{"boss@example.com", "owner@example.com"})
	})
}

// A group whose only owner or admin is its owner sends the reminders to the
// owner, not to the plain member who added the item.
func TestReminderRecipients_OwnerOnly(t *testing.T) {
	now := time.Date(2026, 11, 25, 9, 0, 0, 0, time.UTC)

	t.Run("warranty", func(t *testing.T) {
		c := qt.New(t)
		env := newItemReminderEnv(c)
		env.setRole(c, models.GroupRoleUser)
		env.addMember(c, "boss@example.com", models.GroupRoleOwner)
		env.addExpiringItem(c, now)

		email := &recordingEmailService{}
		_, err := services.NewWarrantyReminderService(env.fs, email, urlBuilder).RemindOnce(env.ctx, now)
		c.Assert(err, qt.IsNil)
		c.Assert(recipients(warrantySends(email)), qt.DeepEquals, []string{"boss@example.com"})
	})

	t.Run("maintenance", func(t *testing.T) {
		c := qt.New(t)
		env := newItemReminderEnv(c)
		env.setRole(c, models.GroupRoleUser)
		env.addMember(c, "boss@example.com", models.GroupRoleOwner)
		env.addDueSchedule(c, now)

		email := &recordingMaintenanceEmailService{}
		_, err := services.NewMaintenanceReminderService(env.fs, email, urlBuilder).RemindOnce(env.ctx, now)
		c.Assert(err, qt.IsNil)
		c.Assert(recipients(maintenanceSends(email)), qt.DeepEquals, []string{"boss@example.com"})
	})
}
