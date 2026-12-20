package apiserver

import (
	"errors"
	"net/http"

	"github.com/go-chi/render"
	"github.com/jellydator/validation"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/jsonapi"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/services"
)

// Error codes of the move to another group.
const (
	codeGroupMoveUnavailable     = "group_move.unavailable"
	codeGroupMoveTargetNotFound  = "group_move.target_not_found"
	codeGroupMoveTargetForbidden = "group_move.target_forbidden"
	codeGroupMoveSameGroup       = "group_move.same_group"
	codeGroupMoveAreaNotFound    = "group_move.area_not_found"
	codeGroupMoveLentOut         = "group_move.lent_out"
	codeGroupMoveInTrash         = "group_move.in_trash"
	codeGroupMoveCurrencyChanged = "group_move.currency_changed"
)

// resolveGroupMoveTarget checks the target group of a move and answers the
// request when it cannot be used. It returns the target group, or nil after
// an error was rendered.
func (api *commoditiesAPI) resolveGroupMoveTarget(w http.ResponseWriter, r *http.Request, slug string) (user *models.User, source, target *models.LocationGroup) {
	user = appctx.UserFromContext(r.Context())
	source = groupFromContext(r.Context())
	if user == nil || source == nil {
		_ = internalServerError(w, r, errors.New("user or group missing from context"))
		return nil, nil, nil
	}
	target, err := api.groupMoveService.ResolveTarget(r.Context(), user, source, slug)
	if err != nil {
		renderGroupMoveError(w, r, err)
		return nil, nil, nil
	}
	// A token limited to one group may not write to another one.
	if !apiTokenAllowsGroup(r, target.ID) {
		renderAPITokenGroupNotAllowed(w, r)
		return nil, nil, nil
	}
	return user, source, target
}

// renderGroupMoveError answers a move that could not be done.
func renderGroupMoveError(w http.ResponseWriter, r *http.Request, err error) {
	switch {
	case errors.Is(err, services.ErrGroupMoveUnavailable):
		_ = codedBadRequestError(w, r, err, codeGroupMoveUnavailable)
	case errors.Is(err, services.ErrGroupMoveTargetNotFound):
		_ = codedUnprocessableEntityError(w, r, err, codeGroupMoveTargetNotFound)
	case errors.Is(err, services.ErrGroupMoveTargetForbidden):
		_ = codedForbiddenError(w, r, err, codeGroupMoveTargetForbidden)
	case errors.Is(err, services.ErrGroupMoveTargetMigrating):
		_ = lockedError(w, r, err, codeCurrencyMigrationLocked, nil)
	case errors.Is(err, registry.ErrTargetGroupNotActive):
		_ = codedUnprocessableEntityError(w, r, err, codeGroupMoveTargetNotFound)
	case errors.Is(err, registry.ErrTargetCurrencyChanged):
		_ = codedConflictError(w, r, err, codeGroupMoveCurrencyChanged, nil)
	case errors.Is(err, registry.ErrSameGroup):
		_ = codedUnprocessableEntityError(w, r, err, codeGroupMoveSameGroup)
	case errors.Is(err, registry.ErrTargetAreaNotFound):
		_ = codedUnprocessableEntityError(w, r, err, codeGroupMoveAreaNotFound)
	case errors.Is(err, registry.ErrCommodityLentOut):
		_ = codedConflictError(w, r, err, codeGroupMoveLentOut, nil)
	case errors.Is(err, registry.ErrCommodityInTrash):
		_ = codedConflictError(w, r, err, codeGroupMoveInTrash, nil)
	case isValidationError(err):
		_ = unprocessableEntityError(w, r, err)
	default:
		_ = renderEntityError(w, r, err)
	}
}

