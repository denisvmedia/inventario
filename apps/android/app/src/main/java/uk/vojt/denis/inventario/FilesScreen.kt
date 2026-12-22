package uk.vojt.denis.inventario

import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch
import org.json.JSONObject
import java.util.UUID

private enum class FileStep { Menu, Edit, Trash, Scan, Link }
private enum class FilesStep { Tags, Trash }

@Composable
internal fun FilesScreen(
    active: Active, group: Group, api: InventoryApi, photos: Photos, reload: Int, refresh: () -> Unit, message: SnackbarHostState,
    view: (List<Attachment>, Int) -> Unit, openBatch: (String) -> Unit,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val haptics = LocalHapticFeedback.current
    var search by rememberSaveable { mutableStateOf("") }
    var type by rememberSaveable { mutableStateOf("") }
    var uploading by remember { mutableStateOf(false) }
    var chosen by remember { mutableStateOf<Attachment?>(null) }
    var step by remember { mutableStateOf(FileStep.Menu) }
    val list = rememberPaged(api, type, search, reload = reload, wait = if (search.isBlank()) 0 else 250) { page ->
        api.groupFiles(group.slug, search, type, page)
    }
    var picked by rememberSaveable(stateSaver = SetSaver) { mutableStateOf(emptySet()) }
    var several by rememberSaveable { mutableStateOf<FilesStep?>(null) }
    var refused by remember { mutableStateOf<BulkResult?>(null) }
    var tags by remember { mutableStateOf<List<Record>>(emptyList()) }
    LaunchedEffect(api, reload) { attempt({}) { tags = api.tags(group.slug, "file") } }
    val picking = picked.isNotEmpty()
    BackHandler(enabled = search.isNotEmpty() && !picking) { search = "" }
    BackHandler(enabled = picking) { picked = emptySet() }
    val document = rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { uris ->
        if (uris.isNotEmpty()) scope.launch {
            uploading = true
            try {
                attempt({ code -> scope.launch { message.showSnackbar(context.getString(code.message())) } }) {
                    uris.forEach { uri ->
                        val file = stageFile(context, active.scope, uri)
                        try { active.connection.upload(group.slug, file.file, file.title, file.mime) } finally { file.file.delete() }
                    }
                    scope.launch { message.showSnackbar(context.getString(R.string.file_uploaded)) }
                }
            } finally {
                uploading = false
                refresh()
            }
        }
    }
    fun toggle(file: Attachment) { picked = if (file.id in picked) picked - file.id else picked + file.id }
    fun hold(file: Attachment) {
        haptics.performHapticFeedback(HapticFeedbackType.LongPress)
        toggle(file)
    }
    AppScreen(
        title = {
            if (picking) ScreenTitle(pluralStringResource(R.plurals.selected_count, picked.size, picked.size))
            else SearchPill(search, { search = it }, stringResource(R.string.search_files))
        },
        back = if (picking) { { picked = emptySet() } } else null, close = picking, hidesOnScroll = !picking,
        actions = {
            if (picking) {
                IconButton({ several = FilesStep.Tags }) { GlyphIcon(Glyph.Tag, description = stringResource(R.string.change_tags)) }
                IconButton({ several = FilesStep.Trash }) { GlyphIcon(Glyph.Delete, description = stringResource(R.string.move_to_trash)) }
                IconButton({ picked = list.rows.orEmpty().map(Attachment::id).toSet() }) {
                    GlyphIcon(Glyph.Select, description = stringResource(R.string.select_all))
                }
            }
        },
        fab = {
            if (group.canWrite && !picking) ExtendedFloatingActionButton(
                onClick = { if (!uploading) document.launch(arrayOf("*/*")) }, text = { Text(stringResource(R.string.upload_file)) },
                icon = { if (uploading) CircularProgressIndicator(Modifier.size(24.dp), strokeWidth = 3.dp)
                    else GlyphIcon(Glyph.Add, description = stringResource(R.string.upload_file)) },
            )
        },
    ) { padding ->
        val chips: @Composable (androidx.compose.ui.unit.Dp) -> Unit = { edge ->
            LazyRow(contentPadding = PaddingValues(horizontal = edge), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                items(listOf("" to R.string.all_files, "image" to R.string.photo_files, "document" to R.string.document_files),
                    key = { it.first }) { (key, label) ->
                    FilterChip(type == key, { type = key }, { Text(stringResource(label)) })
                }
            }
        }
        val rows = list.rows.orEmpty()
        Refreshable(list.pulled, { list.pulled = true; refresh() }, padding.calculateTopPadding()) {
            if (type == "image" && rows.isNotEmpty()) LazyVerticalGrid(
                GridCells.Adaptive(108.dp), Modifier.fillMaxSize(), horizontalArrangement = Arrangement.spacedBy(3.dp),
                verticalArrangement = Arrangement.spacedBy(3.dp),
                contentPadding = PaddingValues(top = padding.calculateTopPadding(), bottom = padding.calculateBottomPadding() + 88.dp),
            ) {
                item(key = "filters", span = { GridItemSpan(maxLineSpan) }) { chips(16.dp) }
                itemsIndexed(rows, key = { _, file -> file.id }) { index, file ->
                    val photo = photos.rememberPreview(file, CoverSize.Tile)
                    Box(
                        Modifier.aspectRatio(1f).background(MaterialTheme.colorScheme.surfaceContainer).testTag("file-tile")
                            .combinedClickable(onLongClick = if (group.canWrite) { { hold(file) } } else null,
                                onClickLabel = stringResource(R.string.open_photo)) { if (picking) toggle(file) else view(rows, index) },
                        contentAlignment = Alignment.Center,
                    ) {
                        if (photo != null) Image(photo.asImageBitmap(), file.title, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
                        else GlyphIcon(Glyph.Photo, description = file.title, tint = MaterialTheme.colorScheme.onSurfaceVariant)
                        if (picking) PickMark(file.id in picked, Modifier.align(Alignment.TopEnd).padding(6.dp))
                    }
                }
                if (list.more || list.failure != null) item(key = "more", span = { GridItemSpan(maxLineSpan) }) {
                    if (list.failure == null) LaunchedEffect(rows.size) { list.page++ }
                    LoadMoreRow(list.failure, list::retry)
                }
            } else LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(
                top = padding.calculateTopPadding(), bottom = padding.calculateBottomPadding() + 88.dp)) {
                item(key = "filters") { chips(16.dp) }
                paged(list, Attachment::id, { EmptyInventory(Glyph.Documents, stringResource(R.string.no_group_files)) }) { file ->
                    AttachmentRow(file, photos, hold = if (group.canWrite) { { hold(file) } } else null,
                        picked = if (picking) file.id in picked else null, menu = if (group.canWrite && !picking) { {
                        IconButton(onClick = { step = FileStep.Menu; chosen = file }) {
                            GlyphIcon(Glyph.More, description = stringResource(R.string.attachment_actions))
                        }
                    } } else null) { if (picking) toggle(file) else view(rows, rows.indexOf(file)) }
                }
            }
        }
    }
    chosen?.let { file -> FileActions(file, step, { step = it }, group, api, tags, message, { chosen = null }, attach = { item ->
        chosen = null
        scope.launch {
            var text = R.string.changes_saved
            attempt({ text = it.message() }) {
                api.attach(group.slug, file.id, item.id, file.isPhoto)
                refresh()
            }
            message.showSnackbar(context.getString(text))
        }
    }, finish = { text ->
        chosen = null
        refresh()
        scope.launch { message.showSnackbar(context.getString(text)) }
    }, openBatch) }
    several?.let { current ->
        val mutation = rememberMutation()
        fun change(fields: JSONObject, action: String) {
            var result = BulkResult(emptyList(), emptyList())
            mutation.run({
                several = null
                picked = emptySet()
                refresh()
                if (result.failed.isNotEmpty()) refused = result
                else scope.launch { message.showSnackbar(context.getString(if (action == "bulk-delete") R.string.moved_to_trash else R.string.changes_saved)) }
            }) { result = api.bulk("files", picked, fields, "g", group.slug, "files", action) }
        }
        val count = pluralStringResource(R.plurals.file_count, picked.size, picked.size)
        when (current) {
            FilesStep.Tags -> TagSheet(count, tags, emptyList(), mutation, { several = null }, removable = true) { add, remove ->
                change(obj("patch" to obj("tags" to obj("add" to add.toJson(), "remove" to remove.toJson()))), "bulk-update")
            }
            FilesStep.Trash -> ConfirmInventoryAction(R.string.move_to_trash, stringResource(R.string.trash_items_confirmation, count) +
                (if (list.rows.orEmpty().any { it.id in picked && it.isBackup }) " " + stringResource(R.string.trash_with_backups) else ""),
                mutation.busy, mutation.failure, { several = null }) { change(JSONObject(), "bulk-delete") }
        }
    }
    refused?.let { BulkFailures(it) { refused = null } }
}

