package uk.vojt.denis.inventario

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp

@Composable
internal fun ExistingFilePicker(
    group: Group, api: InventoryApi, entityId: String, draft: Boolean, close: () -> Unit, selected: (Attachment) -> Unit,
) {
    var search by rememberSaveable { mutableStateOf("") }
    val list = rememberPaged(api, search, reload = 0, key = Attachment::id, wait = if (search.isBlank()) 0 else 250) { page ->
        api.groupFiles(group.slug, search, "", page, picker = true)
    }
    AppSheet(close, stringResource(R.string.attach_existing_file)) {
        Box(Modifier.padding(start = 16.dp, end = 4.dp, bottom = 8.dp)) { SearchPill(search, { search = it }, stringResource(R.string.search_files)) }
        LazyColumn(Modifier.fillMaxHeight(0.75f)) {
            paged(list, Attachment::id, { EmptyInventory(Glyph.Documents, stringResource(R.string.no_files)) }) { attachment ->
                val entityType = if (draft) "draft" else "commodity"
                val linked = attachment.links.any { it.entityType == entityType && it.entityId == entityId }
                ListItem(
                    headlineContent = { Text(attachment.title) },
                    leadingContent = { GlyphTile(if (attachment.isPhoto) Glyph.Photo else Glyph.Document) },
                    supportingContent = if (linked) { { Text(stringResource(R.string.already_attached)) } } else null,
                    colors = ListItemDefaults.colors(containerColor = Color.Transparent),
                    modifier = Modifier.clickable(enabled = !linked) { selected(attachment) },
                )
            }
        }
    }
}
