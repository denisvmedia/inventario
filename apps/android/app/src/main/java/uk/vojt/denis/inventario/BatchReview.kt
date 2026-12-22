package uk.vojt.denis.inventario

import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay

internal data class BatchCandidate(val id: String, val name: String, val selected: Boolean, val draftId: String)
internal data class BatchSourceError(val code: String, val files: List<String>)
internal data class Batch(
    val state: String, val candidates: List<BatchCandidate>, val failedDrafts: Int, val sourceErrors: List<BatchSourceError>,
)

@Composable
internal fun BatchReview(
    group: Group, api: InventoryApi, id: String, back: () -> Unit, openDraft: (String) -> Unit, openFiles: () -> Unit, done: () -> Unit,
) {
    var batch by remember(id) { mutableStateOf<Batch?>(null) }
    var retry by remember(id) { mutableIntStateOf(0) }
    var failure by remember { mutableStateOf<Failure?>(null) }
    val mutation = rememberMutation()
    suspend fun load() { batch = api.batch(group.slug, id) }
    LaunchedEffect(api, id, retry) {
        failure = null
        attempt({ failure = it }) {
            load()
            // The server reads the files in the background.
            while (batch?.state == "processing") {
                delay(2500)
                load()
            }
        }
    }
    val shown = batch
    val processing = shown?.state == "processing"
    val open = shown?.candidates.orEmpty().filter { it.draftId.isBlank() }

    fun createDrafts() {
        val reviewed = batch ?: return
        var finished = false
        mutation.run({ if (finished) done() }) {
            val latest = api.batch(group.slug, id)
            batch = latest
            if (latest.candidates != reviewed.candidates || latest.state != reviewed.state) throw AppError(Failure.BatchChanged)
            val result = api.createBatchDrafts(group.slug, id)
            batch = result
            if (result.failedDrafts == 0) {
                val existing = reviewed.candidates.filter { it.draftId.isNotBlank() }.map { it.id }.toSet()
                val expected = reviewed.candidates.filter { it.selected && it.id !in existing }.map { it.id }.toSet()
                val created = result.candidates.filter { it.draftId.isNotBlank() && it.id !in existing }.map { it.id }.toSet()
                if (created != expected) throw AppError(Failure.BatchChanged)
                finished = true
            }
        }
    }

    AppScreen(title = { ScreenTitle(stringResource(R.string.review_batch)) }, back = back) { padding ->
        Column(Modifier.fillMaxSize().padding(top = padding.calculateTopPadding())) {
            LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(start = padding.calculateStartPadding(LocalLayoutDirection.current),
                end = padding.calculateEndPadding(LocalLayoutDirection.current))) {
                item {
                    FailureRow(failure, { retry++ })
                    FailureRow(mutation.failure, { mutation.reset(); retry++ })
                    if (shown == null && failure == null) SkeletonRows(4)
                    if (processing) Column(Modifier.fillMaxWidth().padding(32.dp), horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(16.dp)) {
                        CircularProgressIndicator()
                        Text(stringResource(R.string.batch_processing), style = MaterialTheme.typography.bodyLarge)
                    }
                    if (shown != null && shown.failedDrafts > 0) Notice(Glyph.Warning, stringResource(R.string.batch_partial))
                    if (open.isNotEmpty() && !processing) Text(stringResource(R.string.batch_shared_selection),
                        Modifier.padding(horizontal = 16.dp, vertical = 8.dp), color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                if (shown != null && !processing) {
                    items(shown.sourceErrors) { source ->
                        ListItem(
                            headlineContent = { Text(source.files.joinToString()) }, leadingContent = { GlyphTile(Glyph.Warning) },
                            supportingContent = {
                                Text(stringResource(if (source.code == "no_details") R.string.batch_no_items else R.string.batch_scan_failed))
                            },
                        )
                    }
                    if (shown.candidates.isEmpty()) item {
                        if (shown.sourceErrors.isEmpty()) EmptyInventory(Glyph.Document, stringResource(R.string.batch_no_items))
                        TextButton(onClick = openFiles, modifier = Modifier.padding(horizontal = 8.dp)) { Text(stringResource(R.string.files)) }
                    }
                }
                items(shown?.candidates.orEmpty(), key = BatchCandidate::id) { candidate ->
                    val drafted = candidate.draftId.isNotBlank()
                    val enabled = group.canWrite && !mutation.busy
                    ListItem(
                        headlineContent = { Text(candidate.name.ifBlank { stringResource(R.string.untitled_draft) }) },
                        supportingContent = if (drafted) { { Text(stringResource(R.string.inbox_draft)) } } else null,
                        leadingContent = {
                            if (drafted) GlyphTile(Glyph.Box) else Checkbox(candidate.selected, null, Modifier.size(40.dp), enabled)
                        },
                        trailingContent = if (drafted) { { GlyphIcon(Glyph.Chevron) } } else null,
                        modifier = Modifier.clickable(enabled = enabled) {
                            if (drafted) openDraft(candidate.draftId)
                            else mutation.run({}) { api.selectBatchItem(group.slug, id, candidate.id, !candidate.selected); load() }
                        },
                    )
                }
            }
            if (mutation.busy) LinearProgressIndicator(Modifier.fillMaxWidth())
            if (group.canWrite && open.isNotEmpty()) Button(
                onClick = ::createDrafts, enabled = !mutation.busy && !processing && open.any(BatchCandidate::selected),
                modifier = Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 8.dp, bottom = padding.calculateBottomPadding() + 12.dp),
            ) { Text(stringResource(R.string.create_batch_drafts)) }
        }
    }
}
