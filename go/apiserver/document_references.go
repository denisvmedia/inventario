package apiserver

import (
	"errors"
	"maps"
	"net/http"
	"slices"

	"github.com/go-chi/chi/v5"
	"github.com/go-chi/render"
	"github.com/jellydator/validation"

	"go.5x5.cz/inventario/jsonapi"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// @Summary List document references for items
// @Description Each reference includes the IDs of all its linked items in the group. Response metadata provides their names and whether they are in Trash.
// @Tags document_references
// @Produce json-api
// @Param groupSlug path string true "Group slug"
// @Param commodity_id query string true "Item IDs, comma-separated, up to 200"
// @Success 200 {object} jsonapi.DocumentReferencesResponse "OK"
// @Failure 422 {object} jsonapi.Errors "Missing or too many item IDs"
// @Router /g/{groupSlug}/document-references [get].
func listDocumentReferences(w http.ResponseWriter, r *http.Request) {
	const maxIDs = 200
	ids := splitIDs(r.URL.Query().Get("commodity_id"))
	if len(ids) == 0 || len(ids) > maxIDs {
		_ = unprocessableEntityError(w, r, validation.Errors{
			"commodity_id": validation.NewError("validation_document_reference_ids", "provide between 1 and 200 item IDs"),
		})
		return
	}
	set := RegistrySetFromContext(r.Context())
	refs, err := set.DocumentReferenceRegistry.ListByCommodities(r.Context(), ids...)
	if err != nil {
		_ = renderEntityError(w, r, err)
		return
	}
	linked := map[string]struct{}{}
	for _, ref := range refs {
		for _, id := range ref.CommodityIDs {
			linked[id] = struct{}{}
		}
	}
	names, err := set.CommodityRegistry.GetNames(r.Context(), slices.Collect(maps.Keys(linked)))
	if err != nil {
		_ = renderEntityError(w, r, err)
		return
	}
	out := jsonapi.NewDocumentReferencesResponse(refs)
	if len(names) != 0 {
		out.Meta = &jsonapi.DocumentReferencesMeta{LinkedItems: make(map[string]jsonapi.LinkedItemSummary, len(names))}
		for _, item := range names {
			out.Meta.LinkedItems[item.ID] = jsonapi.LinkedItemSummary{Name: item.Name, Trashed: item.Trashed}
		}
	}
	render.JSON(w, r, out)
}

// @Summary Preview a document reference
// @Description Returns the title and number of linked items for this address in the current group. The URL is carried in the body and is never opened by Inventario.
// @Tags document_references
// @Accept json-api
// @Produce json-api
// @Param groupSlug path string true "Group slug"
// @Param reference body jsonapi.AttachDocumentReferenceRequest true "Document URL"
// @Success 200 {object} jsonapi.DocumentReferencePreviewResponse "OK"
// @Failure 422 {object} jsonapi.Errors "Invalid URL"
// @Router /g/{groupSlug}/document-references/preview [post].
func previewDocumentReference(w http.ResponseWriter, r *http.Request) {
	var input jsonapi.AttachDocumentReferenceRequest
	if err := render.Bind(r, &input); err != nil {
		_ = unprocessableEntityError(w, r, err)
		return
	}
	ref, err := models.NewDocumentReference(r.Context(), input.Data.Attributes.URL, "")
	if err != nil {
		_ = unprocessableEntityError(w, r, err)
		return
	}
	reg := RegistrySetFromContext(r.Context()).DocumentReferenceRegistry
	result := jsonapi.DocumentReferencePreview{Title: ref.Title, SourceName: ref.SourceName}
	existing, err := reg.FindByURL(r.Context(), *ref)
	if err == nil {
		result.Title = existing.Reference.Title
		result.LinkedItems = len(existing.CommodityIDs)
	} else if !errors.Is(err, registry.ErrNotFound) {
		_ = renderEntityError(w, r, err)
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	render.JSON(w, r, jsonapi.DocumentReferencePreviewResponse{Meta: result})
}

// @Summary Link an external document to an item
// @Description Reuses a reference in the group when its normalized URL matches.
// @Tags document_references
// @Accept json-api
// @Produce json-api
// @Param groupSlug path string true "Group slug"
// @Param commodityID path string true "Item ID"
// @Param reference body jsonapi.AttachDocumentReferenceRequest true "Document URL and optional title"
// @Success 200 {object} jsonapi.DocumentReferenceResponse "Linked an existing reference"
// @Success 201 {object} jsonapi.DocumentReferenceResponse "Created and linked"
// @Failure 404 {object} jsonapi.Errors "Item not found"
// @Failure 422 {object} jsonapi.Errors "Invalid URL or title"
// @Router /g/{groupSlug}/commodities/{commodityID}/document-references [post].
func attachDocumentReference(w http.ResponseWriter, r *http.Request) {
	var input jsonapi.AttachDocumentReferenceRequest
	if err := render.Bind(r, &input); err != nil {
		_ = unprocessableEntityError(w, r, err)
		return
	}
	fields := input.Data.Attributes
	ref, err := models.NewDocumentReference(r.Context(), fields.URL, fields.Title)
	if err != nil {
		_ = unprocessableEntityError(w, r, err)
		return
	}
	reg := RegistrySetFromContext(r.Context()).DocumentReferenceRegistry
	link, created, err := reg.Attach(r.Context(), chi.URLParam(r, "commodityID"), *ref)
	if err != nil {
		_ = renderEntityError(w, r, err)
		return
	}
	if created {
		render.Status(r, http.StatusCreated)
	}
	render.JSON(w, r, jsonapi.NewDocumentReferenceResponse(link))
}

// @Summary Rename a document reference
// @Tags document_references
// @Accept json-api
// @Produce json-api
// @Param groupSlug path string true "Group slug"
// @Param referenceID path string true "Document reference ID"
// @Param reference body jsonapi.RenameDocumentReferenceRequest true "New title"
// @Success 200 {object} jsonapi.DocumentReferenceResponse "Renamed"
// @Failure 404 {object} jsonapi.Errors "Reference not found"
// @Failure 422 {object} jsonapi.Errors "Invalid title or ID"
// @Router /g/{groupSlug}/document-references/{referenceID} [patch].
func renameDocumentReference(w http.ResponseWriter, r *http.Request) {
	var input jsonapi.RenameDocumentReferenceRequest
	if err := render.Bind(r, &input); err != nil {
		_ = unprocessableEntityError(w, r, err)
		return
	}
	id := chi.URLParam(r, "referenceID")
	if input.Data.ID != "" && input.Data.ID != id {
		_ = unprocessableEntityError(w, r, validation.Errors{
			"id": validation.NewError("validation_id_mismatch", "must match the ID in the path"),
		})
		return
	}
	reg := RegistrySetFromContext(r.Context()).DocumentReferenceRegistry
	ref, err := reg.Rename(r.Context(), id, input.Data.Attributes.Title)
	if err != nil {
		if _, ok := errors.AsType[validation.Errors](err); ok {
			_ = unprocessableEntityError(w, r, err)
		} else {
			_ = renderEntityError(w, r, err)
		}
		return
	}
	render.JSON(w, r, jsonapi.NewDocumentReferenceResponse(ref))
}

// @Summary Unlink a document reference from an item
// @Description Removes the group reference after its last item is unlinked.
// @Tags document_references
// @Produce json-api
// @Param groupSlug path string true "Group slug"
// @Param commodityID path string true "Item ID"
// @Param referenceID path string true "Document reference ID"
// @Success 204 "Unlinked"
// @Failure 404 {object} jsonapi.Errors "Item or link not found"
// @Router /g/{groupSlug}/commodities/{commodityID}/document-references/{referenceID} [delete].
func detachDocumentReference(w http.ResponseWriter, r *http.Request) {
	reg := RegistrySetFromContext(r.Context()).DocumentReferenceRegistry
	err := reg.Detach(r.Context(), chi.URLParam(r, "commodityID"), chi.URLParam(r, "referenceID"))
	if err != nil {
		_ = renderEntityError(w, r, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
