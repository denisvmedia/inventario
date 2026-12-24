package uk.vojt.denis.inventario

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch
import org.json.JSONObject

private enum class TrashStep { Purge, Empty }

/** Deleted items and files, until the server removes them for good. */
@Composable
internal fun TrashScreen(group: Group, api: InventoryApi, message: SnackbarHostState, back: () -> Unit, restored: () -> Unit) {
    val resources = LocalResources.current
    val scope = rememberCoroutineScope()
    val mutation = rememberMutation()
    var files by rememberSaveable { mutableStateOf(false) }
    var request by remember { mutableIntStateOf(0) }
    var picked by remember(files) { mutableStateOf(emptySet<String>()) }
    var step by rememberSaveable { mutableStateOf<TrashStep?>(null) }
    var refused by remember { mutableStateOf<BulkResult?>(null) }
    val kind = if (files) "files" else "commodities"
    val list = rememberPaged(api, files, reload = request, key = Record::id) { page ->
        // parity-ops: GET /g/{groupSlug}/trash/commodities, GET /g/{groupSlug}/trash/files
        val body = api.call("g", group.slug, "trash", kind, query = mapOf("page" to page.toString(), "per_page" to "$RECORD_PAGE"))
        Page(body.rows().map(Record::of), page < (body.optJSONObject("meta")?.optInt("total_pages") ?: 0))
    }
    fun change(ids: Collection<String>, action: String) {
        var result = BulkResult(emptyList(), emptyList())
        mutation.run({
            step = null
            picked = emptySet()
            request++
            restored()
            if (result.failed.isNotEmpty()) refused = result
            else scope.launch {
                message.showSnackbar(resources.getString(when {
                    action == "purge" -> R.string.deleted
                    files -> R.string.file_restored
                    else -> R.string.item_restored
                }))
            }
        // parity-ops: POST /g/{groupSlug}/trash/commodities/restore, POST /g/{groupSlug}/trash/commodities/purge,
        //             POST /g/{groupSlug}/trash/files/restore, POST /g/{groupSlug}/trash/files/purge
        }) { result = api.bulk(kind, ids, JSONObject(), "g", group.slug, "trash", kind, action) }
    }
    BackHandler(enabled = picked.isNotEmpty()) { picked = emptySet() }
    AppScreen({
        ScreenTitle(if (picked.isEmpty()) stringResource(R.string.trash) else pluralStringResource(R.plurals.selected_count, picked.size, picked.size))
    }, back = { if (picked.isEmpty()) back() else picked = emptySet() }, close = picked.isNotEmpty(), actions = {
        if (picked.isNotEmpty()) {
            IconButton({ change(picked, "restore") }, enabled = !mutation.busy) {
                GlyphIcon(Glyph.Restore, description = stringResource(R.string.restore_item))
            }
            if (group.canManagePlaces) IconButton({ step = TrashStep.Purge }, enabled = !mutation.busy) {
                GlyphIcon(Glyph.Delete, description = stringResource(R.string.delete_forever))
            }
        } else if (group.canManagePlaces && list.rows.orEmpty().isNotEmpty()) TextButton({ step = TrashStep.Empty }) {
            Text(stringResource(R.string.empty_trash))
        }
    }) { padding ->
        LazyColumn(Modifier.fillMaxSize(), contentPadding = padding) {
            item(key = "kinds") {
                Row(Modifier.padding(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    FilterChip(!files, { files = false }, { Text(stringResource(R.string.items)) }, enabled = !mutation.busy)
                    FilterChip(files, { files = true }, { Text(stringResource(R.string.files)) }, enabled = !mutation.busy)
                }
                if (step == null) Box(Modifier.padding(horizontal = 16.dp)) { ErrorText(mutation.failure) }
            }
            paged(list, Record::id, { EmptyInventory(Glyph.Delete, stringResource(R.string.trash_empty)) }) { row ->
                val on = row.id in picked
                val until = row.values.optJSONObject("meta")?.text("expires_at").orEmpty()
                fun toggle() { picked = if (on) picked - row.id else picked + row.id }
                ListItem(
                    headlineContent = { Text(row.text("name").ifBlank { row.text("title").ifBlank { row.text("path") } }) },
                    supportingContent = if (until.isBlank()) null else {
                        { Text(stringResource(R.string.kept_until, trackingDate(until))) }
                    },
                    leadingContent = {
                        Box {
                            GlyphTile(if (files && row.text("mime_type").startsWith("image/")) Glyph.Photo else if (files) Glyph.Document else itemGlyph(row.text("type")))
                            if (picked.isNotEmpty()) PickMark(on, Modifier.align(Alignment.BottomEnd).offset(4.dp, 4.dp))
                        }
                    },
                    trailingContent = if (picked.isNotEmpty()) null else {
                        { TextButton({ change(listOf(row.id), "restore") }, enabled = !mutation.busy) { Text(stringResource(R.string.restore_item)) } }
                    },
                    colors = ListItemDefaults.colors(containerColor = if (on) MaterialTheme.colorScheme.secondaryContainer
                        else MaterialTheme.colorScheme.surface),
                    modifier = Modifier.combinedClickable(onLongClickLabel = stringResource(R.string.select), onLongClick = ::toggle,
                        onClickLabel = stringResource(R.string.select), enabled = !mutation.busy, onClick = ::toggle),
                )
            }
        }
    }
    when (step) {
        TrashStep.Purge -> ConfirmInventoryAction(R.string.delete_forever, stringResource(R.string.delete_forever_confirmation, picked.size),
            mutation.busy, mutation.failure, { mutation.reset(); step = null }) { change(picked, "purge") }
        TrashStep.Empty -> ConfirmInventoryAction(R.string.empty_trash, stringResource(R.string.empty_trash_confirmation),
            mutation.busy, mutation.failure, { mutation.reset(); step = null }) {
            mutation.run({ step = null; request++; restored() }) { api.remove("g", group.slug, "trash") }
        }
        null -> Unit
    }
    refused?.let { BulkFailures(it) { refused = null } }
}
