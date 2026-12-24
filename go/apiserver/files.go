package apiserver

import (
	"context"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"math"
	"mime"
	"net/http"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/go-chi/render"
	errxtrace "github.com/go-extras/errx/stacktrace"
	"github.com/jellydator/validation"
	"gocloud.dev/blob"

	"go.5x5.cz/inventario/apiserver/internal/downloadutils"
	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/assets"
	"go.5x5.cz/inventario/internal/filekit"
	"go.5x5.cz/inventario/internal/mimekit"
	"go.5x5.cz/inventario/internal/textutils"
	"go.5x5.cz/inventario/jsonapi"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/services"
)

type filesAPI struct {
	uploadLocation     string
	fileService        *services.FileService
	trashService       *services.TrashService
	fileSigningService *services.FileSigningService
	tagService         *services.TagService
	bulkService        *services.FileBulkService
	linkService        *services.FileLinkService
	factorySet         *registry.FactorySet
	thumbnailConfig    services.ThumbnailGenerationConfig
	// thumbnailService queues on-demand thumbnail jobs. It holds the per-user
	// rate limit, so the download routes share one instance.
	thumbnailService *services.ThumbnailGenerationService
}

// mergeTagParams combines the comma-separated `?tags=a,b,c` form with
// the repeatable singular `?tag=a&tag=b` alias into one trimmed,
// empty-filtered slice. Both shapes are public BE surface (#1622) so a
// caller can pick whichever fits — the FE toolbar uses comma-separated
// for multi-pill selection; tag chips link out with one `?tag=` each.
func mergeTagParams(commaSeparated string, singular []string) []string {
	var tags []string
	if commaSeparated != "" {
		for t := range strings.SplitSeq(commaSeparated, ",") {
			t = strings.TrimSpace(t)
			if t != "" {
				tags = append(tags, t)
			}
		}
	}
	for _, t := range singular {
		t = strings.TrimSpace(t)
		if t != "" {
			tags = append(tags, t)
		}
	}
	return tags
}

// parseFileCategoryParam reads the `?category=` query parameter, validating
// the value against the closed enum. Multi-value (`?category=a&category=b`)
// returns an error so the caller can render a 400; the FE tile UI is
// single-select so multi-value would always be operator error.
func parseFileCategoryParam(values []string) (*models.FileCategory, error) {
	if len(values) == 0 || values[0] == "" {
		return nil, nil
	}
	if len(values) > 1 {
		return nil, errors.New("category query parameter accepts a single value")
	}
	cat := models.FileCategory(values[0])
	if slices.Contains(models.ValidFileCategories, cat) {
		return &cat, nil
	}
	return nil, fmt.Errorf("invalid category %q (allowed: images, documents, other)", values[0])
}

// listFiles lists all files with optional filtering and pagination.
// @Summary List files
// @Description get files with optional filtering
// @Tags files
// @Accept json-api
// @Produce json-api
// @Param groupSlug path string true "Group slug"
// @Param type query string false "Filter by file type" Enums(image,document,video,audio,archive,other)
// @Param category query string false "Filter by file category" Enums(images,documents,other)
// @Param search query string false "Search in title, description, file paths, and names of the items, areas and locations a file is attached to"
// @Param picker query bool false "Attach existing: search filenames, titles, descriptions, tags, types, categories and linked inventory names. Rank by relevance, unattached first within ties. Accepts only search, page and limit."
// @Param tags query string false "Filter by tags (comma-separated)"
// @Param tag query string false "Filter by a single tag (alias for ?tags=, repeatable; backs the Files page tag chips)"
// @Param linked_entity_type query string false "Filter by linked entity type (e.g. commodity, location, area, export). Must be supplied together with linked_entity_id."
// @Param linked_entity_id query string false "Filter by linked entity id. Must be supplied together with linked_entity_type."
// @Param page query int false "Page number (1-based)" default(1)
// @Param limit query int false "Items per page" default(20)
// @Success 200 {object} jsonapi.FilesResponse "OK"
// @Failure 400 {object} jsonapi.Errors "Invalid query parameter"
// @Router /g/{groupSlug}/files [get].
func (api *filesAPI) listFiles(w http.ResponseWriter, r *http.Request) {
	// Get user-aware settings registry from context
	registrySet := RegistrySetFromContext(r.Context())
	if registrySet == nil {
		http.Error(w, "Registry set not found in context", http.StatusInternalServerError)
		return
	}

	fileReg := registrySet.FileRegistry

	// Parse query parameters
	typeParam := r.URL.Query().Get("type")
	searchParam := r.URL.Query().Get("search")
	tagsParam := r.URL.Query().Get("tags")
	// `?tag=` is the singular ergonomic alias for `?tags=`, matching the
	// usual one-tag-at-a-time chip-click flow on the Files page (#1622).
	// Repeated `?tag=` params and a comma-separated `?tags=` are merged
	// into one slice; an empty value is ignored.
	tagSingularParams := r.URL.Query()["tag"]
	pageParam := r.URL.Query().Get("page")
	limitParam := r.URL.Query().Get("limit")
	linkedEntityTypeParam := r.URL.Query().Get("linked_entity_type")
	linkedEntityIDParam := r.URL.Query().Get("linked_entity_id")

	offset, limit, err := filePagination(pageParam, limitParam)
	if err != nil {
		badRequest(w, r, err)
		return
	}

	var fileType *models.FileType
	if typeParam != "" {
		ft := models.FileType(typeParam)
		fileType = &ft
	}

	fileCategory, err := parseFileCategoryParam(r.URL.Query()["category"])
	if err != nil {
		badRequest(w, r, err)
		return
	}

	linkedEntityType, linkedEntityID, linkedErr := parseLinkedEntityParams(linkedEntityTypeParam, linkedEntityIDParam)
	if linkedErr != nil {
		badRequest(w, r, linkedErr)
		return
	}

	tags := mergeTagParams(tagsParam, tagSingularParams)

	var files []*models.FileEntity
	var total int

	var picker bool
	if raw := r.URL.Query().Get("picker"); raw != "" {
		picker, err = strconv.ParseBool(raw)
		if err != nil {
			badRequest(w, r, fmt.Errorf("picker must be a boolean"))
			return
		}
	}
	if picker && (fileType != nil || fileCategory != nil || linkedEntityType != nil || len(tags) > 0) {
		badRequest(w, r, fmt.Errorf("picker accepts only search, page and limit"))
		return
	}
	switch {
	case picker:
		files, total, err = attachmentPage(r.Context(), registrySet, strings.TrimSpace(searchParam), offset, limit)
	case searchParam != "" || len(tags) > 0:
		files, err = fileReg.Search(r.Context(), searchParam, fileType, fileCategory, tags, linkedEntityType, linkedEntityID)
		total = len(files)
		start := min(offset, total)
		files = files[start:min(start+limit, total)]
	default:
		files, total, err = fileReg.ListPaginated(r.Context(), offset, limit, fileType, fileCategory, linkedEntityType, linkedEntityID)
	}
	if err != nil {
		renderEntityError(w, r, err)
		return
	}

	// Cards and rows show where each file is attached.
	fillLinkNames(r.Context(), registrySet, files...)

	// Generate signed URLs for all files
	signedUrls := api.generateSignedURLsForFiles(r, files)

	response := jsonapi.NewFilesResponseWithSignedUrls(files, total, signedUrls)
	if err := render.Render(w, r, response); err != nil {
		internalServerError(w, r, err)
		return
	}
}

