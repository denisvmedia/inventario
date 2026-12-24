package uk.vojt.denis.inventario

import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp

@Composable
internal fun PlacesScreen(
    places: List<Place>?, areas: List<Area>?, failure: Failure?, group: Group, api: InventoryApi,
    reload: () -> Unit, openArea: (String) -> Unit, openPlace: (String) -> Unit, printLabels: (List<String>) -> Unit,
    clearArea: (String) -> Unit,
) {
    var editing by rememberSaveable { mutableStateOf(false) }
    var editingArea by rememberSaveable { mutableStateOf(false) }
    var storageId by rememberSaveable { mutableStateOf<String?>(null) }
    var parentId by rememberSaveable { mutableStateOf("") }
    var pulled by remember { mutableStateOf(false) }
    LaunchedEffect(places, areas, failure) { pulled = false }
    val totals = rememberPlaceTotals(api, group, areas, 0)
    var adding by rememberSaveable { mutableStateOf(false) }
    // With one location its level says nothing, so the areas take the whole page.
    val only = places?.singleOrNull()
    fun edit(isArea: Boolean, id: String? = null, parent: String = "") {
        editingArea = isArea
        storageId = id
        parentId = parent
        editing = true
    }

    AppScreen(
        title = {
            if (only == null) ScreenTitle(stringResource(R.string.places))
            else Column(Modifier.clip(MaterialTheme.shapes.small).clickable(onClickLabel = stringResource(R.string.open_named, only.name)) { openPlace(only.id) }.padding(end = 8.dp)) {
                ScreenTitle(stringResource(R.string.places))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    val count = totals[only.id]?.items?.takeIf { it > 0 }?.let { pluralStringResource(R.plurals.item_count, it, it) }
                    Text(listOfNotNull(listOf(only.icon, only.name).filter(String::isNotBlank).joinToString(" "), count).joinToString(" · "),
                        Modifier.weight(1f, fill = false), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1, overflow = TextOverflow.Ellipsis)
                    GlyphIcon(Glyph.Chevron, Modifier.size(18.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
        }, actions = { AccountButton(Modifier.padding(end = 12.dp)) },
        fab = {
            if (group.canManagePlaces && places != null) ExtendedFloatingActionButton(
                onClick = { if (places.isEmpty()) edit(false) else adding = true },
                text = { Text(stringResource(if (places.isEmpty()) R.string.add_location else R.string.add)) }, icon = { GlyphIcon(Glyph.Add, description = stringResource(if (places.isEmpty()) R.string.add_location else R.string.add)) },
            )
        },
    ) { padding ->
        Refreshable(pulled, { pulled = true; reload() }, padding.calculateTopPadding()) {
            if (only != null && areas != null) LazyVerticalGrid(
                AreaColumns, Modifier.fillMaxSize(), horizontalArrangement = Arrangement.spacedBy(CardGap), verticalArrangement = Arrangement.spacedBy(CardGap),
                contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = padding.calculateTopPadding() + 8.dp, bottom = padding.calculateBottomPadding() + 88.dp),
            ) {
                item(key = "state", span = FullRow) {
                    FailureRow(failure, reload)
                    if (areas.isEmpty()) EmptyInventory(Glyph.Rooms, stringResource(R.string.no_areas))
                }
                items(areas, key = Area::id) { area ->
                    AreaCard(area, totals[area.id], if (group.canManagePlaces) { { edit(true, area.id, only.id) } } else null) { openArea(area.id) }
                }
            } else LazyVerticalGrid(RowColumns, Modifier.fillMaxSize(), contentPadding = padding.withButton()) {
                item(key = "state", span = FullRow) {
                    FailureRow(failure, reload)
                    if (failure == null && (places == null || areas == null)) SkeletonRows(6)
                    if (places?.isEmpty() == true) EmptyInventory(Glyph.Rooms, stringResource(R.string.no_places))
                }
                places.orEmpty().forEach { place ->
                    item(key = place.id, span = FullRow) {
                        Row(Modifier.animateItem(fadeInSpec = null).fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 12.dp).heightIn(min = 48.dp),
                            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                            PlaceIcon(place.icon)
                            Column(Modifier.weight(1f).clickable { openPlace(place.id) }) {
                                Text(place.name, Modifier.semantics { heading() }, style = MaterialTheme.typography.titleLarge)
                                listOfNotNull(place.description.ifBlank { null }, place.address.ifBlank { null }, totalText(totals[place.id], group.currency)).forEach { line ->
                                    Text(line, maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodySmall,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                                }
                            }
                            ActionMenu(stringResource(R.string.actions_for, place.name), listOfNotNull(
                                PlaceAction(Glyph.Box, R.string.show_items) { openPlace(place.id) },
                                PlaceAction(Glyph.Add, R.string.add_area) { edit(true, parent = place.id) }.takeIf { group.canManagePlaces },
                                PlaceAction(Glyph.Edit, R.string.edit) { edit(false, place.id) }.takeIf { group.canManagePlaces },
                                PlaceAction(Glyph.Qr, R.string.print_labels) {
                                    printLabels(areas.orEmpty().filter { it.locationId == place.id }.map(Area::id))
                                }.takeIf { areas.orEmpty().any { it.locationId == place.id } },
                            ))
                        }
                    }
                    val inside = areas.orEmpty().filter { it.locationId == place.id }
                    if (inside.isEmpty() && areas != null) item(key = "empty-${place.id}", span = FullRow) {
                        Text(stringResource(R.string.no_areas), Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
                            style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    items(inside, key = Area::id) { area ->
                        AreaRow(area, totals[area.id], group.currency, hold = if (group.canManagePlaces) { { edit(true, area.id, place.id) } } else null, menu = {
                            ActionMenu(stringResource(R.string.actions_for, area.name), listOfNotNull(
                                PlaceAction(Glyph.Edit, R.string.edit) { edit(true, area.id, place.id) }.takeIf { group.canManagePlaces },
                                PlaceAction(Glyph.Qr, R.string.print_label) { printLabels(listOf(area.id)) },
                            ))
                        }) { openArea(area.id) }
                    }
                }
            }
        }
    }
    if (adding) AppSheet({ adding = false }, stringResource(R.string.add), busy = false) {
        SheetAction(Glyph.Rooms, if (only != null) stringResource(R.string.area_in, only.name) else stringResource(R.string.area)) {
            adding = false
            edit(true, parent = only?.id.orEmpty())
        }
        SheetAction(Glyph.Place, stringResource(R.string.new_location), stringResource(R.string.new_location_hint).takeIf { only != null }) { adding = false; edit(false) }
    }
    if (editing) StorageEditor(
        editingArea, storageId, parentId, group, api, places.orEmpty(), areas.orEmpty(),
        close = { editing = false },
        saved = { deleted ->
            if (deleted) {
                if (editingArea) storageId?.let(clearArea)
                else areas.orEmpty().filter { it.locationId == storageId }.forEach { clearArea(it.id) }
            }
            editing = false
            reload()
        },
    )
}

/** "8 items · CZK 45,000" */
@Composable
private fun totalText(total: PlaceValue?, currency: String): String? {
    if (total == null || total.items == 0) return null
    val count = pluralStringResource(R.plurals.item_count, total.items, total.items)
    return if (total.value.signum() > 0) "$count · ${money(total.value.toPlainString(), currency)}" else count
}

internal class PlaceAction(val glyph: Glyph, val label: Int, val run: () -> Unit)

/** How many items the places hold, and their value. The page is complete without it. */
@Composable
internal fun rememberPlaceTotals(api: InventoryApi, group: Group, areas: List<Area>?, reload: Int): Map<String, PlaceValue> {
    val totals by produceState(emptyMap<String, PlaceValue>(), api, areas, reload) { if (areas != null) attempt({}) { value = api.placeTotals(group.slug) } }
    return totals
}

private val AreaColumns @Composable get() = GridCells.Adaptive(if (LocalDensity.current.largeText) 240.dp else 150.dp)

@Composable
internal fun AreaRow(
    area: Area, total: PlaceValue?, currency: String, hold: (() -> Unit)? = null, menu: (@Composable () -> Unit)? = null, open: () -> Unit,
) = ListItem(
    headlineContent = { Text(area.name) }, leadingContent = { PlaceIcon(area.icon) },
    supportingContent = totalText(total, currency)?.let { { Text(it) } }, trailingContent = menu,
    modifier = Modifier.pressable(open, hold),
)

/** An area with an icon large enough to find it without reading. */
@Composable
private fun AreaCard(area: Area, total: PlaceValue?, hold: (() -> Unit)?, open: () -> Unit) = Column(
    Modifier.fillMaxWidth().clip(MaterialTheme.shapes.large).background(MaterialTheme.colorScheme.surfaceContainer).pressable(open, hold)
        .heightIn(min = 132.dp).padding(16.dp),
    verticalArrangement = Arrangement.spacedBy(12.dp),
) {
    if (area.icon.isBlank()) GlyphIcon(Glyph.Place, Modifier.size(48.dp), tint = MaterialTheme.colorScheme.primary)
    else Text(area.icon, style = MaterialTheme.typography.displaySmall)
    Column {
        Text(area.name, style = MaterialTheme.typography.titleMedium, maxLines = 2, overflow = TextOverflow.Ellipsis)
        if (total != null && total.items > 0) Text(pluralStringResource(R.plurals.item_count, total.items, total.items),
            style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
internal fun ActionMenu(label: String, actions: List<PlaceAction>) {
    if (actions.isEmpty()) return
    var open by remember { mutableStateOf(false) }
    Box {
        IconButton({ open = true }) { GlyphIcon(Glyph.More, description = label) }
        DropdownMenu(open, { open = false }) {
            actions.forEach { action ->
                DropdownMenuItem({ Text(stringResource(action.label)) }, leadingIcon = { GlyphIcon(action.glyph) },
                    onClick = { open = false; action.run() })
            }
        }
    }
}
