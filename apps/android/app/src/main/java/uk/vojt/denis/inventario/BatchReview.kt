package uk.vojt.denis.inventario

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch

internal data class BatchCandidate(val id: String, val name: String, val selected: Boolean, val draftId: String)
internal data class BatchSourceError(val code: String, val files: List<String>)
internal data class Batch(
    val state: String, val candidates: List<BatchCandidate>, val failedDrafts: Int, val sourceErrors: List<BatchSourceError>,
)

@Composable
internal fun BatchReview(
    group: Group, api: InventoryApi, id: String, openDraft: (String) -> Unit, openFiles: () -> Unit, done: () -> Unit,
) {
    val scope = rememberCoroutineScope()
    var batch by remember(id) { mutableStateOf<Batch?>(null) }
    var retry by remember(id) { mutableIntStateOf(0) }
    var failure by remember { mutableStateOf<Failure?>(null) }
    var busy by remember { mutableStateOf(false) }
    suspend fun load() { batch = api.batch(group.slug, id) }
    LaunchedEffect(api, id, retry) {
        failure = null
        busy = true
        try { attempt({ failure = it }) { load() } } finally { busy = false }
    }

    fun modify(work: suspend () -> Unit) {
        busy = true
        failure = null
        scope.launch {
            try { attempt({ failure = it }, work) } finally { busy = false }
        }
    }

    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
        LazyColumn(
            Modifier.widthIn(max = 780.dp).fillMaxSize(), contentPadding = PaddingValues(20.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            item {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    if (busy) LinearProgressIndicator(Modifier.fillMaxWidth())
                    ErrorText(failure)
                    if (failure != null || batch?.state == "processing") {
                        TextButton(enabled = !busy, onClick = { retry++ }) { Text(stringResource(R.string.refresh)) }
                    }
                    if (batch?.state == "processing") Text(stringResource(R.string.batch_processing))
                    if (batch?.failedDrafts?.let { it > 0 } == true) Text(stringResource(R.string.batch_partial))
                }
            }
            val shown = batch
            if (shown != null && shown.state != "processing") {
                items(shown.sourceErrors) { source ->
                    Surface(
                        modifier = Modifier.fillMaxWidth(), shape = MaterialTheme.shapes.large,
                        color = MaterialTheme.colorScheme.errorContainer,
                        contentColor = MaterialTheme.colorScheme.onErrorContainer,
                    ) {
                        Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                            source.files.forEach { Text(it, style = MaterialTheme.typography.titleSmall) }
                            Text(stringResource(if (source.code == "no_details") R.string.batch_no_items else R.string.batch_scan_failed))
                        }
                    }
                }
                if (shown.candidates.isEmpty() || shown.sourceErrors.isNotEmpty()) item {
                    if (shown.candidates.isEmpty() && shown.sourceErrors.isEmpty()) Text(stringResource(R.string.batch_no_items))
                    TextButton(onClick = openFiles) { Text(stringResource(R.string.files)) }
                }
            }
            items(batch?.candidates.orEmpty(), key = BatchCandidate::id) { candidate ->
                Surface(
                    modifier = Modifier.fillMaxWidth(), shape = MaterialTheme.shapes.large,
                    color = MaterialTheme.colorScheme.surface,
                ) {
                    Row(
                        Modifier.padding(12.dp), horizontalArrangement = Arrangement.spacedBy(10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        GlyphTile(Glyph.Box)
                        val name = candidate.name.ifBlank { stringResource(R.string.untitled_draft) }
                        Text(name, Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
                        if (candidate.draftId.isNotBlank()) {
                            if (group.canWrite) TextButton(onClick = { openDraft(candidate.draftId) }) {
                                Text(stringResource(R.string.edit_draft))
                            }
                        } else Switch(checked = candidate.selected, enabled = !busy && group.canWrite,
                            onCheckedChange = { keep ->
                                modify { api.selectBatchItem(group.slug, id, candidate.id, keep); load() }
                            }, modifier = Modifier.semantics { contentDescription = name })
                    }
                }
            }
            if (group.canWrite && batch?.candidates?.any { it.draftId.isBlank() } == true) item {
                Column {
                    Text(stringResource(R.string.batch_shared_selection))
                    Button(enabled = !busy && batch?.state != "processing", onClick = {
                        val reviewed = batch ?: return@Button
                        modify {
                            val latest = api.batch(group.slug, id)
                            batch = latest
                            if (latest.candidates != reviewed.candidates || latest.state != reviewed.state) {
                                throw AppError(Failure.BatchChanged)
                            }

                            val result = api.createBatchDrafts(group.slug, id)
                            batch = result
                            if (result.failedDrafts == 0) {
                                val existing = reviewed.candidates.filter { it.draftId.isNotBlank() }
                                    .map { it.id }.toSet()
                                val expected = reviewed.candidates.filter { it.selected && it.id !in existing }
                                    .map { it.id }.toSet()
                                val created = result.candidates.filter { it.draftId.isNotBlank() && it.id !in existing }
                                    .map { it.id }.toSet()
                                if (created != expected) throw AppError(Failure.BatchChanged)
                                done()
                            }
                        }
                    }) { Text(stringResource(R.string.create_batch_drafts)) }
                }
            }
        }
    }
}