// The Files endpoint predates parsePagination's per_page=50 default
// and uses limit=20 in both the picker and the library.
func filePagination(pageParam, limitParam string) (offset, limit int, err error) {
	page, err := strconv.Atoi(pageParam)
	if err != nil || page < 1 {
		page = 1
	}
	limit, err = strconv.Atoi(limitParam)
	if err != nil || limit < 1 || limit > 100 {
		limit = 20
	}
	if page-1 > math.MaxInt/limit {
		return 0, 0, fmt.Errorf("page is out of range")
	}
	return (page - 1) * limit, limit, nil
}

func attachmentPage(ctx context.Context, set *registry.Set, search string, offset, limit int) ([]*models.FileEntity, int, error) {
	query := registry.AttachmentQuery{Search: search}
	if search != "" {
		// Match file tag labels with the picker's Unicode rules in both
		// stores, independent of the database collation.
		tags, err := set.TagRegistry.List(ctx)
		if err != nil {
			return nil, 0, err
		}
		query.TagLabels = make(map[string]string)
		for _, tag := range tags {
			if tag.Kind == models.TagKindFile {
				query.TagLabels[tag.Slug] = tag.Label
			}
		}
	}
	files, total, err := set.FileRegistry.ListForAttachment(ctx, query, offset, limit)
	if err != nil {
		return nil, 0, err
	}
	for _, file := range files {
		if file.File != nil {
			// The upload key is neither a filename nor part of the picker.
			file.File = new(*file.File)
			file.OriginalPath = ""
		}
	}
	return files, total, nil
}

// parseLinkedEntityParams reads the linked_entity_type / linked_entity_id
// query pair. Both must be non-empty together or both absent; partial pairs
// are a 400 because they would silently ignore the caller's intent.
func parseLinkedEntityParams(typeParam, idParam string) (linkedType, linkedID *string, err error) {
	if typeParam == "" && idParam == "" {
		return nil, nil, nil
	}
	if typeParam == "" || idParam == "" {
		return nil, nil, fmt.Errorf("linked_entity_type and linked_entity_id must be supplied together")
	}
	return &typeParam, &idParam, nil
}

// generateSignedURLsForFiles generates signed URLs for a list of files.
// Returns a map of file ID to URLData with signed URLs and thumbnails. Missing URLs indicate generation failures.
//
// `r` is taken (not just `ctx`) so the per-session binding can be lifted off
// the refresh_token cookie. URLs minted here will only validate when the
// same browser session presents the request — see services.ExtractSessionBinding.
func (api *filesAPI) generateSignedURLsForFiles(r *http.Request, files []*models.FileEntity) map[string]jsonapi.URLData {
	signedUrls := make(map[string]jsonapi.URLData)
	user := appctx.UserFromContext(r.Context())
	if user == nil {
		return signedUrls
	}

	binding := services.ExtractSessionBinding(r)
	for _, file := range files {
		// Generate signed URLs for file and thumbnails
		originalURL, thumbnails, err := api.fileSigningService.GenerateSignedURLsWithThumbnails(file, user.ID, binding)
		if err != nil {
			// Log error but don't fail the entire request
			// The frontend can handle missing URLs gracefully
			continue
		}

		signedUrls[file.ID] = jsonapi.URLData{
			URL:        originalURL,
			InlineURL:  bestEffortInlineURL(api.fileSigningService, file, user.ID, binding),
			Thumbnails: thumbnails,
		}
	}

	return signedUrls
}

// bestEffortInlineURL mints the inline ("Open in new tab", #1962) signed
// URL for a file, returning "" on any failure. The inline affordance is
// purely additive — the FE falls back to the attachment URL — so a signing
// error here (e.g. an extension-less file fails the ext sanity check) must
// never break the surrounding list/detail/upload response.
func bestEffortInlineURL(signing *services.FileSigningService, file *models.FileEntity, userID string, binding services.SessionBinding) string {
	fileExt := strings.TrimPrefix(file.Ext, ".")
	inlineURL, err := signing.GenerateInlineSignedURL(file.ID, fileExt, userID, binding)
	if err != nil {
		return ""
	}
	return inlineURL
}

