//go:build !legacy_xml_backup

package backup_test

import (
	"encoding/json"
	"strings"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"

	"go.5x5.cz/inventario/models"
)

// subtreeFixture extends the inb fixture (Home > Living Room > TV) with a
// second area of Home that holds an item, an item of Living Room in the Trash,
// and an Office location the selection never names, each with files.
type subtreeFixture struct {
	*inbFixture

	tv, drill, trashed, desk *models.Commodity
	garage, officeArea       *models.Area
	office                   *models.Location

	homeFile, livingRoomFile, garageFile, tvFile, drillFile string
	officeFile, officeAreaFile, deskFile, standaloneFile    string
}

func newSubtreeFixture(c *qt.C) *subtreeFixture {
	f := &subtreeFixture{inbFixture: newInbFixture(c)}
	owner := models.TenantGroupAwareEntityID{TenantID: "tenant-a", GroupID: f.group.ID, CreatedByUserID: f.user.ID}

	locReg := must.Must(f.fs.LocationRegistryFactory.CreateUserRegistry(f.ctx))
	areaReg := must.Must(f.fs.AreaRegistryFactory.CreateUserRegistry(f.ctx))
	comReg := must.Must(f.fs.CommodityRegistryFactory.CreateUserRegistry(f.ctx))

	newItem := func(name, areaID string) *models.Commodity {
		return must.Must(comReg.Create(f.ctx, models.Commodity{
			TenantGroupAwareEntityID: owner,
			Name:                     name,
			ShortName:                strings.ToLower(name),
			Type:                     models.CommodityTypeOther,
			AreaID:                   new(areaID),
			Count:                    1,
			Status:                   models.CommodityStatusInUse,
			OriginalPriceCurrency:    "USD",
		}))
	}

	for _, com := range must.Must(comReg.List(f.ctx)) {
		if com.Name == "TV" {
			f.tv = com
		}
	}
	c.Assert(f.tv, qt.IsNotNil)

	f.garage = must.Must(areaReg.Create(f.ctx, models.Area{TenantGroupAwareEntityID: owner, Name: "Garage", LocationID: f.locID}))
	f.drill = newItem("Drill", f.garage.ID)
	f.trashed = newItem("Old lamp", f.areaID)
	must.Must(comReg.Trash(f.ctx, f.trashed.ID, f.user.ID, time.Now()))

	f.office = must.Must(locReg.Create(f.ctx, models.Location{TenantGroupAwareEntityID: owner, Name: "Office", Address: "9 Side St"}))
	f.officeArea = must.Must(areaReg.Create(f.ctx, models.Area{TenantGroupAwareEntityID: owner, Name: "Desk drawer", LocationID: f.office.ID}))
	f.desk = newItem("Stapler", f.officeArea.ID)

	f.homeFile = f.attachEntityFile(c, "location", f.locID, "files", "lease", ".pdf", "application/pdf", 64)
	f.livingRoomFile = f.attachEntityFile(c, "area", f.areaID, "images", "living-room", ".jpg", "image/jpeg", 64)
	f.garageFile = f.attachEntityFile(c, "area", f.garage.ID, "images", "garage", ".jpg", "image/jpeg", 64)
	f.tvFile = f.attachEntityFile(c, "commodity", f.tv.ID, "images", "tv", ".jpg", "image/jpeg", 64)
	f.drillFile = f.attachEntityFile(c, "commodity", f.drill.ID, "documents", "drill-receipt", ".pdf", "application/pdf", 64)
	f.officeFile = f.attachEntityFile(c, "location", f.office.ID, "files", "office-lease", ".pdf", "application/pdf", 64)
	f.officeAreaFile = f.attachEntityFile(c, "area", f.officeArea.ID, "images", "drawer", ".jpg", "image/jpeg", 64)
	f.deskFile = f.attachEntityFile(c, "commodity", f.desk.ID, "images", "stapler", ".jpg", "image/jpeg", 64)
	f.standaloneFile = f.attachStandaloneFile(c, "receipt-scan", ".pdf", "application/pdf", 64)
	return f
}

// exportSelection runs a selected_items export of the given picks and returns
// the inner member order, every JSON member concatenated, and the manifest
// statistics.
func (f *subtreeFixture) exportSelection(c *qt.C, picks ...models.ExportSelectedItem) (order []string, docs string, stats map[string]any) {
	_, archive := f.runExportRow(c, testSigner(c), models.Export{
		TenantGroupAwareEntityID: models.TenantGroupAwareEntityID{TenantID: "tenant-a", GroupID: f.group.ID, CreatedByUserID: f.user.ID},
		Type:                     models.ExportTypeSelectedItems,
		Status:                   models.ExportStatusPending,
		Description:              "selection",
		SelectedItems:            models.ValuerSlice[models.ExportSelectedItem](picks),
	})
	order, jsons := innerMembers(c, archive)
	var all strings.Builder
	for name, body := range jsons {
		if name != "manifest.json" {
			all.Write(body)
		}
	}
	var manifest map[string]any
	c.Assert(json.Unmarshal(jsons["manifest.json"], &manifest), qt.IsNil)
	return order, all.String(), manifest["statistics"].(map[string]any)
}

