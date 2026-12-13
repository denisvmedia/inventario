package registry

import (
	"context"

	"github.com/go-extras/errx"
	"github.com/shopspring/decimal"

	"go.5x5.cz/inventario/models"
)

var (
	// ErrCommodityLentOut is returned when an item with an open loan is moved
	// to another group. The loan is closed first.
	ErrCommodityLentOut = errx.NewSentinel("the item is lent out")

	// ErrCommodityInTrash is returned when an item in Trash is moved to another
	// group. It is restored first.
	ErrCommodityInTrash = errx.NewSentinel("the item is in Trash")

	// ErrSameGroup is returned when the target group of a move is the item's
	// own group.
	ErrSameGroup = errx.NewSentinel("the item is already in that group")

	// ErrTargetAreaNotFound is returned when the target area of a move is not
	// an area of the target group.
	ErrTargetAreaNotFound = errx.NewSentinel("the area is not in the target group", ErrNotFound)

	// ErrTargetGroupNotActive is returned when the target group is being
	// deleted.
	ErrTargetGroupNotActive = errx.NewSentinel("the target group is not active")

	// ErrTargetCurrencyChanged is returned when the target group's currency is
	// not the one the caller expected, as after a currency migration that
	// finished meanwhile. Prices given for the old currency would be wrong.
	ErrTargetCurrencyChanged = errx.NewSentinel("the target group's currency changed")
)

// CommodityGroupMove asks to move one item to another group of the same
// tenant.
type CommodityGroupMove struct {
	TenantID      string
	SourceGroupID string
	TargetGroupID string
	// UserID is the user who moves the item. It is stamped on the rows the
	// move creates in the target group (tags, seller, type, custom fields,
	// file copies) and on the history event.
	UserID      string
	CommodityID string
	// TargetAreaID is the area of the target group to put the item in; empty
	// leaves the item without an area.
	TargetAreaID string
	// Prices, when set, replaces the item's converted purchase price and
	// current value. A move between groups of different currencies needs it:
	// both prices are in the group currency.
	Prices *CommodityGroupMovePrices
	// ExpectedTargetCurrency, when set, is the target group's currency the
	// caller saw. The move is refused when the group's currency, read under
	// the move's locks, differs.
	ExpectedTargetCurrency models.Currency
	// Validate, when set, checks the item as it will be stored in the target
	// group, before anything is written. A non-nil error aborts the move.
	Validate func(context.Context, *models.Commodity) error
}

// CommodityGroupMovePrices are the prices of a moved item in the currency of
// the target group. A nil price is unknown.
type CommodityGroupMovePrices struct {
	ConvertedOriginalPrice *decimal.Decimal
	CurrentPrice           *decimal.Decimal
}

// CommodityGroupMoveResult says what a move did besides moving the item.
type CommodityGroupMoveResult struct {
	// Commodity is the item as stored in the target group.
	Commodity *models.Commodity
	// MovedFileIDs are the files that moved with the item: they were attached
	// to nothing else.
	MovedFileIDs []string
	// CopiedFileIDs are the new files made in the target group for files that
	// stay attached to other things in the source group. They share the
	// stored blob of the original and need thumbnails of their own.
	CopiedFileIDs []string
	// DroppedFieldValues counts custom field values that could not be kept:
	// links to other items of the source group.
	DroppedFieldValues int
}

// CommodityGroupMover moves items between the groups of one tenant. Every
// move runs in one transaction: the item, its history, loans, services,
// maintenance, reminders, warranty reminders, supply links, custom field
// values and files go to the target group, and the tags, seller, item type
// and custom fields it uses are matched by name there and created when
// missing. The caller checks that the user may write in both groups.
type CommodityGroupMover interface {
	MoveCommodityToGroup(ctx context.Context, req CommodityGroupMove) (*CommodityGroupMoveResult, error)
}
