package uk.vojt.denis.inventario

import androidx.annotation.StringRes
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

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
            Button(enabled = !busy, onClick = confirm,
                colors = ButtonDefaults.buttonColors(containerColor = MaterialTheme.colorScheme.error)) {
                Text(stringResource(label))
            }
        },
        dismissButton = { TextButton(enabled = !busy, onClick = close) { Text(stringResource(R.string.cancel)) } },
    )
}

@Composable
internal fun LinkDocumentDialog(busy: Boolean, failure: Failure?, close: () -> Unit, save: (String, String) -> Unit) {
    var title by rememberSaveable { mutableStateOf("") }
    var url by rememberSaveable { mutableStateOf("") }
    val valid = url.trim().toHttpUrlOrNull() != null
    AlertDialog(
        onDismissRequest = { if (!busy) close() },
        title = { Text(stringResource(R.string.link_document)) },
        text = {
            Column(
                Modifier.verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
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
                if (busy) LinearProgressIndicator(Modifier.fillMaxWidth())
            }
        },
        confirmButton = {
            Button(enabled = !busy && valid, onClick = { save(title, url) }) {
                Text(stringResource(R.string.link_document))
            }
        },
        dismissButton = { TextButton(enabled = !busy, onClick = close) { Text(stringResource(R.string.cancel)) } },
    )
}

@Composable
internal fun TrashScreen(group: Group, api: InventoryApi, message: SnackbarHostState, restored: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var files by rememberSaveable { mutableStateOf(false) }
    var rows by remember(api, files) { mutableStateOf<List<TrashedEntry>?>(null) }
    var page by remember(api, files) { mutableIntStateOf(1) }
    var more by remember(api, files) { mutableStateOf(false) }
    var request by remember(api) { mutableIntStateOf(0) }
    var pending by remember { mutableStateOf(false) }
    var restoring by remember { mutableStateOf<String?>(null) }
    var failure by remember { mutableStateOf<Failure?>(null) }
    LaunchedEffect(api, files, page, request) {
        pending = true
        failure = null
        try {
            attempt({ failure = it }) {
                val response = if (files) api.trashedFiles(group.slug, page).let { result ->
                    Page(result.entries.map { TrashedEntry(it.id, it.title, Glyph.Document) }, result.hasMore)
                } else api.trash(group.slug, page).let { result ->
                    Page(result.entries.map { TrashedEntry(it.id, it.name, itemGlyph(it.type)) }, result.hasMore)
                }
                rows = if (page == 1) response.entries else (rows.orEmpty() + response.entries).distinctBy(TrashedEntry::id)
                more = response.hasMore
            }
        } finally { pending = false }
    }

    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
        LazyColumn(
            Modifier.widthIn(max = 780.dp).fillMaxSize(), contentPadding = PaddingValues(20.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            item {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    FilterChip(selected = !files, onClick = { files = false }, enabled = restoring == null,
                        label = { Text(stringResource(R.string.items)) })
                    FilterChip(selected = files, onClick = { files = true }, enabled = restoring == null,
                        label = { Text(stringResource(R.string.files)) })
                }
                Text(stringResource(R.string.trash_description), style = MaterialTheme.typography.bodyLarge,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                ErrorText(failure)
                if (failure != null) TextButton(onClick = { request++ }) { Text(stringResource(R.string.retry)) }
                if (pending) LinearProgressIndicator(Modifier.fillMaxWidth().padding(top = 8.dp))
            }
            if (rows?.isEmpty() == true && failure == null && !pending) item {
                EmptyInventory(Glyph.Box, stringResource(R.string.trash_empty))
            }
            items(rows.orEmpty(), key = TrashedEntry::id) { item ->
                Surface(
                    modifier = Modifier.fillMaxWidth(), shape = MaterialTheme.shapes.large,
                    color = MaterialTheme.colorScheme.surface,
                ) {
                    Row(
                        Modifier.padding(12.dp), horizontalArrangement = Arrangement.spacedBy(12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        GlyphTile(item.glyph)
                        Text(item.name, Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
                        TextButton(enabled = restoring == null, onClick = {
                            restoring = item.id
                            scope.launch {
                                try {
                                    attempt({ code ->
                                        scope.launch { message.showSnackbar(context.getString(code.message())) }
                                    }) {
                                        if (files) api.restoreFile(group.slug, item.id) else api.restore(group.slug, item.id)
                                        rows = rows.orEmpty().filterNot { it.id == item.id }
                                        page = 1
                                        request++
                                        restored()
                                        scope.launch { message.showSnackbar(context.getString(
                                            if (files) R.string.file_restored else R.string.item_restored)) }
                                    }
                                } finally { restoring = null }
                            }
                        }) { Text(stringResource(R.string.restore_item)) }
                    }
                }
            }
            if (more && failure == null) item {
                TextButton(enabled = !pending, onClick = { page++ }) { Text(stringResource(R.string.load_more)) }
            }
        }
    }
}

private data class TrashedEntry(val id: String, val name: String, val glyph: Glyph)
