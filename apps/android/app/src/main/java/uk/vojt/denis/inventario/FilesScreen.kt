package uk.vojt.denis.inventario

import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.SavedStateHandle
import java.util.UUID
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.launch
import org.json.JSONObject

internal val fileCategories = listOf("images" to R.string.photo_files, "documents" to R.string.document_files, "other" to R.string.other_kind)
internal enum class FileStep { Menu, Edit, Trash, Scan, Link, Unlink }
private enum class FilesStep { Tags, Trash }

@Composable
internal fun FilesScreen(
    active: Active, group: Group, api: InventoryApi, photos: Photos, uploads: List<Upload>, reload: Int, refresh: () -> Unit, message: SnackbarHostState,
    openOwner: (AttachmentLink) -> Unit, view: (List<Attachment>, Int) -> Unit, openBatch: (String) -> Unit,
) {
    val context = LocalContext.current
    val resources = LocalResources.current
    val scope = rememberCoroutineScope()
    val shape = rememberListShape("files-grid", usual = true)
    var search by rememberSaveable { mutableStateOf("") }
    var category by rememberSaveable { mutableStateOf("") }
    var tagged by rememberSaveable(stateSaver = SetSaver) { mutableStateOf(emptySet()) }
    var tagging by rememberSaveable { mutableStateOf(false) }
    var chosen by remember { mutableStateOf<Attachment?>(null) }
    var step by remember { mutableStateOf(FileStep.Menu) }
    val list = rememberPaged(api, category, tagged, search, reload = reload, key = Attachment::id, wait = if (search.isBlank()) 0 else 250) { page ->
        api.groupFiles(group.slug, search, category, page, tags = tagged)
    }
    var picked by rememberSaveable(stateSaver = SetSaver) { mutableStateOf(emptySet()) }
    var several by rememberSaveable { mutableStateOf<FilesStep?>(null) }
    var refused by remember { mutableStateOf<BulkResult?>(null) }
    var tags by remember { mutableStateOf<List<Record>>(emptyList()) }
    LaunchedEffect(api, reload) { attempt({}) { tags = api.tags(group.slug, "file") } }
    var choosing by rememberSaveable { mutableStateOf(false) }
    val picking = choosing || picked.isNotEmpty()
    fun stop() { choosing = false; picked = emptySet() }
    val narrowed = search.isNotEmpty() || category.isNotEmpty() || tagged.isNotEmpty()
    BackHandler(enabled = narrowed && !picking) { if (search.isNotEmpty()) search = "" else { category = ""; tagged = emptySet() } }
    BackHandler(enabled = picking) { stop() }
    val document = rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { uris ->
        context.uploads.take(context, UploadTarget(active.mediaKey(), group.slug), uris, asPhoto = false) { failure ->
            scope.launch { message.showSnackbar(resources.getString(failure.message())) }
        }
    }
    fun toggle(file: Attachment) { picked = if (file.id in picked) picked - file.id else picked + file.id }
    // Chosen filters stay in sight while the files scroll below them.
    val pinned = !picking && (category.isNotEmpty() || tagged.isNotEmpty())
    val filterRow = rememberScrollState()
    val grid = rememberLazyGridState()
    ShowNewUploads(uploads, grid)
    // What was found starts at the top, also when the search began in the middle of the list.
    LaunchedEffect(grid) { snapshotFlow { Triple(search, category, tagged) }.drop(1).collect { grid.requestScrollToItem(0) } }
    val filters: @Composable (androidx.compose.ui.unit.Dp) -> Unit = { edge ->
        Row(Modifier.horizontalScroll(filterRow).padding(horizontal = edge), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            if (tags.isNotEmpty() || tagged.isNotEmpty()) {
                val only = tagged.singleOrNull()
                FilterChip(tagged.isNotEmpty(), { tagging = true }, {
                    Text(when {
                        only != null -> tags.firstOrNull { it.text("slug") == only }?.text("label") ?: only
                        tagged.isEmpty() -> stringResource(R.string.web_tags)
                        else -> stringResource(R.string.tags_chosen, tagged.size)
                    })
                }, leadingIcon = { GlyphIcon(Glyph.Tag, Modifier.size(18.dp)) }, trailingIcon = { GlyphIcon(Glyph.Down, Modifier.size(18.dp)) })
            }
            (listOf("" to R.string.all_files) + fileCategories).forEach { (key, label) ->
                FilterChip(category == key, { category = key; picked = emptySet() }, { Text(stringResource(label)) })
            }
        }
    }
    AppScreen(
        title = {
            if (picking) ScreenTitle(pluralStringResource(R.plurals.selected_count, picked.size, picked.size))
            else SearchPill(search, { search = it }, stringResource(R.string.search_files), gap = 0.dp) { AccountButton() }
        },
        back = if (picking) ::stop else null, close = picking, hidesOnScroll = false, atTop = { !grid.canScrollBackward },
        below = { if (pinned) Box(Modifier.padding(bottom = 4.dp)) { filters(16.dp) } },
        actions = {
            if (picking) {
                IconButton({ several = FilesStep.Tags }) { GlyphIcon(Glyph.Tag, description = stringResource(R.string.change_tags)) }
                IconButton({ several = FilesStep.Trash }) { GlyphIcon(Glyph.Delete, description = stringResource(R.string.move_to_trash)) }
                IconButton({ picked = list.rows.orEmpty().map(Attachment::id).toSet() }) {
                    GlyphIcon(Glyph.Select, description = stringResource(R.string.select_all))
                }
            } else ListMenu(shape, if (group.canWrite && !list.rows.isNullOrEmpty()) { { choosing = true } } else null)
        },
        fab = {
            if (group.canWrite && !picking) ExtendedFloatingActionButton(
                onClick = { document.launch(arrayOf("*/*")) }, text = { Text(stringResource(R.string.upload_file)) },
                icon = { GlyphIcon(Glyph.Add, description = stringResource(R.string.upload_file)) },
            )
        },
    ) { padding ->
        val chips: @Composable (androidx.compose.ui.unit.Dp) -> Unit = { edge ->
            Column {
                UploadsRow(uploads, context.uploads)
                if (!pinned) filters(edge)
            }
        }
        val rows = list.rows.orEmpty()
        Refreshable(list.pulled, { list.pulled = true; refresh() }, padding.calculateTopPadding()) {
            val actions = { file: Attachment -> step = FileStep.Menu; chosen = file }
            // Only a file that is attached has something in its menu for a person who cannot change it.
            fun menu(file: Attachment): (() -> Unit)? = if (!picking && (group.canWrite || file.owners.isNotEmpty())) { { actions(file) } } else null
            fun owner(file: Attachment): (() -> Unit)? = file.owners.takeIf { it.isNotEmpty() && !picking }?.let { owners ->
                { if (owners.size == 1) openOwner(owners.single()) else actions(file) }
            }
            fun hold(file: Attachment): (() -> Unit)? = if (group.canWrite) { { toggle(file) } } else null
            fun mark(file: Attachment) = if (picking) file.id in picked else null
            fun open(file: Attachment) = if (picking) toggle(file) else view(rows, rows.indexOf(file))
            val nothing: @Composable () -> Unit = {
                EmptyInventory(Glyph.Documents, stringResource(if (narrowed) R.string.no_group_files else R.string.no_files))
            }
            if (shape.tiles) LazyVerticalGrid(
                PhotoColumns, Modifier.fillMaxSize(), grid, horizontalArrangement = Arrangement.spacedBy(CardGap), verticalArrangement = Arrangement.spacedBy(CardGap),
                contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = padding.calculateTopPadding(), bottom = padding.calculateBottomPadding() + 88.dp),
            ) {
                item(key = "filters", span = FullRow) { chips(0.dp) }
                paged(list, Attachment::id, nothing) { FileTile(it, photos, mark(it), hold(it), owner(it), menu(it)) { open(it) } }
            } else LazyVerticalGrid(RowColumns, Modifier.fillMaxSize(), grid, contentPadding = padding.withButton()) {
                item(key = "filters", span = FullRow) { chips(16.dp) }
                paged(list, Attachment::id, nothing) { file ->
                    AttachmentRow(file, photos, hold(file), mark(file), owner = owner(file), menu = menu(file)?.let { show -> {
                        IconButton(onClick = show) { GlyphIcon(Glyph.More, description = stringResource(R.string.attachment_actions)) }
                    } }) { open(file) }
                }
            }
        }
    }
    if (tagging) AppSheet({ tagging = false }, stringResource(R.string.web_tags), busy = false) {
        Column(Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState()).padding(bottom = 16.dp)) {
            ToggleGroup(R.string.show_only, tags.map { it.text("slug") to it.text("label") }, tagged.toList()) {
                tagged = it.toSet()
                picked = emptySet()
            }
            if (tagged.isNotEmpty()) TextButton({ tagged = emptySet(); tagging = false }, Modifier.padding(horizontal = 12.dp)) {
                Text(stringResource(R.string.reset_filters))
            }
        }
    }
    chosen?.let { file -> FileActions(file, step, { step = it }, group, api, tags, message, { chosen = null }, openOwner, attach = { item ->
        chosen = null
        scope.launch {
            var text = R.string.changes_saved
            attempt({ text = it.message() }) {
                api.attach(group.slug, file.id, item.id, file.isPicture)
                refresh()
            }
            message.showSnackbar(resources.getString(text))
        }
    }, finish = { text ->
        chosen = null
        refresh()
        scope.launch { message.showSnackbar(resources.getString(text)) }
    }, openBatch) }
    several?.let { current ->
        val mutation = rememberMutation()
        fun change(fields: JSONObject, action: String) {
            var result = BulkResult(emptyList(), emptyList())
            mutation.run({
                several = null
                stop()
                refresh()
                if (result.failed.isNotEmpty()) refused = result
                else scope.launch { message.showSnackbar(resources.getString(if (action == "bulk-delete") R.string.moved_to_trash else R.string.changes_saved)) }
            // parity-ops: POST /g/{groupSlug}/files/bulk-update, POST /g/{groupSlug}/files/bulk-delete
            }) { result = api.bulk("files", picked, fields, "g", group.slug, "files", action) }
        }
        val count = pluralStringResource(R.plurals.file_count, picked.size, picked.size)
        when (current) {
            FilesStep.Tags -> TagSheet(count, tags, emptyList(), mutation, { several = null }, removable = true) { add, remove ->
                change(obj("patch" to obj("tags" to obj("add" to add.toJson(), "remove" to remove.toJson()))), "bulk-update")
            }
            FilesStep.Trash -> ConfirmInventoryAction(R.string.move_to_trash, stringResource(R.string.trash_items_confirmation, count) +
                (if (picked.any { id -> list.rows.orEmpty().firstOrNull { it.id == id }?.isBackup != false }) " " + stringResource(R.string.trash_with_backups) else ""),
                mutation.busy, mutation.failure, { several = null }) { change(JSONObject(), "bulk-delete") }
        }
    }
    refused?.let { BulkFailures(it) { refused = null } }
}

