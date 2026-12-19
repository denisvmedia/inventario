package apiserver

import (
	"net/http"

	"github.com/go-chi/chi/v5"
	"github.com/go-chi/render"

	"go.5x5.cz/inventario/jsonapi"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/services"
	"go.5x5.cz/inventario/services/commodityquery"
)

// inboxReasonParam is the query parameter of GET /inbox that keeps the
// entries with one reason.
const inboxReasonParam = "reason"

// inboxAPI serves the inbox of a group (#2794): the records that still need
// attention, from every source of unfinished work. Every member can open
// it; each entry is cleared through the record's own endpoints, which apply
// their own role checks. Like GET /drafts, it first finishes the draft
// discards that stopped half way, when the member may discard drafts, so a
// stopped discard does not keep its files and client key for good.
type inboxAPI struct {
	service *services.InboxService
	stale   staleDiscards
	covers  *services.CommodityCoverService
}

// Inbox mounts /g/{groupSlug}/inbox.
func Inbox(params Params, groupService *services.GroupService) func(r chi.Router) {
	api := &inboxAPI{
		service: services.NewInboxService(),
		stale:   staleDiscards{drafts: newCommodityDraftService(params), groups: groupService},
		covers:  newCommodityCoverService(params),
	}
	return func(r chi.Router) {
		r.Get("/", api.list)
		r.Get("/count", api.count)
		r.Get("/checks", api.checks)
	}
}

func inboxCounts(c services.InboxCounts) jsonapi.InboxCounts {
	out := jsonapi.InboxCounts{Total: c.Total, Reasons: map[string]int{}}
	for _, r := range services.InboxReasons() {
		out.Reasons[string(r)] = 0
	}
	for r, n := range c.Reasons {
		out.Reasons[string(r)] = n
	}
	return out
}

func inboxEntries(entries []services.InboxEntry) []jsonapi.InboxEntry {
	out := make([]jsonapi.InboxEntry, 0, len(entries))
	for _, e := range entries {
		reasons := make([]string, 0, len(e.Reasons))
		for _, r := range e.Reasons {
			reasons = append(reasons, string(r))
		}
		entry := jsonapi.InboxEntry{
			Kind:      string(e.Kind),
			ID:        e.ID,
			Title:     e.Title,
			Reasons:   reasons,
			UpdatedAt: e.UpdatedAt,
			FileCount: e.FileCount,
		}
		if e.Intake != nil {
			entry.Intake = &jsonapi.InboxIntake{State: e.Intake.State(), Summary: *e.Intake}
		}
		if e.Source != nil {
			entry.Source = &jsonapi.InboxSource{Name: e.Source.Name, URL: e.Source.URL}
		}
		out = append(out, entry)
	}
	return out
}

// addItemDetails fills in the item type and the cover of the entries of
// kind commodity, reading their items in one GetMany and resolving their
// covers in one call. An item that is gone or hidden from the caller gets
// neither; drafts and batches of files are left alone.
func (api *inboxAPI) addItemDetails(r *http.Request, regSet *registry.Set, entries []jsonapi.InboxEntry) error {
	ids := make([]string, 0, len(entries))
	for _, e := range entries {
		if e.Kind == string(services.InboxKindCommodity) {
			ids = append(ids, e.ID)
		}
	}
	if len(ids) == 0 {
		return nil
	}
	items, err := regSet.CommodityRegistry.GetMany(r.Context(), ids)
	if err != nil {
		return err
	}
	byID := make(map[string]*models.Commodity, len(items))
	for _, c := range items {
		byID[c.ID] = c
	}
	covers := resolveCommodityCovers(r, api.covers, regSet.FileRegistry, items)
	for i := range entries {
		if entries[i].Kind != string(services.InboxKindCommodity) {
			continue
		}
		c, ok := byID[entries[i].ID]
		if !ok {
			continue
		}
		entries[i].ItemType = string(c.Type)
		entries[i].Cover = jsonapi.CoverOf(covers, c.ID)
	}
	return nil
}