internal val SetSaver = androidx.compose.runtime.saveable.listSaver<Set<String>, String>({ it.toList() }, { it.toSet() })

@Composable
private fun FileActions(
    file: Attachment, step: FileStep, go: (FileStep) -> Unit, group: Group, api: InventoryApi, tags: List<Record>, message: SnackbarHostState,
    close: () -> Unit, attach: (Item) -> Unit, finish: (Int) -> Unit, openBatch: (String) -> Unit,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val mutation = rememberMutation()
    // One key per opened menu, so a repeated tap does not start a second scan.
    val scanKey = rememberSaveable(file.id) { UUID.randomUUID().toString() }
    when (step) {
        FileStep.Menu -> AppSheet(close, file.title) {
            if (!group.canWrite) return@AppSheet
            if (file.mime in batchTypes) SheetAction(Glyph.Sparkle, stringResource(R.string.scan_file_for_items),
                stringResource(R.string.scan_file_hint)) { go(FileStep.Scan) }
            SheetAction(Glyph.Edit, stringResource(R.string.edit_file), stringResource(R.string.edit_file_hint)) { go(FileStep.Edit) }
            if (!file.isBackup) SheetAction(Glyph.Link, stringResource(R.string.add_to_item)) { go(FileStep.Link) }
            SheetAction(Glyph.Delete, stringResource(if (file.isBackup) R.string.delete_forever else R.string.move_to_trash), danger = true) {
                go(FileStep.Trash)
            }
        }
        FileStep.Trash -> ConfirmInventoryAction(
            if (file.isBackup) R.string.delete_forever else R.string.move_to_trash,
            stringResource(if (file.isBackup) R.string.delete_backup_file_confirmation else R.string.trash_file_confirmation, file.title),
            mutation.busy, mutation.failure, close = close, confirm = {
                mutation.run({ finish(if (file.isBackup) R.string.deleted else R.string.moved_to_trash) }) { api.trashFile(group.slug, file.id) }
            },
        )
        FileStep.Link -> ItemPickSheet(api, group.slug, close, optional = false) { item ->
            if (item != null) attach(item)
        }
        FileStep.Edit -> EditFileSheet(file, group, api, tags, mutation, close) { finish(R.string.changes_saved) }
        FileStep.Scan -> AlertDialog(
            onDismissRequest = { if (!mutation.busy) close() },
            icon = { GlyphIcon(Glyph.Sparkle) },
            title = { Text(stringResource(R.string.scan_file_for_items)) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(stringResource(R.string.scan_file_confirmation, file.title))
                    ErrorText(mutation.failure)
                    if (mutation.busy) LinearProgressIndicator(Modifier.fillMaxWidth())
                }
            },
            confirmButton = {
                TextButton(enabled = !mutation.busy, onClick = {
                    var batch = ""
                    mutation.run({ close(); openBatch(batch) }) { batch = api.startBatch(group.slug, listOf(file.id), scanKey) }
                }) { Text(stringResource(R.string.scan)) }
            },
            dismissButton = { TextButton(enabled = !mutation.busy, onClick = close) { Text(stringResource(R.string.cancel)) } },
        )
    }
}

