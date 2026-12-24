package uk.vojt.denis.inventario

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import org.json.JSONObject
import java.time.LocalDate

/** What can be done with an item, or with several at once. */
internal enum class ItemTask { History, Label, Report, Move, Area, Status, Type, Tags, Trash }

/** The app bar while items are selected: how many, and what can be done with them. */
@Composable
internal fun RowScope.SelectionActions(choose: (ItemTask) -> Unit, selectAll: () -> Unit, movable: Boolean) {
    var more by remember { mutableStateOf(false) }
    IconButton({ choose(ItemTask.Area) }) { GlyphIcon(Glyph.Place, description = stringResource(R.string.move_to_area)) }
    IconButton({ choose(ItemTask.Tags) }) { GlyphIcon(Glyph.Tag, description = stringResource(R.string.change_tags)) }
    IconButton({ choose(ItemTask.Trash) }) { GlyphIcon(Glyph.Delete, description = stringResource(R.string.move_to_trash)) }
    Box {
        IconButton({ more = true }) { GlyphIcon(Glyph.More, description = stringResource(R.string.more_actions)) }
        DropdownMenu(more, { more = false }) {
            listOfNotNull(
                Triple(Glyph.Swap, R.string.change_status, ItemTask.Status), Triple(Glyph.Category, R.string.change_type, ItemTask.Type),
                Triple(Glyph.Move, R.string.move_to_inventory, ItemTask.Move).takeIf { movable },
                Triple(Glyph.Print, R.string.print_labels, ItemTask.Label), Triple(Glyph.Report, R.string.web_insurance, ItemTask.Report),
            ).forEach { (glyph, label, task) ->
                DropdownMenuItem({ Text(stringResource(label)) }, leadingIcon = { GlyphIcon(glyph) }, onClick = { more = false; choose(task) })
            }
            DropdownMenuItem({ Text(stringResource(R.string.select_all)) }, leadingIcon = { GlyphIcon(Glyph.Select) }, onClick = { more = false; selectAll() })
        }
    }
}

