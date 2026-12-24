package uk.vojt.denis.inventario

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp

internal enum class ItemStatus(val code: String, val label: Int) {
    InUse("in_use", R.string.status_in_use),
    Sold("sold", R.string.status_sold),
    Lost("lost", R.string.status_lost),
    Disposed("disposed", R.string.status_disposed),
    WrittenOff("written_off", R.string.status_written_off),
    Donated("donated", R.string.status_donated),
    Stolen("stolen", R.string.status_stolen),
}

internal val sortings = listOf(
    "" to R.string.sort_name, "-name" to R.string.sort_name_desc, "-registered_date" to R.string.sort_newest,
    "registered_date" to R.string.sort_oldest, "-current_price" to R.string.sort_value,
)

private const val NO_AREA = "unassigned"
private const val WHOLE_PLACE = "place:"

/** Every choice applies at once, so the list behind the sheet and the count on the button follow it. */
@Composable
internal fun CatalogFilters(
    query: CatalogQuery, start: CatalogQuery, total: Int?, types: List<ItemType>, areas: List<Area>, places: List<Place>, lookups: ItemLookups,
    change: (CatalogQuery) -> Unit, close: () -> Unit,
) {
    var pickingArea by rememberSaveable { mutableStateOf(false) }
    var pickingSeller by rememberSaveable { mutableStateOf(false) }
    AppSheet(close, stringResource(R.string.filters_and_sort), busy = false) {
        Column(Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState())) {
            ChipGroup(R.string.sort_items, sortings.map { (key, label) -> key to stringResource(label) }, query.sort,
                required = true) { change(query.copy(sort = it)) }
            if (start.area.isEmpty()) ListItem(
                headlineContent = {
                    Text(when {
                        query.unassigned -> stringResource(R.string.unassigned)
                        else -> areas.firstOrNull { it.id == query.area }?.let { areaName(it, places) }
                            ?: places.firstOrNull { it.id == query.place }?.name ?: stringResource(R.string.all_areas)
                    })
                },
                overlineContent = { Text(stringResource(R.string.area)) },
                leadingContent = { GlyphIcon(Glyph.Place) }, trailingContent = { GlyphIcon(Glyph.Chevron) },
                colors = ListItemDefaults.colors(containerColor = Color.Transparent),
                modifier = Modifier.clickable { pickingArea = true }.padding(horizontal = 8.dp),
            )
            if (start.type.isEmpty()) ChipGroup(R.string.filter_type, types.map { it.slug to itemTypeLabel(it) }, query.type) { change(query.copy(type = it)) }
            ChipGroup(R.string.filter_status, ItemStatus.entries.filter { !start.archived || it != ItemStatus.InUse }.map { it.code to stringResource(it.label) }, query.status) {
                change(query.copy(status = it))
            }
            ChipGroup(R.string.report_warranty, WarrantyState.entries.map { it.code to stringResource(it.label) }, query.warranty) {
                change(query.copy(warranty = it))
            }
            if (lookups.tags.isNotEmpty()) ToggleGroup(R.string.web_tags, lookups.tags.map { it.text("slug") to it.text("label") }, query.tags) {
                change(query.tagged(it))
            }
            if (lookups.sellers.isNotEmpty() && start.seller.isEmpty()) ListItem(
                headlineContent = {
                    Text(lookups.sellers.firstOrNull { it.id == query.seller }?.text("name") ?: stringResource(R.string.any_seller))
                },
                overlineContent = { Text(stringResource(R.string.seller)) },
                leadingContent = { GlyphIcon(Glyph.Store) }, trailingContent = { GlyphIcon(Glyph.Chevron) },
                colors = ListItemDefaults.colors(containerColor = Color.Transparent),
                modifier = Modifier.clickable { pickingSeller = true }.padding(horizontal = 8.dp),
            )
            ToggleGroup(R.string.show_only, listOf("lent" to stringResource(R.string.lent_out)), listOfNotNull("lent".takeIf { query.lent })) {
                change(query.copy(lent = "lent" in it))
            }
            if (!start.archived) ToggleGroup(R.string.show_also, listOf("all" to stringResource(R.string.archive_and_drafts)), listOfNotNull("all".takeIf { !query.active })) {
                change(query.copy(active = "all" !in it))
            }
            ToggleGroup(R.string.missing_data, CatalogQuery.gaps.filter { it != CatalogQuery.NO_TAGS || start.tags.isEmpty() }
                .map { it to stringResource(gapLabel(it)) }, query.missing.toList()) {
                change(query.lacking(it.toSet()))
            }
        }
        Row(Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 12.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            OutlinedButton(onClick = { change(start.copy(search = query.search)) }, enabled = query.narrows(start) || query.sort.isNotEmpty()) {
                Text(stringResource(R.string.reset_filters))
            }
            Button(onClick = close, modifier = Modifier.weight(1f)) {
                Text(total?.let { pluralStringResource(R.plurals.show_item_count, it, it) } ?: stringResource(R.string.apply_filters))
            }
        }
    }
    if (pickingArea) AreaSheet(
        areas.filter { start.place.isEmpty() || it.locationId == start.place }, places,
        listOf(Choice("", stringResource(R.string.all_areas), Glyph.Rooms)) + if (start.place.isNotEmpty()) emptyList()
        else listOf(Choice(NO_AREA, stringResource(R.string.unassigned), Glyph.Unlink)) +
            places.takeIf { it.size > 1 }.orEmpty().map { Choice(WHOLE_PLACE + it.id, stringResource(R.string.whole_place, it.name), Glyph.Place) },
        if (query.unassigned) NO_AREA else if (query.place.isNotEmpty() && start.place.isEmpty()) WHOLE_PLACE + query.place else query.area, { pickingArea = false },
    ) { key ->
        val clean = query.copy(area = "", place = "", unassigned = false)
        change(when {
            key == NO_AREA -> clean.copy(unassigned = true)
            key.startsWith(WHOLE_PLACE) -> clean.copy(place = key.removePrefix(WHOLE_PLACE))
            else -> clean.copy(area = key)
        })
        pickingArea = false
    }
    if (pickingSeller) ChoiceSheet(stringResource(R.string.seller), listOf(Choice("", stringResource(R.string.any_seller), Glyph.Store)) +
        lookups.sellers.map { Choice(it.id, it.text("name"), Glyph.Store) }, query.seller, { pickingSeller = false }) {
        change(query.copy(seller = it))
        pickingSeller = false
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun ChipGroup(
    title: Int, options: List<Pair<String, String>>, chosen: String, required: Boolean = false, enabled: Boolean = true,
    choose: (String) -> Unit,
) {
    SectionLabel(stringResource(title), 24.dp)
    FlowRow(Modifier.fillMaxWidth().padding(horizontal = 24.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        options.forEach { (key, label) ->
            val on = key == chosen
            FilterChip(on, { choose(if (on && !required) "" else key) }, label = { Text(label) }, enabled = enabled,
                leadingIcon = if (on) { { GlyphIcon(Glyph.Check, Modifier.size(18.dp)) } } else null)
        }
    }
}

/** Chips of which any number can be on. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun ToggleGroup(title: Int, options: List<Pair<String, String>>, chosen: List<String>, change: (List<String>) -> Unit) {
    SectionLabel(stringResource(title), 24.dp)
    FlowRow(Modifier.fillMaxWidth().padding(horizontal = 24.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        options.forEach { (key, label) ->
            val on = key in chosen
            FilterChip(on, { change(if (on) chosen - key else chosen + key) }, label = { Text(label) },
                leadingIcon = if (on) { { GlyphIcon(Glyph.Check, Modifier.size(18.dp)) } } else null)
        }
    }
}
