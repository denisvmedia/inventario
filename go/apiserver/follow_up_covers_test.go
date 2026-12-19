package apiserver_test

import (
	"context"
	"encoding/json"
	"net/http"
	"strings"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"

	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/jsonapi"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// followUpCard is the part of a follow-up row that the frontend renders as
// an item card: the item's type and its cover photo.
type followUpCard struct {
	Type  string
	Cover *jsonapi.CommodityCover
}

// TestFollowUpLists_CarryItemTypeAndCover checks that every follow-up list
// (Lent out, In service, Maintenance, Upcoming, Inbox) returns, for each
// row, the item's type, and with include=covers its cover photo with signed
// thumbnail URLs, but no cover for an item without a photo. Without the
// parameter no row has a cover, so a request that only counts reads no
// photos. newParams seeds two items; the first one the registry lists has
// two photos, the second has none.
func TestFollowUpLists_CarryItemTypeAndCover(t *testing.T) {
	soon := models.Date(time.Now().UTC().AddDate(0, 0, 5).Format("2006-01-02"))

	tests := []struct {
		name  string
		path  string
		seed  func(ctx context.Context, regs *registry.Set, item *models.Commodity)
		cards func(c *qt.C, body []byte) map[string]followUpCard
	}{
		{
			name: "lent out",
			path: "/loans",
			seed: func(ctx context.Context, regs *registry.Set, item *models.Commodity) {
				must.Must(regs.CommodityLoanRegistry.Create(ctx, models.CommodityLoan{
					CommodityID: item.ID, BorrowerName: "Anna", LentAt: "2026-05-01",
				}))
			},
			cards: func(c *qt.C, body []byte) map[string]followUpCard {
				var resp jsonapi.CommodityLoanListResponse
				c.Assert(json.Unmarshal(body, &resp), qt.IsNil)
				out := map[string]followUpCard{}
				for _, row := range resp.Data {
					c.Assert(row.Commodity, qt.IsNotNil)
					out[row.Commodity.ID] = followUpCard{Type: row.Commodity.Type, Cover: row.Commodity.Cover}
				}
				return out
			},
		},
		{
			name: "in service",
			path: "/services",
			seed: func(ctx context.Context, regs *registry.Set, item *models.Commodity) {
				must.Must(regs.CommodityServiceRegistry.Create(ctx, models.CommodityService{
					CommodityID: item.ID, ProviderName: "Repair Shop", SentAt: "2026-05-01",
				}))
			},
			cards: func(c *qt.C, body []byte) map[string]followUpCard {
				var resp jsonapi.CommodityServiceListResponse
				c.Assert(json.Unmarshal(body, &resp), qt.IsNil)
				out := map[string]followUpCard{}
				for _, row := range resp.Data {
					c.Assert(row.Commodity, qt.IsNotNil)
					out[row.Commodity.ID] = followUpCard{Type: row.Commodity.Type, Cover: row.Commodity.Cover}
				}
				return out
			},
		},
		{
			name: "maintenance",
			path: "/maintenance",
			seed: func(ctx context.Context, regs *registry.Set, item *models.Commodity) {
				must.Must(regs.MaintenanceScheduleRegistry.Create(ctx, models.MaintenanceSchedule{
					CommodityID: item.ID, Title: "Service", IntervalDays: 365, NextDueAt: soon, Enabled: true,
				}))
			},
			cards: func(c *qt.C, body []byte) map[string]followUpCard {
				var resp jsonapi.MaintenanceScheduleListResponse
				c.Assert(json.Unmarshal(body, &resp), qt.IsNil)
				out := map[string]followUpCard{}
				for _, row := range resp.Data {
					c.Assert(row.Commodity, qt.IsNotNil)
					out[row.Commodity.ID] = followUpCard{Type: row.Commodity.Type, Cover: row.Commodity.Cover}
				}
				return out
			},
		},
		{
			name: "upcoming",
			path: "/upcoming",
			seed: func(ctx context.Context, regs *registry.Set, item *models.Commodity) {
				must.Must(regs.CommodityReminderRegistry.Create(ctx, models.CommodityReminder{
					CommodityID: item.ID, Title: "Inspection", DueOn: soon,
					RemindDaysBefore: models.ValuerSlice[int]{7}, RepeatUnit: models.ReminderRepeatNone, RepeatInterval: 1,
				}))
			},
			cards: func(c *qt.C, body []byte) map[string]followUpCard {
				var resp jsonapi.UpcomingResponse
				c.Assert(json.Unmarshal(body, &resp), qt.IsNil)
				out := map[string]followUpCard{}
				for _, row := range resp.Data {
					c.Assert(row.Commodity, qt.IsNotNil)
					out[row.Commodity.ID] = followUpCard{Type: row.Commodity.Type, Cover: row.Commodity.Cover}
				}
				return out
			},
		},
		{
			name: "inbox",
			path: "/inbox?reason=item_draft",
			seed: func(ctx context.Context, regs *registry.Set, item *models.Commodity) {
				item.Draft = true
				must.Must(regs.CommodityRegistry.Update(ctx, *item))
			},
			cards: func(c *qt.C, body []byte) map[string]followUpCard {
				resp := decodeInbox(c, body)
				out := map[string]followUpCard{}
				for _, entry := range resp.Data {
					c.Assert(entry.Kind, qt.Equals, "commodity")
					out[entry.ID] = followUpCard{Type: entry.ItemType, Cover: entry.Cover}
				}
				return out
			},
		},
	}

	for _, tt := range tests {
		for _, withCovers := range []bool{true, false} {
			name, path := tt.name+"/without include", tt.path
			if withCovers {
				name, path = tt.name+"/include=covers", withQueryParam(tt.path, "include=covers")
			}
			t.Run(name, func(t *testing.T) {
				c := qt.New(t)
				params, testUser, testGroup := newParams()
				regs := getRegistrySetFromParams(params, testUser)
				ctx := context.Background()
				items := must.Must(regs.CommodityRegistry.List(ctx))
				c.Assert(items, qt.HasLen, 2)
				withPhoto, withoutPhoto := items[0], items[1]
				tt.seed(ctx, regs, withPhoto)
				tt.seed(ctx, regs, withoutPhoto)

				handler := apiserver.APIServer(params, &mockRestoreWorker{})
				rr := doJSON(c, handler, testUser.ID, http.MethodGet, "/api/v1/g/"+testGroup.Slug+path, "")
				c.Assert(rr.Code, qt.Equals, http.StatusOK, qt.Commentf("body=%s", rr.Body.String()))

				cards := tt.cards(c, rr.Body.Bytes())
				c.Assert(cards, qt.HasLen, 2)

				photo := cards[withPhoto.ID]
				c.Check(photo.Type, qt.Equals, string(withPhoto.Type))
				if withCovers {
					c.Assert(photo.Cover, qt.IsNotNil)
					c.Check(photo.Cover.Source, qt.Equals, "first_photo")
					c.Check(photo.Cover.FileID, qt.Not(qt.Equals), "")
					c.Check(photo.Cover.Thumbnails, qt.Not(qt.HasLen), 0)
				} else {
					c.Check(photo.Cover, qt.IsNil)
				}

				plain := cards[withoutPhoto.ID]
				c.Check(plain.Type, qt.Equals, string(withoutPhoto.Type))
				c.Check(plain.Cover, qt.IsNil)
			})
		}
	}
}

// withQueryParam appends param to path's query string.
func withQueryParam(path, param string) string {
	if strings.Contains(path, "?") {
		return path + "&" + param
	}
	return path + "?" + param
}

// TestInboxAPI_DraftHasNoItemCard checks that a draft of a new item, which
// is not an item yet, carries neither an item type nor a cover.
func TestInboxAPI_DraftHasNoItemCard(t *testing.T) {
	c := qt.New(t)
	env := newTrashAPIEnv(c)

	rr := env.do(http.MethodPost, "/drafts", draftCreateBody("key-1", "Drill"))
	c.Assert(rr.Code, qt.Equals, http.StatusCreated, qt.Commentf("body=%s", rr.Body.String()))

	rr = env.do(http.MethodGet, "/inbox?reason=draft&include=covers", "")
	c.Assert(rr.Code, qt.Equals, http.StatusOK, qt.Commentf("body=%s", rr.Body.String()))
	inbox := decodeInbox(c, rr.Body.Bytes())
	c.Assert(inbox.Data, qt.HasLen, 1)
	c.Check(inbox.Data[0].Kind, qt.Equals, "draft")
	c.Check(inbox.Data[0].ItemType, qt.Equals, "")
	c.Check(inbox.Data[0].Cover, qt.IsNil)
}
