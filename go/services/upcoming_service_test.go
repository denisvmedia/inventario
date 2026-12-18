package services_test

import (
	"fmt"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/services"
)

// upcomingFiller is more rows than the Upcoming list reads per source (500)
// once the entry under test is added.
const upcomingFiller = 500

// An overdue loan shows whatever the number of open loans: the list reads
// loans earliest due date first, so the cap drops the latest dates rather
// than the oldest loans.
func TestUpcomingService_OverdueLoanBeyondTheCap(t *testing.T) {
	c := qt.New(t)
	now := time.Date(2026, 5, 6, 12, 0, 0, 0, time.UTC)
	env := newSectionReminderEnv(c, nil)

	overdue := dateOffset(now, -30)
	_, err := env.regSet.CommodityLoanRegistry.Create(env.ctx, models.CommodityLoan{
		CommodityID:  env.commodity.ID,
		BorrowerName: "Overdue",
		LentAt:       dateOffset(now, -400),
		DueBackAt:    new(overdue),
	})
	c.Assert(err, qt.IsNil)
	due := dateOffset(now, 10)
	for i := range upcomingFiller {
		_, err := env.regSet.CommodityLoanRegistry.Create(env.ctx, models.CommodityLoan{
			CommodityID:  env.commodity.ID,
			BorrowerName: fmt.Sprintf("Borrower %03d", i),
			LentAt:       dateOffset(now, -1),
			DueBackAt:    new(due),
		})
		c.Assert(err, qt.IsNil)
	}

	entries, err := services.NewUpcomingService().List(env.ctx, env.regSet, now, 30)
	c.Assert(err, qt.IsNil)
	c.Assert(entries, qt.Not(qt.HasLen), 0)
	c.Check(entries[0].Kind, qt.Equals, services.UpcomingKindLoan)
	c.Check(entries[0].Title, qt.Equals, "Overdue")
	c.Check(entries[0].DaysLeft, qt.Equals, -30)
}

// The warranty that ends first shows whatever the number of warranties
// ending in the period, even when its item's name sorts last.
func TestUpcomingService_EarliestWarrantyBeyondTheCap(t *testing.T) {
	c := qt.New(t)
	now := time.Date(2026, 5, 6, 12, 0, 0, 0, time.UTC)
	env := newSectionReminderEnv(c, nil)

	create := func(name string, expires models.Date) {
		c.Helper()
		_, err := env.regSet.CommodityRegistry.Create(env.ctx, models.Commodity{
			Name:              name,
			ShortName:         name,
			Type:              models.CommodityTypeWhiteGoods,
			Status:            models.CommodityStatusInUse,
			Count:             1,
			WarrantyExpiresAt: new(expires),
		})
		c.Assert(err, qt.IsNil)
	}
	create("Zebra lamp", dateOffset(now, 3))
	for i := range upcomingFiller {
		create(fmt.Sprintf("Item %03d", i), dateOffset(now, 20))
	}

	entries, err := services.NewUpcomingService().List(env.ctx, env.regSet, now, 30)
	c.Assert(err, qt.IsNil)
	c.Assert(entries, qt.Not(qt.HasLen), 0)
	c.Check(entries[0].Kind, qt.Equals, services.UpcomingKindWarranty)
	c.Check(entries[0].Commodity.Name, qt.Equals, "Zebra lamp")
	c.Check(entries[0].DaysLeft, qt.Equals, 3)
}
