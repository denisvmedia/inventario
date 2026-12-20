package apiserver

import (
	"encoding/json"
	"errors"
	"net/http"

	"github.com/go-chi/render"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/services"
)

type DeliveredDocumentScanSetting struct {
	Enabled   bool `json:"enabled"`
	Available bool `json:"available"`
}

type DeliveredDocumentScanResponse struct {
	Data DeliveredDocumentScanSetting `json:"data"`
}

type DeliveredDocumentScanRequest struct {
	Enabled *bool `json:"enabled"`
}

// @Summary Read whether a group scans delivered documents
// @Description Available reports whether the group can scan. Requires a group admin.
// @Tags groups
// @Produce json
// @Param groupID path string true "Group ID"
// @Success 200 {object} DeliveredDocumentScanResponse "OK"
// @Failure 403 "Group admin role required"
// @Router /groups/{groupID}/ai-vision/delivered-documents [get].
func (api *groupsAPI) getDeliveredDocumentScan(w http.ResponseWriter, r *http.Request) {
	group := groupFromContext(r.Context())
	ctx := appctx.WithGroup(r.Context(), group)
	render.JSON(w, r, DeliveredDocumentScanResponse{Data: DeliveredDocumentScanSetting{
		Enabled: group.Settings.ScanDeliveredDocuments(), Available: api.scan.EnabledFor(ctx, group.TenantID),
	}})
}

// @Summary Choose whether a group scans delivered documents
// @Description Applies to new deliveries that contain a file accepted by batch intake. Requires a group admin.
// @Tags groups
// @Accept json
// @Produce json
// @Param groupID path string true "Group ID"
// @Param setting body DeliveredDocumentScanRequest true "Scan delivered documents"
// @Success 200 {object} DeliveredDocumentScanResponse "OK"
// @Failure 403 "Group admin role required"
// @Failure 422 "An enabled value and an available provider are required"
// @Router /groups/{groupID}/ai-vision/delivered-documents [put].
func (api *groupsAPI) putDeliveredDocumentScan(w http.ResponseWriter, r *http.Request) {
	var req DeliveredDocumentScanRequest
	if !decodeAdminBody(w, r, &req) {
		return
	}
	if req.Enabled == nil {
		_ = unprocessableEntityError(w, r, errors.New("enabled is required"))
		return
	}
	group := groupFromContext(r.Context())
	ctx := appctx.WithGroup(r.Context(), group)
	if !api.scan.EnabledFor(ctx, group.TenantID) {
		_ = unprocessableEntityError(w, r, services.ErrScanProviderDisabled)
		return
	}
	value := json.RawMessage("false")
	if *req.Enabled {
		value = json.RawMessage("true")
	}
	if err := api.factorySet.LocationGroupRegistry.SetSettingsKey(ctx, group.ID, models.ScanDeliveredDocumentsKey, value, nil); err != nil {
		_ = renderEntityError(w, r, err)
		return
	}
	render.JSON(w, r, DeliveredDocumentScanResponse{Data: DeliveredDocumentScanSetting{Enabled: *req.Enabled, Available: true}})
}
