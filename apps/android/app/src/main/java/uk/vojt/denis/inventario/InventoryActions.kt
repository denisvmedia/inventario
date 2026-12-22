package uk.vojt.denis.inventario

import android.app.Activity
import androidx.annotation.StringRes
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.core.view.WindowCompat
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

/** One change at a time, with the state its dialog shows. */
internal class Mutation(private val scope: CoroutineScope) {
    var busy by mutableStateOf(false)
        private set
    var failure by mutableStateOf<Failure?>(null)
        private set

    fun reset() { failure = null }

    fun run(done: () -> Unit, action: suspend () -> Unit) {
        if (busy) return
        failure = null
        busy = true
        scope.launch {
            try {
                attempt({ failure = it }) {
                    action()
                    done()
                }
            } finally { busy = false }
        }
    }
}

@Composable
internal fun rememberMutation(): Mutation {
    val scope = rememberCoroutineScope()
    return remember { Mutation(scope) }
}

/** White system icons while a picture is behind the status bar. */
@Composable
internal fun LightStatusBarIcons(onPicture: Boolean) {
    val window = (LocalView.current.context as? Activity)?.window ?: return
    val view = LocalView.current
    val dark = isSystemInDarkTheme()
    DisposableEffect(onPicture, dark) {
        val bars = WindowCompat.getInsetsController(window, view)
        bars.isAppearanceLightStatusBars = !dark && !onPicture
        onDispose { bars.isAppearanceLightStatusBars = !dark }
    }
}

@Composable
internal fun ConfirmInventoryAction(
    @StringRes label: Int, description: String, busy: Boolean, failure: Failure?,
    close: () -> Unit, confirm: () -> Unit,
) {
    AlertDialog(
        onDismissRequest = { if (!busy) close() },
        title = { Text(stringResource(label)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(description)
                ErrorText(failure)
                if (busy) LinearProgressIndicator(Modifier.fillMaxWidth())
            }
        },
        confirmButton = {
            TextButton(enabled = !busy, onClick = confirm,
                colors = ButtonDefaults.textButtonColors(contentColor = MaterialTheme.colorScheme.error)) {
                Text(stringResource(label))
            }
        },
        dismissButton = { TextButton(enabled = !busy, onClick = close) { Text(stringResource(R.string.cancel)) } },
    )
}

@Composable
internal fun LinkDocumentSheet(busy: Boolean, failure: Failure?, close: () -> Unit, save: (String, String) -> Unit) {
    var title by rememberSaveable { mutableStateOf("") }
    var url by rememberSaveable { mutableStateOf("") }
    val valid = url.trim().toHttpUrlOrNull() != null
    AppSheet({ if (!busy) close() }, stringResource(R.string.link_document)) {
        SheetForm {
            OutlinedTextField(
                url, { url = it.takeRunes(2048) }, enabled = !busy, singleLine = true,
                modifier = Modifier.fillMaxWidth(), label = { Text(stringResource(R.string.document_url)) },
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri),
            )
            OutlinedTextField(
                title, { title = it.takeRunes(255) }, enabled = !busy, singleLine = true,
                modifier = Modifier.fillMaxWidth(), label = { Text(stringResource(R.string.document_title)) },
            )
            ErrorText(failure)
            Button(enabled = !busy && valid, onClick = { save(title, url) }, modifier = Modifier.fillMaxWidth()) {
                Text(stringResource(if (busy) R.string.saving else R.string.save))
            }
        }
    }
}

@Composable
internal fun TrashScreen(group: Group, api: InventoryApi, message: SnackbarHostState, back: () -> Unit, restored: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var files by rememberSaveable { mutableStateOf(false) }
    var rows by remember(api, files) { mutableStateOf<List<TrashedEntry>?>(null) }
    var page by remember(api, files) { mutableIntStateOf(1) }
    var more by remember(api, files) { mutableStateOf(false) }
    var request by remember(api) { mutableIntStateOf(0) }
    var restoring by remember { mutableStateOf<String?>(null) }
    var failure by remember { mutableStateOf<Failure?>(null) }
    LaunchedEffect(api, files, page, request) {
        failure = null
        attempt({ failure = it }) {
            val response = if (files) api.trashedFiles(group.slug, page).let { result ->
                Page(result.entries.map { TrashedEntry(it.id, it.title, Glyph.Document) }, result.hasMore)
            } else api.trash(group.slug, page).let { result ->
                Page(result.entries.map { TrashedEntry(it.id, it.name, itemGlyph(it.type)) }, result.hasMore)
            }
            rows = if (page == 1) response.entries else (rows.orEmpty() + response.entries).distinctBy(TrashedEntry::id)
            more = response.hasMore
        }
    }
    fun restore(item: TrashedEntry) {
        restoring = item.id
        scope.launch {
            try {
                attempt({ code -> scope.launch { message.showSnackbar(context.getString(code.message())) } }) {
                    if (files) api.restoreFile(group.slug, item.id) else api.restore(group.slug, item.id)
                    rows = rows.orEmpty().filterNot { it.id == item.id }
                    page = 1
                    request++
                    restored()
                    scope.launch { message.showSnackbar(context.getString(if (files) R.string.file_restored else R.string.item_restored)) }
                }
            } finally { restoring = null }
        }
    }
    AppScreen({ ScreenTitle(stringResource(R.string.trash)) }, back = back) { padding ->
        LazyColumn(Modifier.fillMaxSize(), contentPadding = padding) {
            item {
                Row(Modifier.padding(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    FilterChip(!files, { files = false }, { Text(stringResource(R.string.items)) }, enabled = restoring == null)
                    FilterChip(files, { files = true }, { Text(stringResource(R.string.files)) }, enabled = restoring == null)
                }
                FailureRow(failure, { request++ })
                when {
                    rows == null && failure == null -> SkeletonRows(5)
                    rows?.isEmpty() == true -> EmptyInventory(Glyph.Delete, stringResource(R.string.trash_empty))
                }
            }
            items(rows.orEmpty(), key = TrashedEntry::id) { item ->
                ListItem(
                    modifier = Modifier.animateItem(),
                    headlineContent = { Text(item.name) }, leadingContent = { GlyphTile(item.glyph) },
                    trailingContent = {
                        TextButton(enabled = restoring == null, onClick = { restore(item) }) { Text(stringResource(R.string.restore_item)) }
                    },
                )
            }
            if (more && failure == null) item {
                LaunchedEffect(rows?.size) { page++ }
                LoadMoreRow(null) {}
            }
        }
    }
}

private data class TrashedEntry(val id: String, val name: String, val glyph: Glyph)