/** The form for one change of the selected items. [done] gets the result to show. */
@Composable
internal fun BulkSheet(
    task: ItemTask, ids: Collection<String>, group: Group, groups: List<Group>, api: InventoryApi, types: List<ItemType>, areas: List<Area>,
    places: List<Place>, lookups: ItemLookups, close: () -> Unit, done: (BulkResult) -> Unit,
) {
    val mutation = rememberMutation()
    val count = pluralStringResource(R.plurals.item_count, ids.size, ids.size)
    fun change(fields: JSONObject, action: String) {
        var result = BulkResult(emptyList(), emptyList())
        // parity-ops: POST /g/{groupSlug}/commodities/bulk-update, POST /g/{groupSlug}/commodities/bulk-move,
        //             POST /g/{groupSlug}/commodities/bulk-move-to-group, POST /g/{groupSlug}/commodities/bulk-delete
        mutation.run({ done(result) }) { result = api.bulk("commodities", ids, fields, "g", group.slug, "commodities", action) }
    }
    fun patch(fields: JSONObject) = change(obj("patch" to fields), "bulk-update")
    if (mutation.busy && task in setOf(ItemTask.Area, ItemTask.Type)) {
        AppSheet(close, count, busy = true) { LinearProgressIndicator(Modifier.fillMaxWidth().padding(24.dp)) }
        return
    }
    if (mutation.failure != null && task in setOf(ItemTask.Area, ItemTask.Type)) {
        AppSheet(close, count, busy = false) { Box(Modifier.padding(24.dp)) { ErrorText(mutation.failure) } }
        return
    }
    when (task) {
        ItemTask.Area -> AreaSheet(areas, places, listOf(Choice("", stringResource(R.string.unassigned), Glyph.Unlink)), null, close) {
            change(obj("area_id" to it.ifBlank { null }), "bulk-move")
        }
        ItemTask.Type -> ChoiceSheet(stringResource(R.string.change_type), types.map { Choice(it.slug, itemTypeLabel(it), itemGlyph(it.slug)) }, null, close) {
            patch(obj("type" to it))
        }
        // A sale needs a price, which belongs to one item.
        ItemTask.Status -> FormSheet(stringResource(R.string.change_status), listOf(
            FormLine("value", R.string.filter_status, Input.Choice, required = true, glyph = Glyph.Swap,
                choices = ItemStatus.entries.filter { it != ItemStatus.Sold }.map { Choice(it.code, stringResource(it.label)) }),
            FormLine("date", R.string.status_date, Input.Date) { it["value"] != ItemStatus.InUse.code },
            FormLine("note", R.string.notes, Input.Notes, limit = 1000) { it["value"] != ItemStatus.InUse.code },
        ), mapOf("value" to ItemStatus.InUse.code, "date" to LocalDate.now().toString()), mutation, close, intro = count) { values ->
            val status = obj("value" to values["value"])
            if (values["value"] != ItemStatus.InUse.code) {
                values["date"]?.takeIf(String::isNotBlank)?.let { status.put("date", it) }
                values["note"]?.takeIf(String::isNotBlank)?.let { status.put("note", it) }
            }
            patch(obj("status" to status))
        }
        ItemTask.Tags -> TagSheet(count, lookups.tags, emptyList(), mutation, close, removable = true) { add, remove ->
            patch(obj("tags" to obj("add" to add.toJson(), "remove" to remove.toJson())))
        }
        ItemTask.Trash -> ConfirmInventoryAction(R.string.move_to_trash, stringResource(R.string.trash_items_confirmation, count), mutation.busy,
            mutation.failure, close) { change(JSONObject(), "bulk-delete") }
        ItemTask.Move -> MoveSheet(count, group, groups, api, mutation, close) { target, area ->
            change(obj("target_group" to target.slug, "expected_currency" to target.currency, "area_id" to area.ifBlank { null }), "bulk-move-to-group")
        }
        else -> Unit
    }
}

/** Another inventory of the account and a place in it. */
@Composable
private fun MoveSheet(
    count: String, group: Group, groups: List<Group>, api: InventoryApi, mutation: Mutation, close: () -> Unit, move: (Group, String) -> Unit,
) {
    var target by rememberSaveable { mutableStateOf("") }
    val chosen = groups.firstOrNull { it.slug == target }
    var areas by remember { mutableStateOf<List<Choice>>(emptyList()) }
    LaunchedEffect(target) {
        areas = emptyList()
        if (target.isNotEmpty()) attempt({}) {
            val places = api.locations(target)
            areas = api.areas(target).map { Choice(it.id, areaName(it, places), Glyph.Rooms) }
        }
    }
    if (chosen == null) {
        ChoiceSheet(stringResource(R.string.move_to_inventory), groups.filter { it.slug != group.slug && it.canWrite }.map {
            Choice(it.slug, it.name, Glyph.Box, it.currency)
        }, null, close) { target = it }
        return
    }
    val intro = stringResource(R.string.move_intro, count, chosen.name) +
        if (chosen.currency != group.currency) "\n\n" + stringResource(R.string.move_currency, group.currency, chosen.currency) else ""
    FormSheet(stringResource(R.string.move_to_inventory), listOf(FormLine("area", R.string.area, Input.Choice, glyph = Glyph.Place,
        choices = listOf(Choice("", stringResource(R.string.unassigned), Glyph.Unlink)) + areas)), mapOf("area" to ""), mutation, close,
        R.string.move, intro) { values -> move(chosen, values["area"].orEmpty()) }
}

