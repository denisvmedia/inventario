package apiserver

import (
	"net/http"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/jsonapi"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/services"
)

// includeCovers is the `include` token that asks a follow-up list (loans,
// services, maintenance, upcoming, inbox) for each item's cover photo.
// Without it the lists read no photos and sign no URLs, so a request that
// only counts, such as the sidebar's, stays cheap.
const includeCovers = "covers"

// newCommodityCoverService builds the cover resolver a router uses to put
// item photos on its responses, signing thumbnail URLs with the server's
// file signing key and URL lifetime.
func newCommodityCoverService(params Params) *services.CommodityCoverService {
	return services.NewCommodityCoverService(services.NewFileSigningService(params.FileSigningKey, params.FileURLExpiration))
}

// resolveCommodityCovers resolves the covers of a page of items in one
// CommodityCoverService.ResolveMany call and returns them keyed by item ID,
// with thumbnail URLs signed for the requesting user and bound to their
// session. An item without a usable photo, a nil item and an item that
// appears twice add nothing extra. Returns nil when nothing resolves, when
// the request carries no user, or when covers is nil.
func resolveCommodityCovers(r *http.Request, covers *services.CommodityCoverService, fileReg registry.FileRegistry, commodities []*models.Commodity) map[string]jsonapi.CommodityCover {
	if covers == nil || len(commodities) == 0 {
		return nil
	}
	ctx := r.Context()
	user := appctx.UserFromContext(ctx)
	if user == nil {
		return nil
	}
	seen := make(map[string]struct{}, len(commodities))
	unique := make([]*models.Commodity, 0, len(commodities))
	for _, c := range commodities {
		if c == nil || c.ID == "" {
			continue
		}
		if _, ok := seen[c.ID]; ok {
			continue
		}
		seen[c.ID] = struct{}{}
		unique = append(unique, c)
	}
	resolved := covers.ResolveMany(ctx, fileReg, unique, user.ID, services.ExtractSessionBinding(r))
	if len(resolved) == 0 {
		return nil
	}
	out := make(map[string]jsonapi.CommodityCover, len(resolved))
	for id, cov := range resolved {
		out[id] = commodityCoverDTO(cov)
	}
	return out
}

// commodityCoverDTO converts a resolved cover to its wire shape.
func commodityCoverDTO(cov services.ResolvedCover) jsonapi.CommodityCover {
	return jsonapi.CommodityCover{
		FileID:     cov.FileID,
		Thumbnails: cov.Thumbnails,
		Source:     string(cov.Source),
	}
}

// commoditiesOf returns the non-nil items of an id-to-item map, in no
// particular order, for resolving their covers in one call.
func commoditiesOf(byID map[string]*models.Commodity) []*models.Commodity {
	out := make([]*models.Commodity, 0, len(byID))
	for _, c := range byID {
		if c != nil {
			out = append(out, c)
		}
	}
	return out
}
