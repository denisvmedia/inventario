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
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch

@Composable
internal fun InboxScreen(
    group: Group, api: InventoryApi, reload: Int, refresh: () -> Unit,
    openItem: (String) -> Unit, openDraft: (String) -> Unit, openBatch: (String) -> Unit,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var reason by rememberSaveable { mutableStateOf("") }
    var rows by remember(api, reason, reload) { mutableStateOf<List<InboxEntry>?>(null) }
    var page by remember(api, reason, reload) { mutableIntStateOf(1) }
    var more by remember(api, reason, reload) { mutableStateOf(false) }
    var failure by remember { mutableStateOf<Failure?>(null) }
    var retry by remember { mutableIntStateOf(0) }
    var pending by remember { mutableStateOf(false) }
    var discarding by remember { mutableStateOf<InboxEntry?>(null) }
    var discardFailure by remember { mutableStateOf<Failure?>(null) }
    var busy by remember { mutableStateOf(false) }
    LaunchedEffect(api, reason, page, reload, retry) {
        pending = true
        failure = null
        try {
            attempt({ failure = it }) {
                val response = api.inbox(group.slug, reason, page)
                rows = (rows.orEmpty() + response.entries).distinctBy { it.kind to it.id }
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
                CatalogSelect(R.string.inbox_view, reason, listOf(
                    "" to stringResource(R.string.inbox_all),
                    "draft" to stringResource(R.string.inbox_drafts),
                    "item_draft" to stringResource(R.string.inbox_review),
                    "intake" to stringResource(R.string.inbox_batches),
                )) { reason = it }
                if (pending) LinearProgressIndicator(Modifier.fillMaxWidth().padding(top = 8.dp))
                ErrorText(failure)
                if (failure != null) TextButton(onClick = { retry++ }) { Text(stringResource(R.string.retry)) }
            }
            if (rows?.isEmpty() == true && failure == null && !pending) item {
                EmptyInventory(Glyph.Document, stringResource(R.string.inbox_empty))
            }
            items(rows.orEmpty(), key = { "${it.kind}/${it.id}" }) { entry ->
                val label = when (entry.kind) {
                    "draft" -> R.string.inbox_drafts
                    "intake_session" -> R.string.inbox_batches
                    else -> R.string.inbox_review
                }
                Surface(
                    onClick = {
                        when (entry.kind) {
                            "draft" -> openDraft(entry.id)
                            "commodity" -> openItem(entry.id)
                            "intake_session" -> openBatch(entry.id)
                        }
                    },
                    enabled = entry.kind != "draft" || group.canWrite,
                    color = MaterialTheme.colorScheme.surface,
                    shape = MaterialTheme.shapes.large,
                ) {
                    Row(
                        Modifier.fillMaxWidth().padding(12.dp), horizontalArrangement = Arrangement.spacedBy(12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        GlyphTile(if (entry.type.isBlank()) Glyph.Document else itemGlyph(entry.type))
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                            Text(entry.title.ifBlank { stringResource(R.string.untitled_draft) },
                                style = MaterialTheme.typography.titleMedium)
                            Text(stringResource(label), style = MaterialTheme.typography.bodyMedium,
                                color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                        if (entry.kind == "draft" && group.canWrite) TextButton(onClick = {
                            discardFailure = null
                            discarding = entry
                        }) { Text(stringResource(R.string.discard)) }
                        else GlyphIcon(Glyph.Chevron, Modifier.size(18.dp))
                    }
                }
            }
            if (more && failure == null) item {
                TextButton(enabled = !pending, onClick = { page++ }) { Text(stringResource(R.string.load_more)) }
            }
        }
    }
    discarding?.let { entry ->
        ConfirmInventoryAction(
            R.string.discard, context.getString(R.string.discard_saved_draft_confirmation), busy, discardFailure,
            close = { discarding = null },
            confirm = {
                busy = true
                scope.launch {
                    try {
                        attempt({ discardFailure = it }) {
                            api.discardDraft(group.slug, entry.id)
                            discarding = null
                            refresh()
                        }
                    } finally { busy = false }
                }
            },
        )
    }
}
