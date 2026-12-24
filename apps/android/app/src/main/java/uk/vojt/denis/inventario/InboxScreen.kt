package uk.vojt.denis.inventario

import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp

internal val inboxReasons = listOf("" to R.string.all, "draft" to R.string.inbox_drafts, "item_draft" to R.string.inbox_review,
    "intake" to R.string.inbox_batches)

@Composable
internal fun InboxScreen(
    group: Group, api: InventoryApi, reload: Int, refresh: () -> Unit,
    openItem: (String) -> Unit, openDraft: (String) -> Unit, openBatch: (String) -> Unit,
) {
    var reason by rememberSaveable { mutableStateOf("") }
    var discarding by remember { mutableStateOf<InboxEntry?>(null) }
    val mutation = rememberMutation()
    val list = rememberPaged(api, reason, reload = reload, key = { "${it.kind}/${it.id}" }) { page -> api.inbox(group.slug, reason, page) }
    AppScreen(title = { ScreenTitle(stringResource(R.string.inbox)) }, actions = { AccountButton(Modifier.padding(end = 12.dp)) }) { padding ->
        Refreshable(list.pulled, { list.pulled = true; refresh() }, padding.calculateTopPadding()) {
            LazyVerticalGrid(RowColumns, Modifier.fillMaxSize(), contentPadding = padding) {
                item(key = "filters", span = FullRow) {
                    LazyRow(contentPadding = PaddingValues(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        items(inboxReasons, key = { it.first }) { (key, label) ->
                            FilterChip(reason == key, { reason = key }, { Text(stringResource(label)) })
                        }
                    }
                }
                paged(list, { "${it.kind}/${it.id}" }, {
                    EmptyInventory(Glyph.CheckCircle, stringResource(R.string.inbox_empty), stringResource(R.string.inbox_empty_hint))
                }) { entry ->
                    val label = when (entry.kind) {
                        "draft" -> R.string.inbox_draft
                        "intake_session" -> R.string.inbox_batch
                        else -> R.string.inbox_review_item
                    }
                    ListItem(
                        headlineContent = { Text(entry.title.ifBlank { stringResource(R.string.untitled_draft) }) },
                        supportingContent = { Text(stringResource(label)) },
                        leadingContent = { GlyphTile(if (entry.type.isBlank()) Glyph.Document else itemGlyph(entry.type), 48.dp, 24.dp) },
                        trailingContent = {
                            if (entry.kind == "draft" && group.canWrite) IconButton(onClick = { mutation.reset(); discarding = entry }) {
                                GlyphIcon(Glyph.Delete, description = stringResource(R.string.delete))
                            } else if (entry.kind != "draft") GlyphIcon(Glyph.Chevron)
                        },
                        modifier = Modifier.clickable(enabled = entry.kind != "draft" || group.canWrite) {
                            when (entry.kind) {
                                "draft" -> openDraft(entry.id)
                                "commodity" -> openItem(entry.id)
                                "intake_session" -> openBatch(entry.id)
                            }
                        },
                    )
                }
            }
        }
    }
    discarding?.let { entry ->
        ConfirmInventoryAction(
            R.string.delete, stringResource(R.string.discard_saved_draft_confirmation), mutation.busy, mutation.failure,
            close = { discarding = null },
            confirm = { mutation.run({ discarding = null; refresh() }) { api.discardDraft(group.slug, entry.id) } },
        )
    }
}
