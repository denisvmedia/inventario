package memory

import (
	"context"
	"slices"
	"strings"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/internal/filepicker"
)

func (r *FileRegistry) ListForAttachment(ctx context.Context, query registry.AttachmentQuery, offset, limit int) ([]*models.FileEntity, int, error) {
	if r.groupID == "" || appctx.GroupIDFromContext(ctx) != r.groupID {
		return nil, 0, registry.ErrFieldRequired
	}
	files, err := r.List(ctx)
	if err != nil {
		return nil, 0, err
	}
	search := strings.TrimSpace(query.Search) != ""
	var namesFor pickerRegistries
	if search {
		namesFor, err = r.pickerRegistries(ctx)
		if err != nil {
			return nil, 0, err
		}
	}
	ranking := filepicker.New(query)
	for _, file := range files {
		if err := ctx.Err(); err != nil {
			return nil, 0, err
		}
		if file.IsExportOwned() {
			continue
		}
		links := file.OrdinaryLinks()
		var names []string
		if search {
			for _, link := range links {
				if name := namesFor.lookup(ctx, link); name != "" {
					names = append(names, name)
				}
			}
		}
		ranking.Add(file, len(links) != 0, names)
	}
	ids, total := ranking.Page(offset, limit)
	page, err := r.GetMany(ctx, ids)
	return page, total, err
}

type pickerRegistries struct {
	items     registry.CommodityRegistry
	areas     registry.AreaRegistry
	locations registry.LocationRegistry
}

func (r *FileRegistry) pickerRegistries(ctx context.Context) (pickerRegistries, error) {
	var regs pickerRegistries
	if r.commodityFactory == nil || r.areaFactory == nil || r.locationFactory == nil {
		return regs, registry.ErrFieldRequired
	}
	var err error
	if regs.items, err = r.commodityFactory.CreateUserRegistry(ctx); err != nil {
		return regs, err
	}
	if regs.areas, err = r.areaFactory.CreateUserRegistry(ctx); err != nil {
		return regs, err
	}
	regs.locations, err = r.locationFactory.CreateUserRegistry(ctx)
	return regs, err
}

// linkedNameContains reports whether the lowercase query is in the name of
// something the file is attached to.
func (regs pickerRegistries) linkedNameContains(ctx context.Context, file *models.FileEntity, query string) bool {
	return slices.ContainsFunc(file.OrdinaryLinks(), func(link models.FileLink) bool {
		return strings.Contains(strings.ToLower(regs.lookup(ctx, link)), query)
	})
}

// Resolve only live ordinary links through the current group's registries.
func (regs pickerRegistries) lookup(ctx context.Context, link models.FileLink) string {
	switch link.EntityType {
	case models.FileLinkCommodity:
		if item, err := regs.items.Get(ctx, link.EntityID); err == nil {
			return item.Name
		}
	case models.FileLinkArea:
		if area, err := regs.areas.Get(ctx, link.EntityID); err == nil {
			return area.Name
		}
	case models.FileLinkLocation:
		if location, err := regs.locations.Get(ctx, link.EntityID); err == nil {
			return location.Name
		}
	}
	return ""
}