// createFile creates a new file entity (metadata only, file must be uploaded via /uploads/files first).
// @Summary Create a file entity
// @Description create a new file entity with metadata (file upload handled separately)
// @Tags files
// @Accept json-api
// @Produce json-api
// @Param groupSlug path string true "Group slug"
// @Param file body jsonapi.FileRequest true "File metadata"
// @Success 201 {object} jsonapi.FileResponse "Created"
// @Failure 422 {object} jsonapi.Errors "Validation error"
// @Router /g/{groupSlug}/files [post].
func (api *filesAPI) createFile(w http.ResponseWriter, r *http.Request) {
	// Get user-aware settings registry from context
	registrySet := RegistrySetFromContext(r.Context())
	if registrySet == nil {
		http.Error(w, "Registry set not found in context", http.StatusInternalServerError)
		return
	}

	fileReg := registrySet.FileRegistry

	var input jsonapi.FileRequest
	if err := render.Bind(r, &input); err != nil {
		unprocessableEntityError(w, r, err)
		return
	}

	// Extract user from authenticated request context
	user := GetUserFromRequest(r)
	if user == nil {
		http.Error(w, "User context required", http.StatusInternalServerError)
		return
	}

	tagSlugs, terr := api.tagService.NormalizeAndEnsureSlugs(r.Context(), models.TagKindFile, input.Data.Attributes.Tags)
	if terr != nil {
		renderEntityError(w, r, terr)
		return
	}

	now := time.Now()
	fileEntity := models.FileEntity{
		TenantGroupAwareEntityID: models.TenantGroupAwareEntityID{
			TenantID:        user.TenantID,
			GroupID:         appctx.GroupIDFromContext(r.Context()),
			CreatedByUserID: user.ID,
		},
		Title:       input.Data.Attributes.Title,
		Description: input.Data.Attributes.Description,
		// Type and Category are placeholder defaults; both are re-derived
		// in updateFile once the upload sets the MIME type.
		Type:      models.FileTypeOther,
		Category:  models.FileCategoryOther,
		Tags:      models.StringSlice(tagSlugs),
		CreatedAt: now,
		UpdatedAt: now,
		// The blob Path/OriginalPath are intentionally left empty here.
		// This is a metadata-only create endpoint; the physical blob key
		// is populated server-side by the upload flow (/uploads/file)
		// once a real blob exists. A client-supplied path must never be
		// honored — it would let a caller point a row in their own tenant
		// at another tenant's blob key in the flat blob namespace (#1779).
		File: &models.File{
			Path:         "",
			OriginalPath: "",
			Ext:          "",
			MIMEType:     "",
		},
	}

	createdFile, err := fileReg.Create(r.Context(), fileEntity)
	if err != nil {
		renderEntityError(w, r, err)
		return
	}

	response := jsonapi.NewFileResponse(createdFile).WithStatusCode(http.StatusCreated)
	if err := render.Render(w, r, response); err != nil {
		internalServerError(w, r, err)
		return
	}
}

// apiGetFile gets a file by ID.
// @Summary Get a file
// @Description get file by ID
// @Tags files
// @Accept json-api
// @Produce json-api
// @Param groupSlug path string true "Group slug"
// @Param fileID path string true "File ID"
// @Success 200 {object} jsonapi.FileResponse "OK"
// @Failure 404 {object} jsonapi.Errors "File not found"
// @Router /g/{groupSlug}/files/{fileID} [get].
func (api *filesAPI) apiGetFile(w http.ResponseWriter, r *http.Request) {
	// Get user-aware settings registry from context
	registrySet := RegistrySetFromContext(r.Context())
	if registrySet == nil {
		http.Error(w, "Registry set not found in context", http.StatusInternalServerError)
		return
	}

	fileReg := registrySet.FileRegistry

	fileID := chi.URLParam(r, "fileID")

	file, err := fileReg.Get(r.Context(), fileID)
	if err != nil {
		renderEntityError(w, r, err)
		return
	}

	fillLinkNames(r.Context(), registrySet, file)

	// Generate signed URLs for the file
	signedUrls := api.generateSignedURLsForFiles(r, []*models.FileEntity{file})

	response := jsonapi.NewFileResponseWithSignedUrls(file, signedUrls)
	if err := render.Render(w, r, response); err != nil {
		internalServerError(w, r, err)
		return
	}
}

// updateFile updates a file's metadata.
// @Summary Update a file
// @Description Update file metadata. A field that the request leaves out keeps its value.
// @Tags files
// @Accept json-api
// @Produce json-api
// @Param groupSlug path string true "Group slug"
// @Param fileID path string true "File ID"
// @Param file body jsonapi.FileUpdateRequest true "File update data"
// @Success 200 {object} jsonapi.FileResponse "OK"
// @Failure 404 {object} jsonapi.Errors "File not found"
// @Failure 422 {object} jsonapi.Errors "Validation error"
// @Router /g/{groupSlug}/files/{fileID} [put].
func (api *filesAPI) updateFile(w http.ResponseWriter, r *http.Request) {
	// Get user-aware settings registry from context
	registrySet := RegistrySetFromContext(r.Context())
	if registrySet == nil {
		http.Error(w, "Registry set not found in context", http.StatusInternalServerError)
		return
	}

	fileReg := registrySet.FileRegistry

	fileID := chi.URLParam(r, "fileID")

	var input jsonapi.FileUpdateRequest
	if err := render.Bind(r, &input); err != nil {
		unprocessableEntityError(w, r, err)
		return
	}

	if fileID != input.Data.ID {
		unprocessableEntityError(w, r, errors.New("ID in URL does not match ID in request body"))
		return
	}

	file, err := registrySet.FileRegistry.Get(r.Context(), fileID)
	if err != nil {
		renderEntityError(w, r, err)
		return
	}

	// Update the editable fields that the request names (file type is auto-detected from MIME type and cannot be changed manually)
	attrs := input.Data.Attributes
	if attrs.Title != nil {
		file.Title = *attrs.Title
	}
	if attrs.Description != nil {
		file.Description = *attrs.Description
	}
	if attrs.Category != "" {
		file.Category = attrs.Category
	}
	if attrs.Tags != nil {
		tagSlugs, terr := api.tagService.NormalizeAndEnsureSlugs(r.Context(), models.TagKindFile, attrs.Tags)
		if terr != nil {
			renderEntityError(w, r, terr)
			return
		}
		file.Tags = models.StringSlice(tagSlugs)
	}
	// Preserve the persisted path when the client omits it: blanking it would
	// orphan the file's display name and break the download filename
	// (file.Path+file.Ext). Only overwrite when the client actually supplied a
	// new filename. (#2033)
	if cleaned := textutils.CleanFilename(attrs.Path); cleaned != "" {
		file.Path = cleaned
	}

	file.UpdatedAt = time.Now() // Set updated timestamp

	// Auto-detect file type from MIME type if available
	if file.File != nil && file.MIMEType != "" {
		file.Type = models.FileTypeFromMIME(file.MIMEType)
	}

	updatedFile, err := fileReg.Update(r.Context(), *file)
	if err != nil {
		renderEntityError(w, r, err)
		return
	}
	fillLinkNames(r.Context(), registrySet, updatedFile)

	response := jsonapi.NewFileResponse(updatedFile)
	if err := render.Render(w, r, response); err != nil {
		internalServerError(w, r, err)
		return
	}
}

