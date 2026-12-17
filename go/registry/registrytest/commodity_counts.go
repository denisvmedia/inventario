package registrytest

import (
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// countsSeed is one item of the group the counts contract runs against.
type countsSeed struct {
	name     string
	typ      models.CommodityType
	status   models.CommodityStatus
	draft    bool
	trashed  bool
	warranty models.PDate
}

// countsNow is late in its UTC day, and countsClock shows it in a zone
// where the local date is already the next day: the warranty status reads
// the UTC day, so the local date must not move an item across a boundary.
var (
	countsNow   = time.Date(2026, 3, 10, 23, 30, 0, 0, time.UTC)
	countsClock = countsNow.In(time.FixedZone("UTC+2", 2*60*60))
)

// countsSeeds puts items on both sides of every warranty boundary at
// countsNow, plus a draft, an inactive item and an item in Trash that the
// default view leaves out. The comments give the status at countsNow.
var countsSeeds = []countsSeed{
	{name: "Kettle", typ: models.CommodityTypeWhiteGoods, warranty: models.ToPDate("2026-03-10")},  // expiring: ends today
	{name: "Mixer", typ: models.CommodityTypeWhiteGoods, warranty: models.ToPDate("2026-05-09")},   // expiring: the 60th day
	{name: "Laptop", typ: models.CommodityTypeElectronics, warranty: models.ToPDate("2026-05-10")}, // active: the 61st day
	{name: "Toaster", typ: models.CommodityTypeWhiteGoods, warranty: models.ToPDate("2026-03-09")}, // expired: ended yesterday
	{name: "Chair", typ: models.CommodityTypeFurniture},                                            // none
	{name: "Desk", typ: models.CommodityTypeFurniture, warranty: models.ToPDate("")},               // none: an empty date
	{
		name: "Draft Phone", typ: models.CommodityTypeElectronics, draft: true,
		warranty: models.ToPDate("2026-04-01"), // expiring, but a draft
	},
	{
		name: "Sold Bike", typ: models.CommodityTypeEquipment, status: models.CommodityStatusSold,
		warranty: models.ToPDate("2027-01-01"), // active, but sold
	},
	{
		name: "Trashed Lamp", typ: models.CommodityTypeOther, trashed: true,
		warranty: models.ToPDate("2020-01-01"), // expired, but in Trash
	},
}

// RunCommodityCountsContract checks CommodityRegistry.CountTypes and
// CountWarrantyStatuses: they count the items the list selects for the same
// options, never an item in Trash, and a warranty bucket holds exactly the
// items the list's warranty filter returns for that status, as
// models.ComputeWarrantyStatus computes it on the UTC day. newEnv is called
// once per subtest and must return an empty group.
func RunCommodityCountsContract(t *testing.T, newEnv func(t *testing.T) CommoditySearchEnv) {
	t.Run("types", func(t *testing.T) {
		c := qt.New(t)
		env := newEnv(t)
		seedCountsGroup(c, env)

		for _, tc := range []struct {
			name string
			opts registry.CommodityListOptions
			want map[models.CommodityType]int
		}{
			{
				name: "every live item, drafts and inactive items included",
				opts: registry.CommodityListOptions{IncludeInactive: true},
				want: map[models.CommodityType]int{
					models.CommodityTypeWhiteGoods:  3,
					models.CommodityTypeElectronics: 2,
					models.CommodityTypeFurniture:   2,
					models.CommodityTypeEquipment:   1,
				},
			},
			{
				name: "the default view",
				opts: registry.CommodityListOptions{},
				want: map[models.CommodityType]int{
					models.CommodityTypeWhiteGoods:  3,
					models.CommodityTypeElectronics: 1,
					models.CommodityTypeFurniture:   2,
				},
			},
			{
				name: "the items in Trash",
				opts: registry.CommodityListOptions{IncludeInactive: true, Trashed: true},
				want: map[models.CommodityType]int{models.CommodityTypeOther: 1},
			},
			{
				name: "a filter that selects nothing",
				opts: registry.CommodityListOptions{IncludeInactive: true, Search: "no such item"},
				want: map[models.CommodityType]int{},
			},
		} {
			c.Run(tc.name, func(c *qt.C) {
				got, err := env.Commodities.CountTypes(env.Ctx, tc.opts)
				c.Assert(err, qt.IsNil)
				c.Check(got, qt.DeepEquals, tc.want)

				_, total, err := env.Commodities.ListPaginated(env.Ctx, 0, 1, tc.opts)
				c.Assert(err, qt.IsNil)
				sum := 0
				for _, n := range got {
					sum += n
				}
				c.Check(sum, qt.Equals, total, qt.Commentf("the type counts add up to the list total"))
			})
		}
	})

	t.Run("warranty statuses", func(t *testing.T) {
		c := qt.New(t)
		env := newEnv(t)
		seedCountsGroup(c, env)

		for _, tc := range []struct {
			name string
			opts registry.CommodityListOptions
			want registry.CommodityWarrantyCounts
		}{
			{
				name: "the default view",
				opts: registry.CommodityListOptions{WarrantyNow: countsClock},
				want: registry.CommodityWarrantyCounts{Active: 1, Expiring: 2, Expired: 1, None: 2},
			},
			{
				name: "drafts and inactive items included",
				opts: registry.CommodityListOptions{IncludeInactive: true, WarrantyNow: countsClock},
				want: registry.CommodityWarrantyCounts{Active: 2, Expiring: 3, Expired: 1, None: 2},
			},
			{
				name: "the items in Trash",
				opts: registry.CommodityListOptions{IncludeInactive: true, Trashed: true, WarrantyNow: countsClock},
				want: registry.CommodityWarrantyCounts{Expired: 1},
			},
			{
				name: "a warranty filter leaves the other buckets empty",
				opts: registry.CommodityListOptions{
					WarrantyNow:      countsClock,
					WarrantyStatuses: []registry.WarrantyStatusFilter{registry.WarrantyStatusFilterExpiring},
				},
				want: registry.CommodityWarrantyCounts{Expiring: 2},
			},
		} {
			c.Run(tc.name, func(c *qt.C) {
				got, err := env.Commodities.CountWarrantyStatuses(env.Ctx, tc.opts)
				c.Assert(err, qt.IsNil)
				c.Check(got, qt.DeepEquals, tc.want)

				// Each bucket is what the list's warranty filter returns.
				for status, n := range map[registry.WarrantyStatusFilter]int{
					registry.WarrantyStatusFilterActive:   got.Active,
					registry.WarrantyStatusFilterExpiring: got.Expiring,
					registry.WarrantyStatusFilterExpired:  got.Expired,
					registry.WarrantyStatusFilterNone:     got.None,
				} {
					opts := tc.opts
					if len(opts.WarrantyStatuses) > 0 && opts.WarrantyStatuses[0] != status {
						continue
					}
					opts.WarrantyStatuses = []registry.WarrantyStatusFilter{status}
					_, total, err := env.Commodities.ListPaginated(env.Ctx, 0, 1, opts)
					c.Assert(err, qt.IsNil)
					c.Check(n, qt.Equals, total, qt.Commentf("status %s", status))
				}

				// And each item is counted in the status the model computes.
				items, _, err := env.Commodities.ListPaginated(env.Ctx, 0, 50, tc.opts)
				c.Assert(err, qt.IsNil)
				c.Check(registry.CountCommodityWarrantyStatuses(items, countsNow), qt.DeepEquals, tc.want)
			})
		}

		c.Run("the current time when the options carry none", func(c *qt.C) {
			got, err := env.Commodities.CountWarrantyStatuses(env.Ctx, registry.CommodityListOptions{})
			c.Assert(err, qt.IsNil)
			c.Check(got.Active+got.Expiring+got.Expired+got.None, qt.Equals, 6)
			// No date is empty or missing whatever day it is.
			c.Check(got.None, qt.Equals, 2)
		})
	})
}

// seedCountsGroup creates countsSeeds in env's group.
func seedCountsGroup(c *qt.C, env CommoditySearchEnv) {
	c.Helper()
	at := time.Date(2026, 1, 2, 3, 4, 5, 0, time.UTC)
	for _, s := range countsSeeds {
		status := s.status
		if status == "" {
			status = models.CommodityStatusInUse
		}
		created, err := env.Commodities.Create(env.Ctx, models.Commodity{
			Name:                  s.name,
			ShortName:             s.name,
			Type:                  s.typ,
			AreaID:                new(env.AreaID),
			Count:                 1,
			OriginalPriceCurrency: "USD",
			Status:                status,
			Draft:                 s.draft,
			WarrantyExpiresAt:     s.warranty,
		})
		c.Assert(err, qt.IsNil, qt.Commentf("seeding %s", s.name))
		if s.trashed {
			_, err := env.Commodities.Trash(env.Ctx, created.ID, "registrytest", at)
			c.Assert(err, qt.IsNil, qt.Commentf("trashing %s", s.name))
		}
	}
}