/**
 * Picks tags from the list or writes new ones. With [removable] every known tag has three states: leave, add, remove.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun TagSheet(
    intro: String?, known: List<Record>, chosen: List<String>, mutation: Mutation, close: () -> Unit, removable: Boolean = false,
    save: (List<String>, List<String>) -> Unit,
) {
    var add by rememberSaveable { mutableStateOf(chosen) }
    var remove by rememberSaveable { mutableStateOf(emptyList<String>()) }
    var typed by rememberSaveable { mutableStateOf("") }
    fun toggle(key: String) {
        when {
            key in add -> { add = add - key; if (removable) remove = remove + key }
            key in remove -> remove = remove - key
            else -> add = add + key
        }
    }
    fun enter() {
        val label = typed.trim()
        if (label.isEmpty()) return
        val existing = known.firstOrNull { it.text("label").equals(label, ignoreCase = true) }?.text("slug") ?: label
        if (existing !in add) add = add + existing
        remove = remove - existing
        typed = ""
    }
    AppSheet(close, stringResource(R.string.web_tags), mutation.busy) {
        SheetForm(mutation.failure, actions = {
            Button({ enter(); save(add, remove) }, Modifier.weight(1f),
                enabled = !mutation.busy && (!removable || add.isNotEmpty() || remove.isNotEmpty() || typed.isNotBlank())) {
                Text(stringResource(if (mutation.busy) R.string.saving else R.string.apply_filters))
            }
        }) {
            if (intro != null) Text(intro, color = MaterialTheme.colorScheme.onSurfaceVariant)
            OutlinedTextField(typed, { typed = it.takeRunes(64) }, Modifier.fillMaxWidth(), singleLine = true, shape = MaterialTheme.shapes.medium,
                label = { Text(stringResource(R.string.find_or_add_tag)) },
                trailingIcon = if (typed.isBlank()) null else {
                    { IconButton(::enter) { GlyphIcon(Glyph.Add, description = stringResource(R.string.add_tag)) } }
                },
                keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(imeAction = androidx.compose.ui.text.input.ImeAction.Done),
                keyboardActions = androidx.compose.foundation.text.KeyboardActions(onDone = { enter() }))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                val labels = known.associate { it.text("slug") to it.text("label") }
                val slugs = (add + known.map { it.text("slug") }).distinct()
                    .filter { typed.isBlank() || (labels[it] ?: it).contains(typed.trim(), ignoreCase = true) }
                slugs.forEach { slug ->
                    val on = slug in add
                    val off = slug in remove
                    FilterChip(on || off, { toggle(slug) }, { Text(labels[slug] ?: slug) }, leadingIcon = {
                        when {
                            on -> GlyphIcon(Glyph.Check, Modifier.size(18.dp))
                            off -> GlyphIcon(Glyph.Close, Modifier.size(18.dp), stringResource(R.string.tag_removed))
                            else -> TagDot(known.firstOrNull { it.text("slug") == slug }?.text("color").orEmpty())
                        }
                    }, colors = if (off) FilterChipDefaults.filterChipColors(selectedContainerColor = MaterialTheme.colorScheme.errorContainer,
                        selectedLabelColor = MaterialTheme.colorScheme.onErrorContainer) else FilterChipDefaults.filterChipColors())
                }
            }
            if (removable) Text(stringResource(R.string.tag_states_hint), style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

/** Names the records a change could not be applied to. */
@Composable
internal fun BulkFailures(result: BulkResult, close: () -> Unit) = AlertDialog(
    onDismissRequest = close,
    title = { Text(pluralStringResource(R.plurals.bulk_failed, result.failed.size, result.failed.size)) },
    text = {
        LazyColumn(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            items(result.failed) { (name, code) ->
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Column {
                        Text(name, style = MaterialTheme.typography.bodyLarge)
                        Text(stringResource(when (code) {
                            "lent_out" -> R.string.bulk_lent
                            "in_trash", "not_found" -> R.string.bulk_missing
                            else -> R.string.bulk_refused
                        }), style = MaterialTheme.typography.bodySmall)
                    }
                }
            }
        }
    },
    confirmButton = { TextButton(close) { Text(stringResource(R.string.close)) } },
)
