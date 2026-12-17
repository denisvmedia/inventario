package registrytest

import (
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// RunLoanDueContract checks how a backend's CommodityLoanRegistry selects
// loans by due-back date: DueBy keeps the loans due on or before the date,
// overdue ones included, and SortByDue orders them earliest first, so a
// limit drops the latest due dates rather than the oldest loans. newEnv is
// called once per subtest and must return an empty group.
func RunLoanDueContract(t *testing.T, newEnv func(t *testing.T) TrashEnv) {
	now := time.Date(2026, 5, 10, 12, 0, 0, 0, time.UTC)

	t.Run("due by a date, earliest first", func(t *testing.T) {
		c := qt.New(t)
		env := newEnv(t)
		seedDueLoans(c, env)

		opts := registry.LoanListOptions{State: registry.LoanStateOpen, Now: now, DueBy: "2026-06-09", SortByDue: true}
		got, total, err := env.Loans.ListPaginated(env.Ctx, 0, 2, opts)
		c.Assert(err, qt.IsNil)
		c.Check(total, qt.Equals, 3)
		c.Check(borrowers(got), qt.DeepEquals, []string{"Overdue", "Soon"})

		got, _, err = env.Loans.ListPaginated(env.Ctx, 0, 10, opts)
		c.Assert(err, qt.IsNil)
		c.Check(borrowers(got), qt.DeepEquals, []string{"Overdue", "Soon", "On the day"})
	})

	t.Run("sorted by due date, loans without one last", func(t *testing.T) {
		c := qt.New(t)
		env := newEnv(t)
		seedDueLoans(c, env)

		got, total, err := env.Loans.ListPaginated(env.Ctx, 0, 10, registry.LoanListOptions{
			State: registry.LoanStateOpen, Now: now, SortByDue: true,
		})
		c.Assert(err, qt.IsNil)
		c.Check(total, qt.Equals, 5)
		c.Check(borrowers(got), qt.DeepEquals, []string{"Overdue", "Soon", "On the day", "Later", "Open-ended"})
	})
}

// seedDueLoans lends one item per loan. The overdue loan is the oldest, so
// an order by lent date puts it last; the returned loan is due inside the
// window but no longer open.
func seedDueLoans(c *qt.C, env TrashEnv) {
	c.Helper()
	for _, seed := range []struct {
		borrower, lent, due, returned string
	}{
		{borrower: "Overdue", lent: "2024-01-01", due: "2024-02-01"},
		{borrower: "Soon", lent: "2026-05-01", due: "2026-05-20"},
		{borrower: "On the day", lent: "2026-05-08", due: "2026-06-09"},
		{borrower: "Later", lent: "2026-05-09", due: "2026-06-10"},
		{borrower: "Open-ended", lent: "2026-05-09"},
		{borrower: "Returned", lent: "2026-04-01", due: "2026-05-15", returned: "2026-05-05"},
	} {
		item := trashContractItem(c, env, seed.borrower)
		loan := models.CommodityLoan{
			CommodityID:  item.ID,
			BorrowerName: seed.borrower,
			LentAt:       models.Date(seed.lent),
		}
		if seed.due != "" {
			loan.DueBackAt = models.ToPDate(models.Date(seed.due))
		}
		if seed.returned != "" {
			loan.ReturnedAt = models.ToPDate(models.Date(seed.returned))
		}
		_, err := env.Loans.Create(env.Ctx, loan)
		c.Assert(err, qt.IsNil, qt.Commentf("seeding %s", seed.borrower))
	}
}

func borrowers(loans []*models.CommodityLoan) []string {
	out := make([]string, 0, len(loans))
	for _, l := range loans {
		out = append(out, l.BorrowerName)
	}
	return out
}
