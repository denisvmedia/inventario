package registry

import (
	"time"

	"go.5x5.cz/inventario/models"
)

// CommodityWarrantyCounts is how many of a set of commodities are in each
// warranty status that models.ComputeWarrantyStatus gives on the UTC day.
// Every commodity is in exactly one, so the four add up to the set.
type CommodityWarrantyCounts struct {
	// Active counts the warranties that end more than 60 days after today
	// (models.WarrantyExpiringWindowDays).
	Active int `json:"active"`
	// Expiring counts the warranties that end today or within the next 60
	// days.
	Expiring int `json:"expiring"`
	// Expired counts the warranties that ended before today.
	Expired int `json:"expired"`
	// None counts the commodities without a warranty end date.
	None int `json:"none"`
}

// add counts one commodity in status s. A status that is not one of the
// four is not counted.
func (c *CommodityWarrantyCounts) add(s models.WarrantyStatus) {
	switch s {
	case models.WarrantyStatusActive:
		c.Active++
	case models.WarrantyStatusExpiring:
		c.Expiring++
	case models.WarrantyStatusExpired:
		c.Expired++
	case models.WarrantyStatusNone:
		c.None++
	}
}

// CountCommodityTypes counts the commodities of each type, the way
// CommodityRegistry.CountTypes does over the commodities a query selects.
func CountCommodityTypes(commodities []*models.Commodity) map[models.CommodityType]int {
	counts := map[models.CommodityType]int{}
	for _, c := range commodities {
		if c == nil {
			continue
		}
		counts[c.Type]++
	}
	return counts
}

// CountCommodityWarrantyStatuses counts the commodities in each warranty
// status at now, the way CommodityRegistry.CountWarrantyStatuses does over
// the commodities a query selects.
func CountCommodityWarrantyStatuses(commodities []*models.Commodity, now time.Time) CommodityWarrantyCounts {
	var counts CommodityWarrantyCounts
	for _, c := range commodities {
		if c == nil {
			continue
		}
		counts.add(models.ComputeWarrantyStatus(c.WarrantyExpiresAt, now))
	}
	return counts
}