/** The title, the description and the tags of a file. */
@Composable
private fun EditFileSheet(
    file: Attachment, group: Group, api: InventoryApi, known: List<Record>, mutation: Mutation, close: () -> Unit, done: () -> Unit,
) {
    val stored by produceState<Record?>(null, file.id) { attempt({}) { value = Record.of(api.call("g", group.slug, "files", file.id)) } }
    var tagging by rememberSaveable { mutableStateOf(false) }
    var tags by rememberSaveable { mutableStateOf<List<String>?>(null) }
    var title by rememberSaveable { mutableStateOf(file.title) }
    var description by rememberSaveable { mutableStateOf<String?>(null) }
    val current = stored
    val shownTags = tags ?: current?.list("tags").orEmpty()
    if (tagging) {
        TagSheet(null, known, shownTags, rememberMutation(), { tagging = false }) { chosen, _ -> tags = chosen; tagging = false }
        return
    }
    val enabled = current != null && !mutation.busy
    AppSheet({ if (!mutation.busy) close() }, stringResource(R.string.edit_file)) {
        SheetForm(mutation.failure, actions = {
            Button({
                mutation.run(done) { api.editFile(group.slug, file.id, title, description ?: current!!.text("description"), shownTags) }
            }, Modifier.weight(1f), enabled = enabled && title.isNotBlank()) {
                Text(stringResource(if (mutation.busy) R.string.saving else R.string.save))
            }
        }) {
            OutlinedTextField(title, { title = it.takeRunes(255) }, Modifier.fillMaxWidth(), enabled = enabled, singleLine = true,
                label = { Text(stringResource(R.string.file_title)) }, shape = MaterialTheme.shapes.medium)
            OutlinedTextField(description ?: current?.text("description").orEmpty(), { description = it.takeRunes(1000) }, Modifier.fillMaxWidth(),
                enabled = enabled, minLines = 2, label = { Text(stringResource(R.string.description)) }, shape = MaterialTheme.shapes.medium)
            PickField(shownTags.joinToString(", ") { slug -> known.firstOrNull { it.text("slug") == slug }?.text("label") ?: slug },
                stringResource(R.string.web_tags), Glyph.Tag, enabled) { tagging = true }
        }
    }
}