// attachFile attaches a file to an item, a location or an area.
// @Summary Attach a file to an entity
// @Description Creates a link from the file to the entity and nothing else: no
// @Description new file, no upload, no storage charge. Attaching a file to an
// @Description entity it is already attached to is a no-op and answers 200.
// @Description The entity must be in the same group as the file. A backup
// @Description export file cannot be attached. A draft must be open: a promoted
// @Description draft answers 409 draft.promoted with meta.commodity_id, a draft
// @Description being discarded 409 draft.discarded.
// @Tags files
// @Accept json-api
// @Produce json-api
// @Param groupSlug path string true "Group slug"
// @Param fileID path string true "File ID"
// @Param body body jsonapi.FileLinkRequest true "Entity to attach the file to"
// @Success 200 {object} jsonapi.FileResponse "Already attached"
// @Success 201 {object} jsonapi.FileResponse "Attached"
// @Failure 404 {object} jsonapi.Errors "File not found"
// @Failure 409 {object} jsonapi.Errors "The draft is promoted or being discarded"
// @Failure 422 {object} jsonapi.Errors "Invalid entity, entity not found, or export file"
// @Router /g/{groupSlug}/files/{fileID}/links [post].
func (api *filesAPI) attachFile(w http.ResponseWriter, r *http.Request) {
	registrySet := RegistrySetFromContext(r.Context())
	if registrySet == nil {
		http.Error(w, "Registry set not found in context", http.StatusInternalServerError)
		return
	}

	var input jsonapi.FileLinkRequest
	if err := render.Bind(r, &input); err != nil {
		unprocessableEntityError(w, r, err)
		return
	}
	attrs := input.Data.Attributes

	file, created, err := api.linkService.Attach(r.Context(), chi.URLParam(r, "fileID"), attrs.EntityType, attrs.EntityID, attrs.Meta)
	if errors.Is(err, registry.ErrDraftPromoted) || errors.Is(err, registry.ErrDraftDiscarded) {
		renderDraftErrorFor(w, r, err, attrs.EntityID)
		return
	}
	if err != nil {
		renderFileLinkError(w, r, err)
		return
	}
	fillLinkNames(r.Context(), registrySet, file)

	status := http.StatusOK
	if created {
		status = http.StatusCreated
	}
	if err := render.Render(w, r, jsonapi.NewFileResponse(file).WithStatusCode(status)); err != nil {
		internalServerError(w, r, err)
	}
}

// detachFile removes one attachment of a file.
// @Summary Remove a file attachment
// @Description Removes the link and nothing else. A file whose last attachment
// @Description is removed stays as a standalone file; deleting it is a separate
// @Description call. Removing the attachment of an item's cover photo clears
// @Description that item's cover choice. The link of a backup export file
// @Description and the link to a batch intake purchase cannot be removed.
// @Tags files
// @Accept json-api
// @Produce json-api
// @Param groupSlug path string true "Group slug"
// @Param fileID path string true "File ID"
// @Param linkID path string true "Link ID"
// @Success 200 {object} jsonapi.FileResponse "The file with its remaining attachments"
// @Failure 404 {object} jsonapi.Errors "File or link not found"
// @Failure 409 {object} jsonapi.Errors "commodity.revision_conflict: the item that has the file as its cover was written meanwhile and kept changing on every retry"
// @Failure 422 {object} jsonapi.Errors "Export or intake link"
// @Router /g/{groupSlug}/files/{fileID}/links/{linkID} [delete].
func (api *filesAPI) detachFile(w http.ResponseWriter, r *http.Request) {
	registrySet := RegistrySetFromContext(r.Context())
	if registrySet == nil {
		http.Error(w, "Registry set not found in context", http.StatusInternalServerError)
		return
	}

	file, err := api.linkService.Detach(r.Context(), chi.URLParam(r, "fileID"), chi.URLParam(r, "linkID"))
	if err != nil {
		renderFileLinkError(w, r, err)
		return
	}
	fillLinkNames(r.Context(), registrySet, file)

	if err := render.Render(w, r, jsonapi.NewFileResponse(file)); err != nil {
		internalServerError(w, r, err)
	}
}

// listFileDuplicates lists the files of the group with the same content.
// @Summary List files with the same content
// @Description Returns the other files of the group whose SHA-256 checksum
// @Description equals this file's, newest first. Empty while the file's
// @Description checksum is not known yet. Backup export files are left out.
// @Tags files
// @Accept json-api
// @Produce json-api
// @Param groupSlug path string true "Group slug"
// @Param fileID path string true "File ID"
// @Success 200 {object} jsonapi.FilesResponse "OK"
// @Failure 404 {object} jsonapi.Errors "File not found"
// @Router /g/{groupSlug}/files/{fileID}/duplicates [get].
func (api *filesAPI) listFileDuplicates(w http.ResponseWriter, r *http.Request) {
	registrySet := RegistrySetFromContext(r.Context())
	if registrySet == nil {
		http.Error(w, "Registry set not found in context", http.StatusInternalServerError)
		return
	}

	files, err := api.linkService.Duplicates(r.Context(), chi.URLParam(r, "fileID"))
	if err != nil {
		renderEntityError(w, r, err)
		return
	}
	fillLinkNames(r.Context(), registrySet, files...)

	signedUrls := api.generateSignedURLsForFiles(r, files)
	if err := render.Render(w, r, jsonapi.NewFilesResponseWithSignedUrls(files, len(files), signedUrls)); err != nil {
		internalServerError(w, r, err)
	}
}

// renderFileLinkError maps the attachment errors to 422 and everything else
// through renderEntityError.
func renderFileLinkError(w http.ResponseWriter, r *http.Request, err error) {
	switch {
	case errors.Is(err, services.ErrFileLinkInvalid),
		errors.Is(err, services.ErrFileLinkTargetNotFound),
		errors.Is(err, services.ErrExportFileNotAttachable),
		errors.Is(err, services.ErrExportLinkNotRemovable),
		errors.Is(err, services.ErrIntakeLinkNotRemovable):
		unprocessableEntityError(w, r, err)
	default:
		renderEntityError(w, r, err)
	}
}