/** Saves an empty set as such. A list saver leaves it out, and a state in a [SavedStateHandle] would come back as null. */
internal val SetSaver = Saver<Set<String>, ArrayList<String>>({ ArrayList(it) }, { it.toSet() })

@Composable
internal fun FileActions(
    file: Attachment, step: FileStep, go: (FileStep) -> Unit, group: Group, api: InventoryApi, tags: List<Record>, message: SnackbarHostState,
    close: () -> Unit, openOwner: (AttachmentLink) -> Unit, attach: (Item) -> Unit, finish: (Int) -> Unit, openBatch: (String) -> Unit,
    here: AttachmentLink? = null,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val mutation = rememberMutation()
    // One key per opened menu, so a repeated tap does not start a second scan.
    val scanKey = rememberSaveable(file.id) { UUID.randomUUID().toString() }
    when (step) {
        FileStep.Menu -> AppSheet(close, file.title, busy = false) {
            file.owners.filter { it.id != here?.id }.forEach { owner ->
                SheetAction(owner.glyph, stringResource(R.string.open_named, owner.name)) { close(); openOwner(owner) }
            }
            if (!group.canWrite) return@AppSheet
            if (file.mime in batchTypes) SheetAction(Glyph.Sparkle, stringResource(R.string.scan_file_for_items),
                stringResource(R.string.scan_file_hint)) { go(FileStep.Scan) }
            SheetAction(Glyph.Edit, stringResource(R.string.edit_file), stringResource(R.string.edit_file_hint)) { go(FileStep.Edit) }
            if (!file.isBackup) SheetAction(Glyph.Link, stringResource(R.string.add_to_item)) { go(FileStep.Link) }
            if (here != null) SheetAction(Glyph.Unlink, stringResource(R.string.unlink_file)) { go(FileStep.Unlink) }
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
        FileStep.Unlink -> ConfirmInventoryAction(R.string.unlink_file, stringResource(R.string.unlink_place_file_confirmation), mutation.busy, mutation.failure,
            close = close, confirm = { mutation.run({ finish(R.string.changes_saved) }) { here?.let { api.unlinkFile(group.slug, file.id, it.id) } } })
        FileStep.Link -> ItemPickSheet(api, group.slug, close, optional = false) { item ->
            if (item != null) attach(item)
        }
        FileStep.Edit -> EditFileSheet(file, group, api, tags, mutation, close) { whole -> finish(if (whole) R.string.changes_saved else R.string.category_not_saved) }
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
    file: Attachment, group: Group, api: InventoryApi, known: List<Record>, mutation: Mutation, close: () -> Unit, done: (whole: Boolean) -> Unit,
) {
    val stored by produceState<Record?>(null, file.id) { attempt({}) { value = Record.of(api.call("g", group.slug, "files", file.id)) } }
    var tagging by rememberSaveable { mutableStateOf(false) }
    var tags by rememberSaveable { mutableStateOf<List<String>?>(null) }
    var title by rememberSaveable { mutableStateOf(file.title) }
    var description by rememberSaveable { mutableStateOf<String?>(null) }
    var category by rememberSaveable { mutableStateOf(file.category) }
    val current = stored
    val shownTags = tags ?: current?.list("tags").orEmpty()
    if (tagging) {
        TagSheet(null, known, shownTags, rememberMutation(), { tagging = false }) { chosen, _ -> tags = chosen; tagging = false }
        return
    }
    val enabled = current != null && !mutation.busy
    AppSheet(close, stringResource(R.string.edit_file), mutation.busy) {
        SheetForm(mutation.failure, actions = {
            Button({
                var whole = true
                mutation.run({ done(whole) }) {
                    whole = api.editFile(group.slug, file.id, title, description ?: current!!.text("description"), shownTags, category)
                }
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
            Text(stringResource(R.string.file_category), style = MaterialTheme.typography.labelLarge)
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                fileCategories.forEach { (key, label) ->
                    FilterChip(category == key, { category = key }, { Text(stringResource(label)) }, enabled = enabled)
                }
            }
        }
    }
}
