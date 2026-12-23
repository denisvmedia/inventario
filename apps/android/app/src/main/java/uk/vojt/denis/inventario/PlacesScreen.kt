package uk.vojt.denis.inventario

import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp

@OptIn(ExperimentalFoundationApi::class)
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
    val haptics = LocalHapticFeedback.current
    LaunchedEffect(places, areas, failure) { pulled = false }
    val totals by produceState(emptyMap<String, PlaceValue>(), places, areas) { if (areas != null) attempt({}) { value = api.placeTotals(group.slug) } }
    fun edit(isArea: Boolean, id: String? = null, parent: String = "") {
        editingArea = isArea
        storageId = id
        parentId = parent
        editing = true
    }

    AppScreen(
        title = { ScreenTitle(stringResource(R.string.places)) }, actions = { AccountButton(Modifier.padding(end = 12.dp)) },
        fab = {
            if (group.canManagePlaces && places != null) ExtendedFloatingActionButton(
                onClick = { edit(false) }, text = { Text(stringResource(R.string.add_location)) }, icon = { GlyphIcon(Glyph.Add, description = stringResource(R.string.add_location)) },
            )
        },
    ) { padding ->
        Refreshable(pulled, { pulled = true; reload() }, padding.calculateTopPadding()) {
            LazyVerticalGrid(RowColumns, Modifier.fillMaxSize(), contentPadding = padding.withButton()) {
                item(key = "state", span = FullRow) {
                    FailureRow(failure, reload)
                    if (failure == null && (places == null || areas == null)) SkeletonRows(6)
                    if (places?.isEmpty() == true) EmptyInventory(Glyph.Rooms, stringResource(R.string.no_places))
                }
                places.orEmpty().forEach { place ->
                    item(key = place.id, span = FullRow) {
                        Row(Modifier.animateItem(fadeInSpec = null).fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 12.dp).heightIn(min = 48.dp),
                            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                            if (place.icon.isNotBlank()) Text(place.icon, style = MaterialTheme.typography.headlineSmall)
                            Column(Modifier.weight(1f).clickable { openPlace(place.id) }) {
                                Text(place.name, Modifier.semantics { heading() }, style = MaterialTheme.typography.titleMedium)
                                listOfNotNull(place.description.ifBlank { null }, place.address.ifBlank { null }, totalText(totals[place.id], group.currency)).forEach { line ->
                                    Text(line, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                }
                            }
                            RowMenu(place.name, listOfNotNull(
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
                        ListItem(
                            headlineContent = { Text(area.name) }, leadingContent = { if (area.icon.isBlank()) GlyphTile(Glyph.Place) else IconTile(area.icon) },
                            supportingContent = totalText(totals[area.id], group.currency)?.let { { Text(it) } },
                            trailingContent = {
                                RowMenu(area.name, listOfNotNull(
                                    PlaceAction(Glyph.Edit, R.string.edit) { edit(true, area.id, place.id) }.takeIf { group.canManagePlaces },
                                    PlaceAction(Glyph.Qr, R.string.print_label) { printLabels(listOf(area.id)) },
                                ))
                            },
                            modifier = Modifier.animateItem(fadeInSpec = null).combinedClickable(onLongClick = if (group.canManagePlaces) { {
                                haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                                edit(true, area.id, place.id)
                            } } else null) { openArea(area.id) },
                        )
                    }
                }
            }
        }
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

private class PlaceAction(val glyph: Glyph, val label: Int, val run: () -> Unit)

@Composable
private fun RowMenu(name: String, actions: List<PlaceAction>) {
    var open by remember { mutableStateOf(false) }
    Box {
        IconButton({ open = true }) { GlyphIcon(Glyph.More, description = stringResource(R.string.actions_for, name)) }
        DropdownMenu(open, { open = false }) {
            actions.forEach { action ->
                DropdownMenuItem({ Text(stringResource(action.label)) }, leadingIcon = { GlyphIcon(action.glyph) },
                    onClick = { open = false; action.run() })
            }
        }
    }
}