// fillLinkNames sets the display name of every link's entity, for the "Linked
// to" list. Each entity is read once through the caller's group-scoped
// registries; an entity that cannot be read keeps an empty name. A link to an
// item in Trash is left out: the item is hidden everywhere until it is
// restored, and the link comes back with it. So is a link to a draft that is
// no longer open: a discard has begun and removes the link when it finishes.
func fillLinkNames(ctx context.Context, registrySet *registry.Set, files ...*models.FileEntity) {
	if registrySet == nil {
		return
	}
	names := map[string]string{}
	hidden := map[string]bool{}
	lookup := func(entityType, entityID string) string {
		key := entityType + "/" + entityID
		if name, ok := names[key]; ok {
			return name
		}
		name, hide := linkEntityName(ctx, registrySet, entityType, entityID)
		if hide {
			hidden[key] = true
		}
		names[key] = name
		return name
	}
	for _, f := range files {
		if f == nil {
			continue
		}
		kept := f.Links[:0]
		for _, l := range f.Links {
			l.EntityName = lookup(l.EntityType, l.EntityID)
			if hidden[l.EntityType+"/"+l.EntityID] {
				continue
			}
			kept = append(kept, l)
		}
		f.Links = kept
	}
}

// linkEntityName reads the display name of a link's entity. hidden reports an
// item in Trash or a draft that is not open; its name stays empty, so a
// draft being discarded is never named.
func linkEntityName(ctx context.Context, registrySet *registry.Set, entityType, entityID string) (name string, hidden bool) {
	switch entityType {
	case models.FileLinkCommodity:
		c, err := registrySet.CommodityRegistry.Get(ctx, entityID)
		switch {
		case err == nil:
			return c.Name, false
		case errors.Is(err, registry.ErrNotFound):
			_, trashErr := registrySet.CommodityRegistry.GetTrashed(ctx, entityID)
			return "", trashErr == nil
		}
	case models.FileLinkLocation:
		if l, err := registrySet.LocationRegistry.Get(ctx, entityID); err == nil {
			return l.Name, false
		}
	case models.FileLinkArea:
		if a, err := registrySet.AreaRegistry.Get(ctx, entityID); err == nil {
			return a.Name, false
		}
	case models.FileLinkDraft:
		if registrySet.CommodityDraftRegistry == nil {
			return "", false
		}
		if d, err := registrySet.CommodityDraftRegistry.Get(ctx, entityID); err == nil {
			if !d.IsOpen() {
				return "", true
			}
			return d.Values.Title(), false
		}
	}
	return "", false
}

// deleteFile moves a file to Trash.
// @Summary Delete a file
// @Description Move the file to Trash. It keeps its links, so restoring it
// @Description puts it back where it was. An export bundle is deleted for
// @Description good.
// @Description
// @Description With unless_linked=true the file goes to Trash only when
// @Description nothing holds it: no link, or only links to items in Trash
// @Description (it then goes with the item linked first). The links are
// @Description checked and the file trashed in one transaction. A file that a
// @Description link holds, an export bundle included, stays and the answer is
// @Description 409 file.linked; a file that is gone or in Trash already is a
// @Description 404.
// @Tags files
// @Accept json-api
// @Produce json-api
// @Param groupSlug path string true "Group slug"
// @Param fileID path string true "File ID"
// @Param unless_linked query bool false "Keep the file when a link holds it"
// @Success 204 "No Content"
// @Failure 404 {object} jsonapi.Errors "File not found, or in Trash already"
// @Failure 409 {object} jsonapi.Errors "file.linked: with unless_linked=true, a link holds the file, so it stays"
// @Failure 422 {object} jsonapi.Errors "unless_linked is not a boolean"
// @Router /g/{groupSlug}/files/{fileID} [delete].
func (api *filesAPI) deleteFile(w http.ResponseWriter, r *http.Request) {
	fileID := chi.URLParam(r, "fileID")
	unlessLinked := false
	if raw := r.URL.Query().Get("unless_linked"); raw != "" {
		v, err := strconv.ParseBool(raw)
		if err != nil {
			unprocessableEntityError(w, r, validation.Errors{"unless_linked": errors.New("must be true or false")})
			return
		}
		unlessLinked = v
	}

	if unlessLinked {
		err := api.trashService.TrashFileUnlessLinked(r.Context(), fileID)
		if errors.Is(err, services.ErrFileLinked) {
			_ = codedConflictError(w, r, err, fileLinkedCode, nil)
			return
		}
		if err != nil {
			renderEntityError(w, r, err)
			return
		}
		w.WriteHeader(http.StatusNoContent)
		return
	}

	err := api.trashService.TrashFile(r.Context(), fileID)
	if err != nil {
		renderEntityError(w, r, err)
		return
	}

	w.WriteHeader(http.StatusNoContent)
}

// fileLinkedCode is the error code of a file DELETE with unless_linked=true
// that kept the file because a link holds it.
const fileLinkedCode = "file.linked"

// generateSignedURL generates a signed URL for file download.
// @Summary Generate signed URL for file download
// @Description Generate a secure signed URL for downloading a file
// @Tags files
// @Param groupSlug path string true "Group slug"
// @Param fileID path string true "File ID"
// @Success 200 {object} jsonapi.SignedFileURLResponse "Signed URL"
// @Failure 404 {object} jsonapi.Errors "File not found"
// @Router /g/{groupSlug}/files/{fileID}/signed-url [post].
func (api *filesAPI) generateSignedURL(w http.ResponseWriter, r *http.Request) {
	// Get user-aware settings registry from context
	registrySet := RegistrySetFromContext(r.Context())
	if registrySet == nil {
		http.Error(w, "Registry set not found in context", http.StatusInternalServerError)
		return
	}

	// Get user from context
	user := GetUserFromRequest(r)
	if user == nil {
		http.Error(w, "User not found in context", http.StatusUnauthorized)
		return
	}

	fileReg := registrySet.FileRegistry
	fileID := chi.URLParam(r, "fileID")

	// Get the file to validate it exists and user has access
	file, err := fileReg.Get(r.Context(), fileID)
	if err != nil {
		renderEntityError(w, r, err)
		return
	}

	if file.File == nil {
		renderEntityError(w, r, ErrNotFound)
		return
	}

	// Generate signed URLs for file and thumbnails
	signedURL, thumbnails, err := api.fileSigningService.GenerateSignedURLsWithThumbnails(file, user.ID, services.ExtractSessionBinding(r))
	if err != nil {
		internalServerError(w, r, errxtrace.Wrap("failed to generate signed URL", err))
		return
	}

	// Return the signed URL using JSON:API format with thumbnails
	response := jsonapi.NewSignedFileURLResponseWithThumbnails(fileID, signedURL, thumbnails)
	if err := render.Render(w, r, response); err != nil {
		internalServerError(w, r, errxtrace.Wrap("failed to render response", err))
		return
	}
}

