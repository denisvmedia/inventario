package registrytest

import (
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// warrantyDateSeeds are dated around countsNow (2026-03-10 in UTC). The
// Warranties page lists the warranties that expired in the last 90 days, so
// the seeds sit on both sides of that start: 2025-12-10 is 90 days before
// countsNow, 2025-12-09 is 91.
var warrantyDateSeeds = []countsSeed{
	{name: "Ended 120 days ago", warranty: models.ToPDate("2025-11-10")},
	{name: "Ended 91 days ago", warranty: models.ToPDate("2025-12-09")},
	{name: "Ended 90 days ago", warranty: models.ToPDate("2025-12-10")},
	{name: "Ended 30 days ago", warranty: models.ToPDate("2026-02-08")},
	{name: "Ended yesterday", warranty: models.ToPDate("2026-03-09")},
	{name: "Ends today", warranty: models.ToPDate("2026-03-10")},
	{name: "No date"},
	{name: "Empty date", warranty: models.ToPDate("")},
	{name: "Draft ended 30 days ago", draft: true, warranty: models.ToPDate("2026-02-08")},
}

// RunCommodityWarrantyDatesContract checks the warranty end date bounds of
// CommodityListOptions: WarrantyExpiresFrom keeps the items whose warranty
// ends on that day or later, WarrantyExpiresBefore those that end before
// it, an item without a date (missing or empty) matches neither, and both
// combine with WarrantyStatuses and with each other by AND, in the list and
// in CountWarrantyStatuses. newEnv must return an empty group.
func RunCommodityWarrantyDatesContract(t *testing.T, newEnv func(t *testing.T) CommoditySearchEnv) {
	c := qt.New(t)
	env := newEnv(t)
	for _, s := range warrantyDateSeeds {
		_, err := env.Commodities.Create(env.Ctx, models.Commodity{
			Name:                  s.name,
			ShortName:             s.name,
			Type:                  models.CommodityTypeOther,
			AreaID:                new(env.AreaID),
			Count:                 1,
			OriginalPriceCurrency: "USD",
			Status:                models.CommodityStatusInUse,
			Draft:                 s.draft,
			WarrantyExpiresAt:     s.warranty,
		})
		c.Assert(err, qt.IsNil, qt.Commentf("seeding %s", s.name))
	}
	expired := []registry.WarrantyStatusFilter{registry.WarrantyStatusFilterExpired}

	for _, tc := range []struct {
		name   string
		opts   registry.CommodityListOptions
		want   []string
		counts registry.CommodityWarrantyCounts
	}{
		{
			name: "the start day is kept",
			opts: registry.CommodityListOptions{WarrantyExpiresFrom: "2025-12-10"},
			want: []string{
				"Ended 90 days ago", "Ended 30 days ago", "Ended yesterday", "Ends today",
			},
			counts: registry.CommodityWarrantyCounts{Expiring: 1, Expired: 3},
		},
		{
			name:   "expired in the last 90 days",
			opts:   registry.CommodityListOptions{WarrantyStatuses: expired, WarrantyExpiresFrom: "2025-12-10"},
			want:   []string{"Ended 90 days ago", "Ended 30 days ago", "Ended yesterday"},
			counts: registry.CommodityWarrantyCounts{Expired: 3},
		},
		{
			name:   "expired earlier than that",
			opts:   registry.CommodityListOptions{WarrantyStatuses: expired, WarrantyExpiresBefore: "2025-12-10"},
			want:   []string{"Ended 120 days ago", "Ended 91 days ago"},
			counts: registry.CommodityWarrantyCounts{Expired: 2},
		},
		{
			name: "both bounds",
			opts: registry.CommodityListOptions{
				WarrantyExpiresFrom:   "2025-12-09",
				WarrantyExpiresBefore: "2026-03-09",
			},
			want:   []string{"Ended 91 days ago", "Ended 90 days ago", "Ended 30 days ago"},
			counts: registry.CommodityWarrantyCounts{Expired: 3},
		},
		{
			name: "drafts included",
			opts: registry.CommodityListOptions{
				IncludeInactive:     true,
				WarrantyStatuses:    expired,
				WarrantyExpiresFrom: "2026-01-01",
			},
			want:   []string{"Draft ended 30 days ago", "Ended 30 days ago", "Ended yesterday"},
			counts: registry.CommodityWarrantyCounts{Expired: 3},
		},
		{
			name: "a start before every date leaves out the items without one",
			opts: registry.CommodityListOptions{WarrantyExpiresFrom: "0001-01-01"},
			want: []string{
				"Ended 120 days ago", "Ended 91 days ago", "Ended 90 days ago",
				"Ended 30 days ago", "Ended yesterday", "Ends today",
			},
			counts: registry.CommodityWarrantyCounts{Expiring: 1, Expired: 5},
		},
	} {
		c.Run(tc.name, func(c *qt.C) {
			opts := tc.opts
			opts.WarrantyNow = countsClock
			items, total, err := env.Commodities.ListPaginated(env.Ctx, 0, 50, opts)
			c.Assert(err, qt.IsNil)
			names := make([]string, len(items))
			for i, it := range items {
				names[i] = it.Name
			}
			c.Check(names, qt.ContentEquals, tc.want)
			c.Check(total, qt.Equals, len(tc.want))

			counts, err := env.Commodities.CountWarrantyStatuses(env.Ctx, opts)
			c.Assert(err, qt.IsNil)
			c.Check(counts, qt.DeepEquals, tc.counts)
		})
	}
}
