package uk.vojt.denis.inventario

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay

@Composable
internal fun ExistingFilePicker(
    group: Group, api: InventoryApi, entityId: String, draft: Boolean, close: () -> Unit, selected: (Attachment) -> Unit,
) {
    var search by rememberSaveable { mutableStateOf("") }
    var files by remember(search, api) { mutableStateOf<List<Attachment>?>(null) }
    var page by remember(search, api) { mutableIntStateOf(1) }
    var more by remember(search, api) { mutableStateOf(false) }
    var retry by remember { mutableIntStateOf(0) }
    var pending by remember { mutableStateOf(false) }
    var failure by remember { mutableStateOf<Failure?>(null) }
    LaunchedEffect(search, api, page, retry) {
        pending = true
        failure = null
        try {
            if (page == 1 && search.isNotBlank()) delay(250)
            attempt({ failure = it }) {
                val response = api.groupFiles(group.slug, search, "", page, picker = true)
                files = (files.orEmpty() + response.entries).distinctBy(Attachment::id)
                more = response.hasMore
            }
        } finally { pending = false }
    }

    AlertDialog(
        onDismissRequest = close,
        title = { Text(stringResource(R.string.attach_existing_file)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(
                    search, { search = it }, modifier = Modifier.fillMaxWidth(), singleLine = true,
                    label = { Text(stringResource(R.string.search_files)) },
                )
                if (pending) LinearProgressIndicator(Modifier.fillMaxWidth())
                ErrorText(failure)
                if (failure != null) TextButton(onClick = { retry++ }) { Text(stringResource(R.string.retry)) }
                if (files?.isEmpty() == true && failure == null && !pending) {
                    Text(stringResource(R.string.no_files))
                }
                LazyColumn(Modifier.heightIn(max = 350.dp)) {
                    items(files.orEmpty(), key = Attachment::id) { attachment ->
                        val entityType = if (draft) "draft" else "commodity"
                        val linked = attachment.links.any { it.entityType == entityType && it.entityId == entityId }
                        ListItem(
                            headlineContent = { Text(attachment.title) },
                            leadingContent = { GlyphIcon(if (attachment.mime.startsWith("image/")) Glyph.Photo else Glyph.Document) },
                            supportingContent = if (linked) { { Text(stringResource(R.string.already_attached)) } } else null,
                            modifier = Modifier.clickable(enabled = !linked) { selected(attachment) },
                        )
                    }
                    if (more && failure == null) item {
                        TextButton(enabled = !pending, onClick = { page++ }) { Text(stringResource(R.string.load_more)) }
                    }
                }
            }
        },
        confirmButton = { TextButton(onClick = close) { Text(stringResource(R.string.cancel)) } },
    )
}
