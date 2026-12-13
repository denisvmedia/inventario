package jsonapi

import (
	"errors"
	"net/http"

	"github.com/shopspring/decimal"
)

// CommodityGroupMoveRequest is the body of POST /commodities/{id}/move-to-group.
type CommodityGroupMoveRequest struct {
	Data *CommodityGroupMoveRequestData `json:"data"`
}

// CommodityGroupMoveRequestData is the inner body of a CommodityGroupMoveRequest.
type CommodityGroupMoveRequestData struct {
	Type       string                        `json:"type" example:"commodities"`
	Attributes *CommodityGroupMoveAttributes `json:"attributes"`
}

// CommodityGroupMoveAttributes names the target group and where the item goes
// there.
//
// TargetGroup is the slug of the target group. AreaID is an area of the
// target group; empty leaves the item without an area.
//
// ExpectedCurrency is the target group's currency the client showed, above
// all when it asked for prices; the move is refused with 409
// group_move.currency_changed when the group has another one by then.
//
// SetPrices replaces the item's converted purchase price and current value
// with ConvertedOriginalPrice and CurrentPrice (null is unknown). Both are in
// the target group's currency. Without it the prices are kept when both
// groups use the same currency, and become unknown when they do not; the
// item must then still have a price in the target currency.
type CommodityGroupMoveAttributes struct {
	TargetGroup            string           `json:"target_group" example:"jRVjRbR_EgU397FyEijUag"`
	AreaID                 string           `json:"area_id,omitempty"`
	ExpectedCurrency       string           `json:"expected_currency,omitempty" example:"CZK"`
	SetPrices              bool             `json:"set_prices,omitempty"`
	ConvertedOriginalPrice *decimal.Decimal `json:"converted_original_price,omitempty" swaggertype:"string" example:"1200.00" extensions:"x-nullable=true"`
	CurrentPrice           *decimal.Decimal `json:"current_price,omitempty" swaggertype:"string" example:"900.00" extensions:"x-nullable=true"`
}

// Bind validates a CommodityGroupMoveRequest body.
func (r *CommodityGroupMoveRequest) Bind(_ *http.Request) error {
	if r.Data == nil || r.Data.Attributes == nil {
		return errors.New("missing data.attributes")
	}
	a := r.Data.Attributes
	if a.TargetGroup == "" {
		return errors.New("target_group is required")
	}
	for _, p := range []*decimal.Decimal{a.ConvertedOriginalPrice, a.CurrentPrice} {
		if p != nil && p.IsNegative() {
			return errors.New("prices must not be negative")
		}
	}
	return nil
}

// BulkGroupMoveRequest is the body of POST /commodities/bulk-move-to-group.
type BulkGroupMoveRequest struct {
	Data *BulkGroupMoveRequestData `json:"data"`
}

// BulkGroupMoveRequestData is the inner body of a BulkGroupMoveRequest.
type BulkGroupMoveRequestData struct {
	Type       string                   `json:"type" example:"commodities"`
	Attributes *BulkGroupMoveAttributes `json:"attributes"`
}

// BulkGroupMoveAttributes carries the items, as ids or a query, the target
// group's slug, an optional area of the target group, and the target
// currency the client showed (see CommodityGroupMoveAttributes).
type BulkGroupMoveAttributes struct {
	CommodityBulkSelection
	TargetGroup      string `json:"target_group" example:"jRVjRbR_EgU397FyEijUag"`
	AreaID           string `json:"area_id,omitempty"`
	ExpectedCurrency string `json:"expected_currency,omitempty" example:"CZK"`
}

// Bind validates a BulkGroupMoveRequest body.
func (r *BulkGroupMoveRequest) Bind(_ *http.Request) error {
	if r.Data == nil || r.Data.Attributes == nil {
		return errors.New("missing data.attributes")
	}
	if err := r.Data.Attributes.validate(); err != nil {
		return err
	}
	if r.Data.Attributes.TargetGroup == "" {
		return errors.New("target_group is required")
	}
	return nil
}

// CommodityGroupMoveResponse says where a moved item is now.
type CommodityGroupMoveResponse struct {
	Data *CommodityGroupMoveResponseData `json:"data"`
}

// CommodityGroupMoveResponseData is the moved item, by id.
type CommodityGroupMoveResponseData struct {
	Type       string                         `json:"type" example:"commodities"`
	ID         string                         `json:"id"`
	Attributes *CommodityGroupMoveResultAttrs `json:"attributes"`
}

// CommodityGroupMoveResultAttrs describes a finished move.
//
// TargetGroup is the slug of the group the item is in now, and AssetNumber
// its asset number there: the old one when it was free, otherwise the next
// one. CopiedFiles counts files that stayed in the source group because
// other things there use them; the item has copies of them.
// DroppedFieldValues counts custom field values that could not be kept,
// such as links to other items of the source group.
type CommodityGroupMoveResultAttrs struct {
	TargetGroup        string `json:"target_group"`
	AssetNumber        *int   `json:"asset_number,omitempty" extensions:"x-nullable=true"`
	CopiedFiles        int    `json:"copied_files"`
	DroppedFieldValues int    `json:"dropped_field_values"`
}

// Render satisfies the render.Renderer interface.
func (*CommodityGroupMoveResponse) Render(_ http.ResponseWriter, _ *http.Request) error {
	return nil
}