// listCategoryCounts returns per-category file counts for the current group,
// scoped by the same `type`/`search`/`tags`/linked-entity filters as GET
// /files. The four buckets (images/invoices/documents/other) are always
// present in the response so the FE tile renderer can rely on a stable shape;
// `all` is the sum across the four buckets.
//
// The linked-entity pair matters for the counts an entity's Files tab shows
// beside its own list: without it the chips would count the whole group while
// the list under them holds one commodity's files.
//
// @Summary File category counts
// @Description Per-category file counts, respecting the same filters as GET /files
// @Tags files
// @Accept json-api
// @Produce json-api
// @Param groupSlug path string true "Group slug"
// @Param type query string false "Filter by file type" Enums(image,document,video,audio,archive,other)
// @Param search query string false "Search in title, description, file paths, and names of the items, areas and locations a file is attached to"
// @Param tags query string false "Filter by tags (comma-separated)"
// @Param linked_entity_type query string false "Narrow to files linked to this entity type (requires linked_entity_id)"
// @Param linked_entity_id query string false "Narrow to files linked to this entity id (requires linked_entity_type)"
// @Success 200 {object} jsonapi.FileCategoryCountsResponse "OK"
// @Router /g/{groupSlug}/files/category-counts [get].
func (api *filesAPI) listCategoryCounts(w http.ResponseWriter, r *http.Request) {
	registrySet := RegistrySetFromContext(r.Context())
	if registrySet == nil {
		http.Error(w, "Registry set not found in context", http.StatusInternalServerError)
		return
	}

	typeParam := r.URL.Query().Get("type")
	searchParam := r.URL.Query().Get("search")
	tagsParam := r.URL.Query().Get("tags")

	var fileType *models.FileType
	if typeParam != "" {
		ft := models.FileType(typeParam)
		fileType = &ft
	}

	var tags []string
	if tagsParam != "" {
		tags = strings.Split(tagsParam, ",")
		for i, tag := range tags {
			tags[i] = strings.TrimSpace(tag)
		}
	}

	linkedEntityType, linkedEntityID, linkedErr := parseLinkedEntityParams(
		r.URL.Query().Get("linked_entity_type"),
		r.URL.Query().Get("linked_entity_id"),
	)
	if linkedErr != nil {
		badRequest(w, r, linkedErr)
		return
	}

	counts, bytes, err := registrySet.FileRegistry.CountByCategory(r.Context(), searchParam, fileType, tags, linkedEntityType, linkedEntityID)
	if err != nil {
		renderEntityError(w, r, err)
		return
	}

	response := jsonapi.NewFileCategoryCountsResponse(counts, bytes)
	if err := render.Render(w, r, response); err != nil {
		internalServerError(w, r, err)
		return
	}
}

// Files sets up the files API routes.
// bulkDeleteFiles moves a list of files to Trash in a single request.
// @Summary Bulk-delete files
// @Description Move every file whose id appears in the body to Trash. The
// @Description response lists succeeded vs.
// @Description failed ids so the frontend can render partial-failure UX
// @Description without parsing per-id HTTP statuses.
// @Tags files
// @Accept json-api
// @Produce json-api
// @Param groupSlug path string true "Group slug"
// @Param body body jsonapi.BulkIDsRequest true "List of file IDs to delete"
// @Success 200 {object} jsonapi.BulkResultResponse "Per-id outcome"
// @Failure 422 {object} jsonapi.Errors "Bad request body"
// @Router /g/{groupSlug}/files/bulk-delete [post].
func (api *filesAPI) bulkDeleteFiles(w http.ResponseWriter, r *http.Request) {
	var input jsonapi.BulkIDsRequest
	if err := render.Bind(r, &input); err != nil {
		unprocessableEntityError(w, r, err)
		return
	}

	succeeded := make([]string, 0, len(input.Data.Attributes.IDs))
	failed := make([]jsonapi.BulkResultFail, 0)
	for _, id := range input.Data.Attributes.IDs {
		if err := api.trashService.TrashFile(r.Context(), id); err != nil {
			failed = append(failed, jsonapi.BulkResultFail{ID: id, Error: err.Error()})
			continue
		}
		succeeded = append(succeeded, id)
	}

	render.Status(r, http.StatusOK)
	if err := render.Render(w, r, jsonapi.NewBulkResultResponse("files", succeeded, failed)); err != nil {
		internalServerError(w, r, err)
	}
}

