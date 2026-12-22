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
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch
import java.util.UUID

private enum class FileStep { Menu, Rename, Trash, Scan }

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
    BackHandler(enabled = search.isNotEmpty()) { search = "" }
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
    fun hold(file: Attachment) {
        haptics.performHapticFeedback(HapticFeedbackType.LongPress)
        step = FileStep.Menu
        chosen = file
    }
    AppScreen(
        title = { SearchPill(search, { search = it }, stringResource(R.string.search_files)) },
        fab = {
            if (group.canWrite) ExtendedFloatingActionButton(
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
                            .combinedClickable(onLongClick = { hold(file) }, onClickLabel = stringResource(R.string.open_photo)) { view(rows, index) },
                        contentAlignment = Alignment.Center,
                    ) {
                        if (photo != null) Image(photo.asImageBitmap(), file.title, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
                        else GlyphIcon(Glyph.Photo, description = file.title, tint = MaterialTheme.colorScheme.onSurfaceVariant)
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
                    AttachmentRow(file, photos, menu = if (group.canWrite) { {
                        IconButton(onClick = { step = FileStep.Menu; chosen = file }) {
                            GlyphIcon(Glyph.More, description = stringResource(R.string.attachment_actions))
                        }
                    } } else null) { view(rows, rows.indexOf(file)) }
                }
            }
        }
    }
    chosen?.let { file -> FileActions(file, step, { step = it }, group, api, { chosen = null }, refresh, openBatch) }
}

@Composable
private fun FileActions(
    file: Attachment, step: FileStep, go: (FileStep) -> Unit, group: Group, api: InventoryApi, close: () -> Unit,
    refresh: () -> Unit, openBatch: (String) -> Unit,
) {
    val mutation = rememberMutation()
    var title by rememberSaveable(file.id) { mutableStateOf(file.title) }
    // One key per opened menu, so a repeated tap does not start a second scan.
    val scanKey = rememberSaveable(file.id) { UUID.randomUUID().toString() }
    fun finish() { close(); refresh() }
    when (step) {
        FileStep.Menu -> AppSheet(close, file.title) {
            if (!group.canWrite) return@AppSheet
            if (file.mime in batchTypes) SheetAction(Glyph.Sparkle, stringResource(R.string.scan_file_for_items),
                stringResource(R.string.scan_file_hint)) { go(FileStep.Scan) }
            SheetAction(Glyph.Rename, stringResource(R.string.rename_file)) { go(FileStep.Rename) }
            SheetAction(Glyph.Delete, stringResource(R.string.move_to_trash), danger = true) { go(FileStep.Trash) }
        }
        FileStep.Trash -> ConfirmInventoryAction(
            R.string.move_to_trash, stringResource(R.string.trash_file_confirmation, file.title), mutation.busy, mutation.failure,
            close = close, confirm = { mutation.run(::finish) { api.trashFile(group.slug, file.id) } },
        )
        FileStep.Rename -> AppSheet(close, stringResource(R.string.rename_file)) {
            SheetForm {
                OutlinedTextField(title, { title = it.takeRunes(255) }, modifier = Modifier.fillMaxWidth(), enabled = !mutation.busy,
                    singleLine = true, label = { Text(stringResource(R.string.file_title)) })
                ErrorText(mutation.failure)
                Button(enabled = !mutation.busy && title.isNotBlank(), modifier = Modifier.fillMaxWidth(),
                    onClick = { mutation.run(::finish) { api.renameFile(group.slug, file.id, title) } }) {
                    Text(stringResource(if (mutation.busy) R.string.saving else R.string.save))
                }
            }
        }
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