func (f *subtreeFixture) assertCounts(c *qt.C, stats map[string]any, locations, areas, items int) {
	c.Helper()
	c.Check(stats["locationCount"], qt.Equals, float64(locations))
	c.Check(stats["areaCount"], qt.Equals, float64(areas))
	c.Check(stats["commodityCount"], qt.Equals, float64(items))
}

// A location picked with include_all, which is what the wizard sends, brings
// all its areas, their items and the files those records own. The Trash,
// standalone files and the rest of the group stay out.
func TestINBExport_SelectedLocationWithIncludeAllBringsItsAreasAndItems(t *testing.T) {
	c := qt.New(t)
	f := newSubtreeFixture(c)
	home := f.locationByID(c, f.locID)

	order, docs, stats := f.exportSelection(c, models.ExportSelectedItem{
		ID: home.ID, Type: models.ExportSelectedItemTypeLocation, Name: home.Name, IncludeAll: true,
	})

	f.assertCounts(c, stats, 1, 2, 2)
	for _, uuid := range []string{home.UUID, f.areaByID(c, f.areaID).UUID, f.garage.UUID, f.tv.UUID, f.drill.UUID} {
		c.Check(docs, qt.Contains, uuid)
	}
	for _, file := range []string{f.homeFile, f.livingRoomFile, f.garageFile, f.tvFile, f.drillFile} {
		c.Check(hasMember(order, file), qt.IsTrue, qt.Commentf("file %s must be in the archive", file))
	}
	c.Check(stats["fileCount"], qt.Equals, float64(5))

	for _, uuid := range []string{f.trashed.UUID, f.office.UUID, f.officeArea.UUID, f.desk.UUID} {
		c.Check(docs, qt.Not(qt.Contains), uuid)
	}
	for _, file := range []string{f.officeFile, f.officeAreaFile, f.deskFile, f.standaloneFile} {
		c.Check(hasMember(order, file), qt.IsFalse, qt.Commentf("file %s must not be in the archive", file))
	}
}

// Without include_all a location pick stays what it was: the location row and
// its own files, no areas and no items.
func TestINBExport_SelectedLocationWithoutIncludeAllHoldsOnlyTheLocation(t *testing.T) {
	c := qt.New(t)
	f := newSubtreeFixture(c)
	home := f.locationByID(c, f.locID)

	order, docs, stats := f.exportSelection(c, models.ExportSelectedItem{
		ID: home.ID, Type: models.ExportSelectedItemTypeLocation, Name: home.Name,
	})

	f.assertCounts(c, stats, 1, 0, 0)
	c.Check(docs, qt.Contains, home.UUID)
	c.Check(hasMember(order, f.homeFile), qt.IsTrue)
	for _, file := range []string{f.livingRoomFile, f.garageFile, f.tvFile, f.drillFile} {
		c.Check(hasMember(order, file), qt.IsFalse, qt.Commentf("file %s must not be in the archive", file))
	}
	c.Check(stats["fileCount"], qt.Equals, float64(1))
}

// An area picked with include_all brings its items and its own files. Its
// location is in the archive to hold it, without the location's files, and
// the location's other areas stay out.
func TestINBExport_SelectedAreaWithIncludeAllBringsItsItems(t *testing.T) {
	c := qt.New(t)
	f := newSubtreeFixture(c)

	order, docs, stats := f.exportSelection(c, models.ExportSelectedItem{
		ID: f.garage.ID, Type: models.ExportSelectedItemTypeArea, Name: f.garage.Name, IncludeAll: true,
	})

	f.assertCounts(c, stats, 1, 1, 1)
	c.Check(docs, qt.Contains, f.drill.UUID)
	c.Check(docs, qt.Not(qt.Contains), f.tv.UUID)
	c.Check(hasMember(order, f.garageFile), qt.IsTrue)
	c.Check(hasMember(order, f.drillFile), qt.IsTrue)
	for _, file := range []string{f.homeFile, f.livingRoomFile, f.tvFile} {
		c.Check(hasMember(order, file), qt.IsFalse, qt.Commentf("file %s must not be in the archive", file))
	}
}

func (f *subtreeFixture) locationByID(c *qt.C, id string) *models.Location {
	locReg := must.Must(f.fs.LocationRegistryFactory.CreateUserRegistry(f.ctx))
	loc, err := locReg.Get(f.ctx, id)
	c.Assert(err, qt.IsNil)
	return loc
}

func (f *subtreeFixture) areaByID(c *qt.C, id string) *models.Area {
	areaReg := must.Must(f.fs.AreaRegistryFactory.CreateUserRegistry(f.ctx))
	area, err := areaReg.Get(f.ctx, id)
	c.Assert(err, qt.IsNil)
	return area
}

// hasMember reports whether a byte member of the archive carries the file
// UUID in its name.
func hasMember(order []string, fileUUID string) bool {
	for _, name := range order {
		if name != "files/_index.json" && strings.Contains(name, fileUUID) {
			return true
		}
	}
	return false
}