func Files(params Params, writeGate ...func(http.Handler) http.Handler) func(r chi.Router) {
	fileSigningService := services.NewFileSigningService(params.FileSigningKey, params.FileURLExpiration)
	tagService := services.NewTagService(params.FactorySet)
	api := &filesAPI{
		uploadLocation:     params.UploadLocation,
		fileService:        services.NewFileService(params.FactorySet, params.UploadLocation),
		trashService:       services.NewTrashService(params.FactorySet, params.UploadLocation),
		fileSigningService: fileSigningService,
		tagService:         tagService,
		bulkService:        services.NewFileBulkService(tagService),
		linkService:        services.NewFileLinkService(params.FactorySet),
		factorySet:         params.FactorySet,
		thumbnailConfig:    params.ThumbnailConfig,
	}

	return func(r chi.Router) {
		// Issuing a signed URL is a read operation. Keep the existing POST
		// contract for clients and rely on group membership and file scoping.
		r.Post("/{fileID}/signed-url", api.generateSignedURL)
		r = r.With(writeGate...)
		r.Get("/", api.listFiles)   // GET /files
		r.Post("/", api.createFile) // POST /files
		// Aggregator for the per-category tiles on the FE Files page (#1411).
		// Mounted before `/{fileID}` so chi routes the slug here rather than
		// treating it as an id.
		r.Get("/category-counts", api.listCategoryCounts) // GET /files/category-counts
		// Bulk endpoint (#1330 PR 5.5). Mounted before `/{fileID}` so chi
		// routes `/bulk-delete` here rather than treating the slug as an id.
		r.Post("/bulk-delete", api.bulkDeleteFiles) // POST /files/bulk-delete
		r.Post("/bulk-update", api.bulkUpdateFiles) // POST /files/bulk-update
		r.Route("/{fileID}", func(r chi.Router) {
			r.Get("/", api.apiGetFile)                   // GET /files/123
			r.Put("/", api.updateFile)                   // PUT /files/123
			r.Delete("/", api.deleteFile)                // DELETE /files/123
			r.Post("/links", api.attachFile)             // POST /files/123/links
			r.Delete("/links/{linkID}", api.detachFile)  // DELETE /files/123/links/456
			r.Get("/duplicates", api.listFileDuplicates) // GET /files/123/duplicates
		})
		// File downloads moved to signed URL routes for security
	}
}

// downloadOriginalFile downloads an original file using the file entity's stored metadata
// @Summary Download original file
// @Description Download the original file content by file ID. Requires a valid signed URL token.
// @Tags files
// @Produce application/octet-stream
// @Param fileID path string true "File ID"
// @Success 200 {file} binary "File content"
// @Failure 404 {object} jsonapi.Errors "Not Found"
// @Failure 500 {object} jsonapi.Errors "Internal Server Error"
// @Router /files/download/files/{fileID} [get]
func (api *filesAPI) downloadOriginalFile(w http.ResponseWriter, r *http.Request) {
	fileID := chi.URLParam(r, "fileID")
	if fileID == "" {
		renderEntityError(w, r, ErrNotFound)
		return
	}

	// Get the file entity to access stored metadata
	fileReg, err := api.factorySet.FileRegistryFactory.CreateUserRegistry(r.Context())
	if err != nil {
		internalServerError(w, r, err)
		return
	}

	file, err := fileReg.Get(r.Context(), fileID)
	if err != nil {
		renderEntityError(w, r, err)
		return
	}

	// Use the stored MIME type and original path
	filePath := file.OriginalPath
	mimeType := file.MIMEType
	if mimeType == "" {
		// Fallback to extension-based detection only if MIME type is not stored
		ext := filepath.Ext(filePath)
		mimeType = mime.TypeByExtension(ext)
		if mimeType == "" {
			mimeType = "application/octet-stream"
		}
	}

	// Inline serving (#1962, "Open in new tab") is opt-in via a
	// `disposition=inline` query parameter that the SignedURLMiddleware has
	// already validated as part of the HMAC — so reading it raw here is
	// safe: a tampered/forged disposition would have 401'd upstream. We
	// still gate on the content type: only mimekit.IsInlineSafe types are
	// ever rendered inline, so an HTML/SVG upload can never execute in our
	// origin even with a validly-signed inline URL.
	disposition := services.DispositionAttachment
	if r.URL.Query().Get("disposition") == "inline" && mimekit.IsInlineSafe(mimeType) {
		disposition = services.DispositionInline
	}

	api.streamFileFromStorage(w, r, filePath, mimeType, filekit.DownloadName(file.Path, file.Ext), disposition)
}

// downloadThumbnail downloads a thumbnail file (always JPEG) with deferred generation support
// @Summary Download file thumbnail
// @Description Download a JPEG thumbnail for the specified file. Returns a placeholder image while the thumbnail is being generated.
// @Tags files
// @Produce image/jpeg
// @Param fileID path string true "File ID"
// @Param size path string true "Thumbnail size" Enums(small, medium, large)
// @Success 200 {file} binary "Thumbnail image"
// @Failure 404 {object} jsonapi.Errors "Not Found"
// @Failure 500 {object} jsonapi.Errors "Internal Server Error"
// @Router /files/download/thumbnails/{fileID}/{size} [get]
func (api *filesAPI) downloadThumbnail(w http.ResponseWriter, r *http.Request) {
	fileID := chi.URLParam(r, "fileID")
	size := chi.URLParam(r, "size")

	if fileID == "" || size == "" {
		renderEntityError(w, r, ErrNotFound)
		return
	}

	// Validate size parameter
	if !services.IsThumbnailSize(size) {
		renderEntityError(w, r, ErrNotFound)
		return
	}

	// Resolve the owning tenant via the FileEntity row — the row is
	// what decides which tenant's namespace the thumbnail lives in
	// (#1793). The user-scoped registry already enforces tenant/group
	// access, and the signed-URL middleware has separately validated
	// that the caller is allowed to read this file.
	fileReg, err := api.factorySet.FileRegistryFactory.CreateUserRegistry(r.Context())
	if err != nil {
		internalServerError(w, r, err)
		return
	}
	file, err := fileReg.Get(r.Context(), fileID)
	if err != nil {
		renderEntityError(w, r, err)
		return
	}

	// Single bucket open: returns the canonical or legacy thumbnail key
	// and whether it actually exists; placeholder generation is the
	// not-exists branch.
	thumbnailPath, exists, err := api.fileService.ResolveThumbnail(r.Context(), file.TenantID, fileID, size)
	if err != nil {
		internalServerError(w, r, errxtrace.Wrap("failed to resolve thumbnail", err))
		return
	}

	if !exists {
		// Thumbnail doesn't exist - serve placeholder and trigger generation
		api.servePlaceholderThumbnail(w, r, fileID, size)
		return
	}

	// All thumbnails are JPEG files
	mimeType := "image/jpeg"
	filename := fmt.Sprintf("%s_%s.jpg", fileID, size)

	// These generated JPEGs also open via the browser's image context
	// menu. Explicit downloads use the separate original-file URL.
	api.streamFileFromStorage(w, r, thumbnailPath, mimeType, filename, services.DispositionInline)
}