// moveCommodityToGroup moves one item to another group.
// @Summary Move a commodity to another group
// @Description Move the item to another group of the tenant, into area_id of that group or into no area.
// @Description The item keeps its id. Its files, history, loans, services, maintenance, reminders, warranty reminders, supply links and custom field values go with it.
// @Description Its tags, seller, item type and custom fields are matched by name in the target group, and created there when missing.
// @Description It gets its old asset number when that number is free in the target group, otherwise the next one.
// @Description A file that other things of the source group also use stays there, and the item gets a copy of it. Custom field values that link to other items are dropped.
// @Description External document references follow the item and reuse matching URLs in the target group. Other source items keep their links.
// @Description The prices in the group currency (converted purchase price, current value) are kept when both groups use the same currency.
// @Description Otherwise they become unknown unless set_prices gives them in the target currency, and the item must still pass validation there.
// @Description The user needs the user role or higher in both groups. An item that is lent out or in Trash cannot move.
// @Description Conflicts (409): group_move.lent_out, the item is lent out; group_move.in_trash, the item is in Trash;
// @Description group_move.currency_changed, the target group's currency is not expected_currency (or the one it had when the request began): read it again and give the prices in it.
// @Tags commodities
// @Accept json-api
// @Produce json-api
// @Param groupSlug path string true "Group slug"
// @Param commodityID path string true "Commodity ID"
// @Param body body jsonapi.CommodityGroupMoveRequest true "The target group, area and prices"
// @Success 200 {object} jsonapi.CommodityGroupMoveResponse "The item is in the target group"
// @Failure 400 {object} jsonapi.Errors "group_move.unavailable: the server cannot move items between groups"
// @Failure 403 {object} jsonapi.Errors "group_move.target_forbidden: the user may not add items to the target group"
// @Failure 404 {object} jsonapi.Errors "The item does not exist"
// @Failure 409 {object} jsonapi.Errors "group_move.lent_out, group_move.in_trash or group_move.currency_changed; see the description"
// @Failure 422 {object} jsonapi.Errors "Bad body, group_move.target_not_found, group_move.same_group, group_move.area_not_found, or the item does not pass validation in the target group"
// @Failure 423 {object} jsonapi.Errors "currency_migration.locked: the target group is changing its currency"
// @Router /g/{groupSlug}/commodities/{commodityID}/move-to-group [post].
func (api *commoditiesAPI) moveCommodityToGroup(w http.ResponseWriter, r *http.Request) {
	commodity := commodityFromContext(r.Context())
	if commodity == nil {
		_ = unprocessableEntityError(w, r, errors.New("commodity not found in context"))
		return
	}
	var input jsonapi.CommodityGroupMoveRequest
	if err := render.Bind(r, &input); err != nil {
		_ = unprocessableEntityError(w, r, err)
		return
	}
	attrs := input.Data.Attributes
	user, source, target := api.resolveGroupMoveTarget(w, r, attrs.TargetGroup)
	if target == nil {
		return
	}
	req := services.GroupMoveRequest{
		User:             user,
		Source:           source,
		Target:           target,
		CommodityID:      commodity.ID,
		AreaID:           attrs.AreaID,
		ExpectedCurrency: models.Currency(attrs.ExpectedCurrency),
	}
	if attrs.SetPrices {
		req.Prices = &registry.CommodityGroupMovePrices{
			ConvertedOriginalPrice: attrs.ConvertedOriginalPrice,
			CurrentPrice:           attrs.CurrentPrice,
		}
	}
	result, err := api.groupMoveService.Move(r.Context(), req)
	if err != nil {
		renderGroupMoveError(w, r, err)
		return
	}
	resp := &jsonapi.CommodityGroupMoveResponse{Data: &jsonapi.CommodityGroupMoveResponseData{
		Type: "commodities",
		ID:   result.Commodity.ID,
		Attributes: &jsonapi.CommodityGroupMoveResultAttrs{
			TargetGroup:        target.Slug,
			AssetNumber:        result.Commodity.AssetNumber,
			CopiedFiles:        len(result.CopiedFileIDs),
			DroppedFieldValues: result.DroppedFieldValues,
		},
	}}
	render.Status(r, http.StatusOK)
	if err := render.Render(w, r, resp); err != nil {
		_ = internalServerError(w, r, err)
	}
}

// bulkMoveCommoditiesToGroup moves several items to another group.
// @Summary Bulk-move commodities to another group
// @Description Move the selected items to another group of the tenant, into area_id of that group or into no area, each as POST /commodities/{id}/move-to-group moves it without set_prices.
// @Description When the groups use different currencies, an item whose only price is in the source currency fails validation; move it alone to give its prices.
// @Description The items are given as ids (at most 100) or as a query with the count and digest of the items it was seen to select (at most 500); see POST /commodities/bulk-update for the selection rules.
// @Description A failed item does not stop the others. Failure codes: not_found, invalid, lent_out, in_trash, failed.
// @Description expected_currency, when given, is the target currency the client showed; an item moved after the target's currency changed fails.
// @Tags commodities
// @Accept json-api
// @Produce json-api
// @Param groupSlug path string true "Group slug"
// @Param body body jsonapi.BulkGroupMoveRequest true "The items, the target group and area"
// @Success 200 {object} jsonapi.BulkResultResponse "Per-id outcome"
// @Failure 400 {object} jsonapi.Errors "group_move.unavailable, or the query is not a valid item query"
// @Failure 403 {object} jsonapi.Errors "group_move.target_forbidden: the user may not add items to the target group"
// @Failure 409 {object} jsonapi.Errors "bulk.selection_changed"
// @Failure 422 {object} jsonapi.Errors "Bad body, group_move.target_not_found, group_move.same_group, group_move.area_not_found or bulk.too_many"
// @Failure 423 {object} jsonapi.Errors "currency_migration.locked: the target group is changing its currency"
// @Router /g/{groupSlug}/commodities/bulk-move-to-group [post].
func (api *commoditiesAPI) bulkMoveCommoditiesToGroup(w http.ResponseWriter, r *http.Request) {
	regSet := RegistrySetFromContext(r.Context())
	if regSet == nil {
		http.Error(w, "Registry set not found in context", http.StatusInternalServerError)
		return
	}
	var input jsonapi.BulkGroupMoveRequest
	if err := render.Bind(r, &input); err != nil {
		_ = unprocessableEntityError(w, r, err)
		return
	}
	attrs := input.Data.Attributes
	user, source, target := api.resolveGroupMoveTarget(w, r, attrs.TargetGroup)
	if target == nil {
		return
	}
	// A missing area is one error for the request, not a failure per item.
	if attrs.AreaID != "" {
		ok, err := api.groupMoveService.AreaInGroup(r.Context(), target, attrs.AreaID)
		if err != nil {
			_ = renderEntityError(w, r, err)
			return
		}
		if !ok {
			_ = codedUnprocessableEntityError(w, r, validation.Errors{
				"area_id": validation.NewError("area_not_found", "the area is not in the target group"),
			}, codeGroupMoveAreaNotFound)
			return
		}
	}
	targets, ok := resolveCommoditySelection(w, r, regSet, &attrs.CommodityBulkSelection)
	if !ok {
		return
	}
	renderBulkOutcome(w, r, "commodities", api.groupMoveService.MoveMany(r.Context(), user, source, target, targets, attrs.AreaID, models.Currency(attrs.ExpectedCurrency)))
}
