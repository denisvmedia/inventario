// Package jsonapi provides JSON API responses and request binding for commodities.
package jsonapi

import (
	"context"
	"net/http"

	"github.com/go-chi/render"
	"github.com/jellydator/validation"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// CommodityResponse is an object that holds commodity information.
type CommodityResponse struct {
	HTTPStatusCode int                    `json:"-"` // HTTP response status code
	Data           *CommodityResponseData `json:"data"`
	Meta           *CommodityResponseMeta `json:"meta,omitempty"`
}

// CommodityResponseData is an object that holds commodity information.
type CommodityResponseData struct {
	ID         string            `json:"id"`
	Type       string            `json:"type" example:"commodities" enums:"commodities"`
	Attributes *models.Commodity `json:"attributes"`
}

// CommodityResponseMeta carries per-resource derived data that does not
// belong on the model itself. `Cover` mirrors the `meta.covers[id]` slot
// on the list response so single-commodity callers see the same shape.
type CommodityResponseMeta struct {
	Cover *CommodityCover `json:"cover,omitempty"`
	// LinkedItems names, per item ID, the items the commodity's "link to
	// another item" custom fields point at (#2803), so a client can show a
	// link without fetching each item. A linked item in Trash is listed
	// with trashed=true.
	LinkedItems map[string]LinkedItemSummary `json:"linked_items,omitempty"`
}

// LinkedItemSummary is an item a custom field value links to.
type LinkedItemSummary struct {
	Name    string `json:"name" example:"Charger"`
	Trashed bool   `json:"trashed" example:"false"`
}

// CommodityCover is the resolved cover image for a commodity. `Source`
// distinguishes the (A) auto-pick path ("first_photo") from the (B)
// explicit-override path that lands later — the FE can use it to decide
// whether the star toggle is "set" or "auto".
type CommodityCover struct {
	FileID     string            `json:"file_id"`
	Thumbnails map[string]string `json:"thumbnails,omitempty"`
	Source     string            `json:"source" example:"first_photo" enums:"first_photo,explicit"`
}

// CoverOf returns a copy of the cover covers holds for the item with the
// given ID, or nil when it holds none.
func CoverOf(covers map[string]CommodityCover, commodityID string) *CommodityCover {
	cov, ok := covers[commodityID]
	if !ok {
		return nil
	}
	return new(cov)
}

// NewCommodityResponse creates a new CommodityResponse instance. The legacy
// `meta.{images,manuals,invoices}` arrays were removed under #1421 — the
// unified `/files?linked_entity_type=commodity&linked_entity_id=<id>` query
// is the source of truth for commodity attachments.
func NewCommodityResponse(commodity *models.Commodity) *CommodityResponse {
	return &CommodityResponse{
		Data: &CommodityResponseData{
			ID:         commodity.ID,
			Type:       "commodities",
			Attributes: commodity,
		},
	}
}

// WithCover attaches the resolved cover image to the response. Returns a
// shallow copy so callers can chain after WithStatusCode.
func (cr *CommodityResponse) WithCover(cover *CommodityCover) *CommodityResponse {
	if cover == nil {
		return cr
	}
	tmp := *cr
	meta := CommodityResponseMeta{}
	if cr.Meta != nil {
		meta = *cr.Meta
	}
	meta.Cover = cover
	tmp.Meta = &meta
	return &tmp
}

// WithLinkedItems attaches the summaries of the items the commodity's custom
// fields link to. Returns a shallow copy; an empty map changes nothing.
func (cr *CommodityResponse) WithLinkedItems(items map[string]LinkedItemSummary) *CommodityResponse {
	if len(items) == 0 {
		return cr
	}
	tmp := *cr
	meta := CommodityResponseMeta{}
	if cr.Meta != nil {
		meta = *cr.Meta
	}
	meta.LinkedItems = items
	tmp.Meta = &meta
	return &tmp
}

// WithStatusCode sets the HTTP response status code for the CommodityResponse.
func (cr *CommodityResponse) WithStatusCode(statusCode int) *CommodityResponse {
	tmp := *cr
	tmp.HTTPStatusCode = statusCode
	return &tmp
}

// Render renders the CommodityResponse as an HTTP response.
func (cr *CommodityResponse) Render(_w http.ResponseWriter, r *http.Request) error {
	render.Status(r, statusCodeDef(cr.HTTPStatusCode, http.StatusOK))
	return nil
}

// CommoditiesMeta is a meta information for CommoditiesResponse.
type CommoditiesMeta struct {
	Commodities int `json:"commodities" example:"1" format:"int64"`
	Page        int `json:"page" example:"1" format:"int64"`
	PerPage     int `json:"per_page" example:"50" format:"int64"`
	TotalPages  int `json:"total_pages" example:"1" format:"int64"`

	// Covers maps commodity id → resolved cover image. Empty (omitted) for
	// commodities without an attached photo. The FE renders the largest
	// thumbnail that fits the slot and falls back to the type emoji when
	// the entry is absent. Issue #1451 ships option (A) — first photo by
	// `created_at` ASC; option (B) `cover_file_id` override is filed as a
	// follow-up sub-issue.
	Covers map[string]CommodityCover `json:"covers,omitempty"`

	// Matches maps commodity id → the fields the search text (`q`) was
	// found in, so the list can say why an item matched. Omitted when the
	// request has no `q`.
	Matches map[string][]registry.CommoditySearchMatch `json:"matches,omitempty"`

	// LinkedItems names, per item ID, the items the listed items' "link to
	// an item" custom fields point at, with whether each is in Trash.
	// Omitted when no listed item has such a value.
	LinkedItems map[string]LinkedItemSummary `json:"linked_items,omitempty"`

	// SelectionDigest names the set of items the query selects, on every
	// page: the hex SHA-256 of their sorted ids (commodityquery.Digest). A
	// bulk action on the query sends it back unchanged as expected_digest,
	// and is refused when the query no longer selects exactly these items.
	// Omitted when the query selects no items, more than a bulk action takes
	// (500), or items in Trash, and when the items changed while the list was
	// read or the lookup failed; a client then offers no bulk action on the
	// query.
	SelectionDigest string `json:"selection_digest,omitempty" example:"1eb7c54d52831bbfe8942af0b1c56b7409523a59ed6ca99c1174fef7eb32c1b5"`
}

// CommoditiesResponse is an object that holds a list of commodities information.
type CommoditiesResponse struct {
	Data []CommodityData `json:"data"`
	Meta CommoditiesMeta `json:"meta"`
}

// NewCommoditiesResponse creates a new CommoditiesResponse instance with pagination metadata.
func NewCommoditiesResponse(commodities []*models.Commodity, total, page, perPage int) *CommoditiesResponse {
	return NewCommoditiesResponseWithCovers(commodities, total, page, perPage, nil)
}

// NewCommoditiesResponseWithCovers is NewCommoditiesResponse plus a per-id
// cover map embedded under `meta.covers`. Pass nil when the caller cannot
// compute covers (e.g. error path or unauthenticated context); the FE
// already handles the absent-cover fallback.
func NewCommoditiesResponseWithCovers(commodities []*models.Commodity, total, page, perPage int, covers map[string]CommodityCover) *CommoditiesResponse {
	commodityData := make([]CommodityData, 0) // must be an empty array instead of nil due to JSON serialization
	for _, l := range commodities {
		l := *l
		commodityData = append(commodityData, CommodityData{
			ID:         l.ID,
			Type:       "commodities",
			Attributes: &l,
		})
	}

	meta := CommoditiesMeta{
		Commodities: total,
		Page:        page,
		PerPage:     perPage,
		TotalPages:  ComputeTotalPages(total, perPage),
	}
	if len(covers) > 0 {
		meta.Covers = covers
	}

	return &CommoditiesResponse{
		Data: commodityData,
		Meta: meta,
	}
}

// WithMatches sets meta.matches; an empty map leaves it out.
func (cr *CommoditiesResponse) WithMatches(matches map[string][]registry.CommoditySearchMatch) *CommoditiesResponse {
	if len(matches) > 0 {
		cr.Meta.Matches = matches
	}
	return cr
}

// WithSelectionDigest sets meta.selection_digest.
func (cr *CommoditiesResponse) WithSelectionDigest(digest string) *CommoditiesResponse {
	cr.Meta.SelectionDigest = digest
	return cr
}

// WithLinkedItems sets meta.linked_items; an empty map leaves it out.
func (cr *CommoditiesResponse) WithLinkedItems(items map[string]LinkedItemSummary) *CommoditiesResponse {
	if len(items) > 0 {
		cr.Meta.LinkedItems = items
	}
	return cr
}

// Render renders the CommoditiesResponse as an HTTP response.
func (*CommoditiesResponse) Render(_w http.ResponseWriter, r *http.Request) error {
	render.Status(r, http.StatusOK)
	return nil
}

// CommodityRequest is an object that holds commodity data information.
type CommodityRequest struct {
	Data *CommodityData `json:"data"`
}

// CommodityData is an object that holds commodity data information.
type CommodityData struct {
	ID         string            `json:"id,omitempty"`
	Type       string            `json:"type" example:"commodities" enums:"commodities"`
	Attributes *models.Commodity `json:"attributes"`
}

func (cd *CommodityData) ValidateWithContext(ctx context.Context) error {
	fields := make([]*validation.FieldRules, 0)
	fields = append(fields,
		validation.Field(&cd.Type, validation.Required, validation.In("commodities")),
		validation.Field(&cd.Attributes, validation.Required),
	)

	// Only reject ID fields in CREATE requests (POST), allow them in UPDATE requests (PUT)
	if httpMethod, ok := ctx.Value(httpMethodKey).(string); ok && httpMethod == "POST" {
		fields = append(fields,
			validation.Field(&cd.ID, validation.Empty.Error("ID field not allowed in create requests")),
		)
	}

	return validation.ValidateStructWithContext(ctx, cd, fields...)
}

var _ render.Binder = (*CommodityRequest)(nil)

// Bind binds the commodity data from the request to the CommodityRequest object.
func (cr *CommodityRequest) Bind(r *http.Request) error {
	// Add HTTP method to context for validation
	ctx := context.WithValue(r.Context(), httpMethodKey, r.Method)
	err := cr.ValidateWithContext(ctx)
	if err != nil {
		return err
	}

	// For UPDATE requests, set the ID from the request data
	if r.Method == "PUT" && cr.Data.ID != "" {
		cr.Data.Attributes.ID = cr.Data.ID
	}

	return nil
}

// ValidateWithContext validates the commodity request data.
func (cr *CommodityRequest) ValidateWithContext(ctx context.Context) error {
	fields := make([]*validation.FieldRules, 0)
	fields = append(fields,
		validation.Field(&cr.Data, validation.Required),
	)
	return validation.ValidateStructWithContext(ctx, cr, fields...)
}

// CommodityCoverRequest is the body for `PATCH /commodities/{id}/cover`
// (issue #1451 option B). The `attributes.file_id` field is a JSON-API-
// style PATCH: a non-empty string sets the explicit override; null or an
// empty string clears it (the resolver falls back to the first photo).
type CommodityCoverRequest struct {
	Data *CommodityCoverRequestData `json:"data"`
}

// CommodityCoverRequestData is the payload of a CommodityCoverRequest.
type CommodityCoverRequestData struct {
	Type       string                          `json:"type" example:"commodity_cover" enums:"commodity_cover"`
	Attributes CommodityCoverRequestAttributes `json:"attributes"`
}

// CommodityCoverRequestAttributes carries the only mutable field on the
// cover endpoint: the file id. `*string` distinguishes "clear the
// override" (null / empty) from "leave alone" — though the endpoint is
// always a write, so an absent value is treated the same as null.
type CommodityCoverRequestAttributes struct {
	FileID *string `json:"file_id"`
}

var _ render.Binder = (*CommodityCoverRequest)(nil)

// Bind validates the request body. The endpoint is intentionally narrow
// — only `data.type` and `data.attributes.file_id` are read; anything
// else is ignored.
func (ccr *CommodityCoverRequest) Bind(_ *http.Request) error {
	return ccr.Validate()
}

// Validate enforces the JSON-API envelope shape. The file_id value
// itself is validated by the handler against the live commodity (to
// confirm the file belongs to this commodity and is an image), since
// that check needs a registry call.
func (ccr *CommodityCoverRequest) Validate() error {
	if ccr.Data == nil {
		return validation.NewError("data_required", "data is required")
	}
	return validation.ValidateStruct(ccr.Data,
		validation.Field(&ccr.Data.Type, validation.Required, validation.In("commodity_cover")),
	)
}

// CommodityDraftMarkRequest is the body for `PATCH /commodities/{id}/draft`:
// it sets or clears the item's draft mark and changes nothing else.
type CommodityDraftMarkRequest struct {
	Data *CommodityDraftMarkRequestData `json:"data"`
}

// CommodityDraftMarkRequestData is the payload of a CommodityDraftMarkRequest.
type CommodityDraftMarkRequestData struct {
	Type       string                              `json:"type" example:"commodity_draft_mark" enums:"commodity_draft_mark"`
	Attributes CommodityDraftMarkRequestAttributes `json:"attributes"`
}

// CommodityDraftMarkRequestAttributes carries the mark: true marks the item
// as draft, false marks it as reviewed.
type CommodityDraftMarkRequestAttributes struct {
	Draft *bool `json:"draft"`
}

var _ render.Binder = (*CommodityDraftMarkRequest)(nil)

// Bind validates the request body.
func (r *CommodityDraftMarkRequest) Bind(_ *http.Request) error {
	return r.Validate()
}

// Validate enforces the envelope shape and requires the mark.
func (r *CommodityDraftMarkRequest) Validate() error {
	if r.Data == nil {
		return validation.NewError("data_required", "data is required")
	}
	return validation.ValidateStruct(r.Data,
		validation.Field(&r.Data.Type, validation.Required, validation.In("commodity_draft_mark")),
		validation.Field(&r.Data.Attributes, validation.By(func(any) error {
			if r.Data.Attributes.Draft == nil {
				return validation.NewError("draft_required", "attributes.draft is required")
			}
			return nil
		})),
	)
}

// CommodityTagCountsResponse is the payload of GET /commodities/tag-counts:
// a flat envelope, like GET /tags/stats, holding per tag slug the number of
// items the query selects.
type CommodityTagCountsResponse struct {
	Data registry.CommodityTagCounts `json:"data"`
}

func NewCommodityTagCountsResponse(counts registry.CommodityTagCounts) *CommodityTagCountsResponse {
	return &CommodityTagCountsResponse{Data: counts}
}

func (*CommodityTagCountsResponse) Render(_ http.ResponseWriter, r *http.Request) error {
	render.Status(r, http.StatusOK)
	return nil
}

// CommodityCountsResponse is the payload of GET /commodities/counts: a flat
// envelope, like GET /commodities/tag-counts.
type CommodityCountsResponse struct {
	Data CommodityCounts `json:"data"`
}

// CommodityCounts is how many items the group has per type and per warranty
// status.
type CommodityCounts struct {
	// Types maps an item type slug to the number of items outside Trash of
	// that type, drafts and inactive items included. Every item has one
	// type, so the counts add up to the group's items.
	Types map[string]int `json:"types"`
	// WarrantyStatuses counts, per warranty status, the items GET
	// /commodities lists with include_inactive=false (not drafts, in use),
	// as its warranty_status filter selects them at the time of the request.
	WarrantyStatuses registry.CommodityWarrantyCounts `json:"warranty_statuses"`
}

func NewCommodityCountsResponse(types map[models.CommodityType]int, warranties registry.CommodityWarrantyCounts) *CommodityCountsResponse {
	out := make(map[string]int, len(types))
	for typ, n := range types {
		out[string(typ)] = n
	}
	return &CommodityCountsResponse{Data: CommodityCounts{Types: out, WarrantyStatuses: warranties}}
}

func (*CommodityCountsResponse) Render(_ http.ResponseWriter, r *http.Request) error {
	render.Status(r, http.StatusOK)
	return nil
}

// CommodityBrandsResponse is the payload of GET /commodities/brands: the
// brands the group's items carry, most used first.
type CommodityBrandsResponse struct {
	Data []registry.CommodityBrandCount `json:"data"`
}

func NewCommodityBrandsResponse(brands []registry.CommodityBrandCount) *CommodityBrandsResponse {
	if brands == nil {
		brands = []registry.CommodityBrandCount{}
	}
	return &CommodityBrandsResponse{Data: brands}
}

func (*CommodityBrandsResponse) Render(_ http.ResponseWriter, r *http.Request) error {
	render.Status(r, http.StatusOK)
	return nil
}