// servePlaceholderThumbnail serves a placeholder image while triggering thumbnail generation
func (api *filesAPI) servePlaceholderThumbnail(w http.ResponseWriter, r *http.Request, fileID, size string) {
	thumbnailService := api.thumbnailService

	// "No job yet" is the common first-view case — match the registry's
	// own sentinel, not apiserver.ErrNotFound. The registry wraps
	// registry.ErrNotFound (see ThumbnailGenerationJobRegistry.GetJobByFileID),
	// and apiserver.ErrNotFound is a *separate* sentinel that wraps
	// registry.ErrNotFound rather than being wrapped by it — so
	// errors.Is(err, ErrNotFound) is false here and the handler used to
	// 500 instead of falling through to enqueue generation. That meant
	// on-demand thumbnails never generated for any file without a
	// pre-existing job (e.g. every seeded fixture image).
	job, err := thumbnailService.GetJobByFileID(r.Context(), fileID)
	if err != nil && !errors.Is(err, registry.ErrNotFound) {
		internalServerError(w, r, errxtrace.Wrap("failed to check thumbnail generation status", err))
		return
	}

	// Unless a job is already on its way, request one. A completed job with
	// a missing thumbnail predates this size (see RequestThumbnailGeneration).
	// A failure that awaits an operator is not tried again on every view
	// (#1307): it is retried or discarded from the failed jobs.
	if job == nil || (!job.Status.InFlight() && !job.AwaitsOperator()) {
		_, err := thumbnailService.RequestThumbnailGeneration(r.Context(), fileID)
		if err != nil {
			// Log error but still serve placeholder
			slog.ErrorContext(r.Context(), "Failed to request thumbnail generation", "error", err, "file_id", fileID)
		}
	}

	// Serve the placeholder image
	api.servePlaceholderImage(w, r, size)
}

// servePlaceholderImage serves a static placeholder image from embedded assets
func (api *filesAPI) servePlaceholderImage(w http.ResponseWriter, r *http.Request, size string) {
	// Set appropriate headers
	w.Header().Set("Content-Type", "image/gif")
	w.Header().Set("Cache-Control", "no-cache, no-store, must-revalidate")
	w.Header().Set("Pragma", "no-cache")
	w.Header().Set("Expires", "0")
	w.Header().Set("X-Content-Type-Options", "nosniff")

	// Get placeholder from embedded assets
	filename, ok := placeholderFilename(size)
	if !ok {
		renderEntityError(w, r, ErrNotFound)
		return
	}
	data, err := assets.GetPlaceholderFile(filename)
	if err != nil {
		slog.ErrorContext(r.Context(), "Failed to load placeholder image", "filename", filename, "error", err)
		http.Error(w, "Placeholder not found", http.StatusNotFound)
		return
	}

	// Set content length
	w.Header().Set("Content-Length", strconv.Itoa(len(data)))

	// Write the image data
	if _, err := w.Write(data); err != nil {
		slog.ErrorContext(r.Context(), "Failed to write placeholder image", "filename", filename, "error", err)
	}
}

func placeholderFilename(size string) (string, bool) {
	switch size {
	case "small":
		return "generating_small.gif", true
	case "medium", "large":
		// The placeholder is drawn scaled into the image's box, so the large
		// size shares the medium animation.
		return "generating_medium.gif", true
	default:
		return "", false
	}
}

// streamFileFromStorage is a helper function to stream files from storage.
// With services.DispositionInline the response is served with
// Content-Disposition: inline for in-browser viewing (#1962); otherwise it
// is an attachment download. Callers must only request inline for
// mimekit.IsInlineSafe content types.
func (api *filesAPI) streamFileFromStorage(w http.ResponseWriter, r *http.Request, filePath, mimeType, filename string, disposition services.Disposition) {
	// Open the file from storage
	b, err := blob.OpenBucket(r.Context(), api.uploadLocation)
	if err != nil {
		internalServerError(w, r, errxtrace.Wrap("failed to open bucket", err))
		return
	}
	defer b.Close()

	// Check if file exists
	exists, err := b.Exists(r.Context(), filePath)
	if err != nil {
		internalServerError(w, r, errxtrace.Wrap("failed to check file existence", err))
		return
	}
	if !exists {
		renderEntityError(w, r, ErrNotFound)
		return
	}

	// Get file attributes for size
	attrs, err := b.Attributes(r.Context(), filePath)
	if err != nil {
		internalServerError(w, r, errxtrace.Wrap("failed to get file attributes", err))
		return
	}

	// Open file reader
	reader, err := b.NewReader(r.Context(), filePath, nil)
	if err != nil {
		internalServerError(w, r, errxtrace.Wrap("failed to open file reader", err))
		return
	}
	defer reader.Close()

	// Set headers and stream the file
	if disposition == services.DispositionInline {
		downloadutils.SetInlineStreamingHeaders(w, mimeType, attrs.Size, filename)
	} else {
		downloadutils.SetStreamingHeaders(w, mimeType, attrs.Size, filename)
	}
	if _, err := io.Copy(w, reader); err != nil {
		// Log error but don't send response as headers are already sent
		slog.ErrorContext(r.Context(), "Failed to stream file", "error", err, "blob_key", filePath)
	}
}

// SignedFiles sets up the signed file download routes that use signed URL validation
func SignedFiles(params Params) func(r chi.Router) {
	thumbnailService := params.ThumbnailService
	if thumbnailService == nil {
		// Callers that do not own a service (tests) get one for the life of
		// the router; its cleanup timer is never stopped.
		thumbnailService = services.NewThumbnailGenerationService(params.FactorySet, params.UploadLocation, params.ThumbnailConfig)
	}
	api := &filesAPI{
		uploadLocation:   params.UploadLocation,
		fileService:      services.NewFileService(params.FactorySet, params.UploadLocation),
		factorySet:       params.FactorySet,
		thumbnailConfig:  params.ThumbnailConfig,
		thumbnailService: thumbnailService,
	}

	return func(r chi.Router) {
		// Separate routes for original files vs thumbnails
		r.Get("/files/{fileID}", api.downloadOriginalFile)          // GET /files/download/files/123 (original file)
		r.Get("/thumbnails/{fileID}/{size}", api.downloadThumbnail) // GET /files/download/thumbnails/123/medium (thumbnail)
	}
}