// list returns a page of the inbox.
//
// @Summary List the inbox
// @Description The records of the group that still need attention, one entry per record with
// @Description every reason it is there for. The default inbox holds unfinished work only: open
// @Description drafts of new items (reason draft, kind draft), items marked as draft, whose
// @Description review is not complete (reason item_draft, kind commodity), and batches of files
// @Description that are not finished (reason intake, kind intake_session): a file waits for its
// @Description scan or could not be scanned, or a product waits for a decision or for its draft.
// @Description A batch carries its progress in intake. An item carries its item_type and, when it
// @Description has a usable photo, its cover, as on the item list. Missing information such as
// @Description no location, no photo or an unknown price does not put an item here. Entries are
// @Description ordered by their first reason in the order draft, item_draft, intake; drafts most recently
// @Description saved first, items most recently added first, batches newest first. meta.entries counts
// @Description the entries the reason filter keeps; meta.counts describes the whole inbox and
// @Description counts each record once in total, whatever its number of reasons. Every member of
// @Description the group can read it. When a member who can edit items reads it, the draft
// @Description discards that stopped more than ten minutes ago are finished first, as for
// @Description GET /g/{groupSlug}/drafts: best effort, at most 10 per request, a failure is logged.
// @Tags inbox
// @Produce json-api
// @Param groupSlug path string true "Group slug"
// @Param reason query string false "Keep the entries with this reason" Enums(draft, item_draft, intake)
// @Param page query int false "Page number"
// @Param per_page query int false "Entries per page (at most 100)"
// @Success 200 {object} jsonapi.InboxResponse "OK"
// @Failure 400 {object} jsonapi.Errors "Unknown reason (query.invalid_parameter)"
// @Router /g/{groupSlug}/inbox [get].
func (api *inboxAPI) list(w http.ResponseWriter, r *http.Request) {
	regSet := RegistrySetFromContext(r.Context())
	if regSet == nil {
		http.Error(w, "Registry set not found in context", http.StatusInternalServerError)
		return
	}
	reason := services.InboxReason(r.URL.Query().Get(inboxReasonParam))
	if reason != "" && !reason.Valid() {
		_ = queryParamError(w, r, &commodityquery.Error{
			Param:  inboxReasonParam,
			Value:  string(reason),
			Reason: "not an inbox reason",
		})
		return
	}
	api.stale.finish(r)
	page, perPage := parsePagination(r.URL.Query().Get("page"), r.URL.Query().Get("per_page"))
	result, err := api.service.List(r.Context(), regSet, services.InboxListOptions{
		Reason: reason,
		Offset: (page - 1) * perPage,
		Limit:  perPage,
	})
	if err != nil {
		_ = renderEntityError(w, r, err)
		return
	}
	entries := inboxEntries(result.Entries)
	if err := api.addItemDetails(r, regSet, entries); err != nil {
		_ = renderEntityError(w, r, err)
		return
	}
	setPaginationHeaders(w, page, perPage, result.Total)
	resp := jsonapi.NewInboxResponse(entries, result.Total, inboxCounts(result.Counts))
	if err := render.Render(w, r, resp); err != nil {
		internalServerError(w, r, err)
	}
}

// count returns how many records the inbox holds.
//
// @Summary Count the inbox
// @Description How many records of the group need attention, for the sidebar and the dashboard.
// @Description total counts each record once, whatever its number of reasons; reasons counts,
// @Description per reason, the records that have it. The counts cover only what the group holds,
// @Description so they agree with GET /g/{groupSlug}/inbox. Stopped draft discards are finished
// @Description first, as for GET /g/{groupSlug}/inbox.
// @Tags inbox
// @Produce json-api
// @Param groupSlug path string true "Group slug"
// @Success 200 {object} jsonapi.InboxCountResponse "OK"
// @Router /g/{groupSlug}/inbox/count [get].
func (api *inboxAPI) count(w http.ResponseWriter, r *http.Request) {
	regSet := RegistrySetFromContext(r.Context())
	if regSet == nil {
		http.Error(w, "Registry set not found in context", http.StatusInternalServerError)
		return
	}
	api.stale.finish(r)
	counts, err := api.service.Count(r.Context(), regSet)
	if err != nil {
		_ = renderEntityError(w, r, err)
		return
	}
	if err := render.Render(w, r, jsonapi.NewInboxCountResponse(inboxCounts(counts))); err != nil {
		internalServerError(w, r, err)
	}
}

// checks counts the optional quality checks next to the inbox.
//
// @Summary Count the inbox's quality checks
// @Description The items of the group that lack one piece of information: no location, no
// @Description photo, an unknown purchase price, an unknown purchase date, no tags. Missing
// @Description information is not unfinished work, so these items are not in the inbox and
// @Description its counts do not include them. Each check carries its item query in the
// @Description parameter names of GET /g/{groupSlug}/commodities and the total that list
// @Description reports for it. The queries use the list's default view: items in use that
// @Description are not marked as draft. An unknown value counts as missing whether or not
// @Description the item was reviewed with it; a known zero price is a price. Every member of
// @Description the group can read it.
// @Tags inbox
// @Produce json-api
// @Param groupSlug path string true "Group slug"
// @Success 200 {object} jsonapi.InboxChecksResponse "OK"
// @Router /g/{groupSlug}/inbox/checks [get].
func (api *inboxAPI) checks(w http.ResponseWriter, r *http.Request) {
	regSet := RegistrySetFromContext(r.Context())
	if regSet == nil {
		http.Error(w, "Registry set not found in context", http.StatusInternalServerError)
		return
	}
	checks, err := api.service.Checks(r.Context(), regSet)
	if err != nil {
		_ = renderEntityError(w, r, err)
		return
	}
	out := make([]jsonapi.InboxCheck, 0, len(checks))
	for _, c := range checks {
		out = append(out, jsonapi.InboxCheck{Key: string(c.Key), Query: c.Query.Encode(), Count: c.Count})
	}
	if err := render.Render(w, r, jsonapi.NewInboxChecksResponse(out)); err != nil {
		internalServerError(w, r, err)
	}
}
