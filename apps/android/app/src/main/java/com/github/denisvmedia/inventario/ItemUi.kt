package com.github.denisvmedia.inventario

import androidx.compose.foundation.Image
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private fun areaName(area: Area, places: List<Place>): String =
    places.firstOrNull { it.id == area.locationId }?.name?.let { "$it / ${area.name}" } ?: area.name

@Composable
internal fun ItemList(
    modifier: Modifier, group: Group, api: InventoryApi, search: String, searchChanged: (String) -> Unit,
    area: String, unassigned: Boolean, changeArea: (String) -> Unit, changeUnassigned: (Boolean) -> Unit,
    areas: List<Area>, places: List<Place>, state: LazyListState, reload: Int, refresh: () -> Unit,
    photos: CoverPhotos, selected: String?, open: (String) -> Unit, add: () -> Unit,
) {
    var rows by remember(api, search, area, unassigned, reload) { mutableStateOf<List<Item>?>(null) }
    var page by remember(api, search, area, unassigned, reload) { mutableIntStateOf(1) }
    var more by remember(api, search, area, unassigned, reload) { mutableStateOf(false) }
    var total by remember(api, search, area, unassigned, reload) { mutableStateOf<Int?>(null) }
    var pending by remember { mutableStateOf(false) }
    var failure by remember { mutableStateOf<Failure?>(null) }
    var retry by remember { mutableIntStateOf(0) }
    var filtering by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(api, search, area, unassigned, page, reload, retry) {
        pending = true
        failure = null
        try {
            if (page == 1 && search.isNotBlank()) delay(250)
            attempt({ failure = it }) {
                val result = api.items(group.slug, search, area, unassigned, page)
                rows = (rows.orEmpty() + result.entries).distinctBy(Item::id)
                more = result.hasMore
                total = result.total
            }
        } finally { pending = false }
    }
    val filter = when {
        unassigned -> stringResource(R.string.unassigned)
        area.isNotEmpty() -> areas.firstOrNull { it.id == area }?.name ?: stringResource(R.string.area)
        else -> stringResource(R.string.all_items)
    }
    Column(modifier.fillMaxHeight(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Column(Modifier.fillMaxWidth().padding(horizontal = 18.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(group.name, style = MaterialTheme.typography.headlineLarge)
                total?.let { count ->
                    Text(pluralStringResource(R.plurals.inventory_item_count, count, count),
                        style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
            OutlinedTextField(
                search, searchChanged, modifier = Modifier.fillMaxWidth(), singleLine = true,
                label = { Text(stringResource(R.string.search)) },
                leadingIcon = { Icon(Icons.Filled.Search, null) },
                shape = MaterialTheme.shapes.large,
                colors = OutlinedTextFieldDefaults.colors(
                    unfocusedContainerColor = MaterialTheme.colorScheme.surface,
                    focusedContainerColor = MaterialTheme.colorScheme.surface,
                    unfocusedBorderColor = MaterialTheme.colorScheme.outlineVariant,
                ),
                keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
            )
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically) {
                FilterChip(
                    selected = area.isNotEmpty() || unassigned, onClick = { filtering = true },
                    label = { Text(filter) }, leadingIcon = { GlyphIcon(Glyph.Filter, Modifier.size(18.dp)) },
                    modifier = Modifier.weight(1f, fill = false),
                )
                IconButton(onClick = refresh) {
                    Icon(Icons.Filled.Refresh, stringResource(R.string.refresh))
                }
                if (group.canWrite) Button(onClick = add, modifier = Modifier.weight(1f, fill = false)) {
                    Icon(Icons.Filled.Add, null, Modifier.size(19.dp))
                    Spacer(Modifier.width(6.dp))
                    Text(stringResource(R.string.add_item))
                }
            }
        }
        if (filtering) AreaDialog(areas, places, stringResource(R.string.all_items), {
            changeArea(it)
            filtering = false
        }, extra = {
            TextButton(onClick = { changeUnassigned(true); filtering = false }) { Text(stringResource(R.string.unassigned)) }
        }, dismiss = { filtering = false })
        if (failure != null) Column(Modifier.padding(horizontal = 18.dp)) {
            ErrorText(failure)
            TextButton(onClick = { retry++ }) { Text(stringResource(R.string.retry)) }
        }
        if (pending) LinearProgressIndicator(Modifier.fillMaxWidth().padding(horizontal = 18.dp))
        LazyColumn(
            state = state, verticalArrangement = Arrangement.spacedBy(8.dp),
            contentPadding = PaddingValues(start = 18.dp, end = 18.dp, top = 2.dp, bottom = 16.dp),
            modifier = Modifier.weight(1f),
        ) {
            if (rows?.isEmpty() == true && failure == null && !pending) item {
                EmptyInventory(Glyph.Box, stringResource(R.string.no_items))
            }
            items(rows.orEmpty(), key = Item::id) { item ->
                val location = areas.firstOrNull { it.id == item.areaId }?.let { areaName(it, places) }
                    ?: if (item.areaId == null) stringResource(R.string.unassigned) else null
                InventoryRow(item, photos.rememberCover(item.cover, large = false), location, item.id == selected) {
                    open(item.id)
                }
            }
            if (more && failure == null) item {
                TextButton(enabled = !pending, onClick = { page++ }) { Text(stringResource(R.string.load_more)) }
            }
        }
    }
}

@Composable
internal fun AreaDialog(
    areas: List<Area>, places: List<Place>, empty: String, select: (String) -> Unit,
    extra: @Composable () -> Unit = {}, dismiss: () -> Unit,
) {
    AlertDialog(
        onDismissRequest = dismiss,
        title = { Text(stringResource(R.string.area)) },
        text = {
            Column(Modifier.heightIn(max = 410.dp)) {
                TextButton(onClick = { select("") }) { Text(empty) }
                extra()
                LazyColumn {
                    items(areas, key = Area::id) { area ->
                        ListItem(
                            headlineContent = { Text(area.name) },
                            supportingContent = places.firstOrNull { it.id == area.locationId }?.let { { Text(it.name) } },
                            modifier = Modifier.clickable { select(area.id) },
                        )
                    }
                }
            }
        },
        confirmButton = { TextButton(onClick = dismiss) { Text(stringResource(R.string.cancel)) } },
    )
}

@Composable
internal fun ItemDetails(
    modifier: Modifier, id: String, group: Group, connection: Connection, api: InventoryApi,
    places: List<Place>, areas: List<Area>, reload: Int, photos: CoverPhotos,
    refresh: () -> Unit, edit: () -> Unit, message: SnackbarHostState,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var item by remember(id, group.slug) { mutableStateOf<Item?>(null) }
    var docs by remember(id, group.slug, reload) { mutableStateOf<List<Attachment>>(emptyList()) }
    var refs by remember(id, group.slug, reload) { mutableStateOf<List<Reference>>(emptyList()) }
    var hasMore by remember(id, group.slug, reload) { mutableStateOf(false) }
    var currentPage by remember(id, group.slug, reload) { mutableIntStateOf(1) }
    var loadingFiles by remember { mutableStateOf(false) }
    var failure by remember { mutableStateOf<Failure?>(null) }
    var fileFailure by remember { mutableStateOf<Failure?>(null) }
    LaunchedEffect(id, api, reload) {
        failure = null
        attempt({ failure = it }) { item = api.item(group.slug, id) }
    }
    LaunchedEffect(id, api, reload, currentPage) {
        fileFailure = null
        loadingFiles = true
        try {
            attempt({ fileFailure = it }) {
                val result = api.files(group.slug, id, currentPage)
                docs = (docs + result.entries).distinctBy(Attachment::id)
                hasMore = result.hasMore
            }
        } finally { loadingFiles = false }
    }
    LaunchedEffect(id, api, reload) {
        try {
            refs = api.references(group.slug, id)
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            if (error.toFailure() != Failure.Missing) fileFailure = error.toFailure()
        }
    }
    val shown = item
    if (shown == null && failure == null) {
        Box(modifier.fillMaxHeight(), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
        return
    }
    fun openAttachment(attachment: Attachment) {
        scope.launch {
            attempt({ code ->
                scope.launch { message.showSnackbar(context.getString(
                    if (code == Failure.Missing) R.string.error_open else code.message(),
                )) }
            }) { openFile(context, connection, group.slug, attachment) }
        }
    }
    Box(modifier.fillMaxHeight(), contentAlignment = Alignment.TopCenter) {
        Column(
            Modifier.widthIn(max = 740.dp).fillMaxWidth().verticalScroll(rememberScrollState()).padding(20.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            ErrorText(failure)
            if (shown != null) {
                Column(verticalArrangement = Arrangement.spacedBy(7.dp)) {
                    if (shown.asset.isNotBlank()) Surface(
                        shape = MaterialTheme.shapes.small, color = MaterialTheme.colorScheme.tertiaryContainer,
                    ) {
                        Row(Modifier.padding(horizontal = 9.dp, vertical = 5.dp),
                            horizontalArrangement = Arrangement.spacedBy(5.dp),
                            verticalAlignment = Alignment.CenterVertically) {
                            GlyphIcon(Glyph.Tag, Modifier.size(14.dp), tint = MaterialTheme.colorScheme.onTertiaryContainer)
                            Text(shown.asset, style = MaterialTheme.typography.labelMedium, fontFamily = FontFamily.Monospace,
                                color = MaterialTheme.colorScheme.onTertiaryContainer)
                        }
                    }
                    Text(shown.name, style = MaterialTheme.typography.headlineLarge)
                    val brandModel = listOf(shown.brand, shown.model).filter(String::isNotBlank).joinToString(" · ")
                    if (brandModel.isNotBlank()) Text(brandModel, style = MaterialTheme.typography.bodyLarge,
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                ItemPicture(photos.rememberCover(shown.cover, large = true), shown.type, shown.name)
                val area = areas.firstOrNull { it.id == shown.areaId }
                LocationCard(when {
                    area != null -> areaName(area, places)
                    shown.areaId == null -> stringResource(R.string.unassigned)
                    else -> stringResource(R.string.area)
                })
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                    if (group.canWrite) Button(onClick = edit) {
                        Icon(Icons.Filled.Edit, null, Modifier.size(19.dp))
                        Spacer(Modifier.width(8.dp))
                        Text(stringResource(R.string.edit_item))
                    }
                    OutlinedIconButton(onClick = refresh) {
                        Icon(Icons.Filled.Refresh, stringResource(R.string.refresh))
                    }
                }
                if (shown.serial.isNotBlank() || shown.comments.isNotBlank() || shown.count > 1) Surface(
                    Modifier.fillMaxWidth(), color = MaterialTheme.colorScheme.surface, shape = MaterialTheme.shapes.large,
                    border = androidx.compose.foundation.BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
                ) {
                    Column(Modifier.padding(15.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        if (shown.count > 1) Text(stringResource(R.string.quantity, shown.count))
                        listOf(R.string.serial_number to shown.serial, R.string.notes to shown.comments)
                            .filter { it.second.isNotBlank() }.forEach { (label, text) ->
                                Column {
                                    Text(stringResource(label), style = MaterialTheme.typography.labelMedium,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                                    Text(text, style = MaterialTheme.typography.bodyLarge)
                                }
                            }
                    }
                }
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                    GlyphIcon(Glyph.Attach, Modifier.size(21.dp), tint = MaterialTheme.colorScheme.primary)
                    Text(stringResource(R.string.files), style = MaterialTheme.typography.titleLarge)
                }
                ErrorText(fileFailure)
                if (loadingFiles) LinearProgressIndicator(Modifier.fillMaxWidth())
                if (!loadingFiles && docs.isEmpty() && fileFailure == null) Surface(
                    Modifier.fillMaxWidth(), color = MaterialTheme.colorScheme.surfaceContainerLow,
                    shape = MaterialTheme.shapes.large,
                ) {
                    Row(Modifier.padding(14.dp), horizontalArrangement = Arrangement.spacedBy(12.dp),
                        verticalAlignment = Alignment.CenterVertically) {
                        GlyphTile(Glyph.Document)
                        Text(stringResource(R.string.no_files), style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
                docs.forEach { attachment ->
                    key(attachment.id) {
                        AttachmentRow(context, connection, group, attachment) { openAttachment(attachment) }
                    }
                }
                if (hasMore) TextButton(onClick = { currentPage++ }, enabled = !loadingFiles) {
                    Text(stringResource(R.string.load_more))
                }
                if (refs.isNotEmpty()) {
                    Text(stringResource(R.string.linked_documents), style = MaterialTheme.typography.titleLarge)
                    refs.forEach { reference ->
                        Surface(
                            onClick = {
                                try {
                                    val uri = android.net.Uri.parse(reference.url)
                                    if (uri.scheme != "https" && uri.scheme != "http") throw IllegalArgumentException()
                                    context.startActivity(android.content.Intent(android.content.Intent.ACTION_VIEW, uri))
                                } catch (_: Exception) {
                                    scope.launch { message.showSnackbar(context.getString(R.string.error_open)) }
                                }
                            },
                            modifier = Modifier.fillMaxWidth(),
                            shape = MaterialTheme.shapes.large, color = MaterialTheme.colorScheme.surface,
                        ) {
                            Row(Modifier.padding(12.dp), horizontalArrangement = Arrangement.spacedBy(10.dp),
                                verticalAlignment = Alignment.CenterVertically) {
                                GlyphTile(Glyph.Link)
                                Text(reference.title.ifBlank { android.net.Uri.parse(reference.url).host.orEmpty() },
                                    Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
                                GlyphIcon(Glyph.Arrow, Modifier.size(19.dp))
                            }
                        }
                    }
                }
            } else TextButton(onClick = refresh) { Text(stringResource(R.string.retry)) }
        }
    }
}

@Composable
private fun AttachmentRow(
    context: android.content.Context, connection: Connection, group: Group, attachment: Attachment, open: () -> Unit,
) {
    val bitmap by produceState<android.graphics.Bitmap?>(initialValue = null, connection, group.slug, attachment.id) {
        if (attachment.mime.startsWith("image/")) attempt({}) { value = thumbnail(context, connection, group.slug, attachment) }
    }
    val glyph = when {
        attachment.category == "invoices" -> Glyph.Receipt
        attachment.mime.startsWith("image/") -> Glyph.Photo
        else -> Glyph.Document
    }
    Surface(
        onClick = open, modifier = Modifier.fillMaxWidth(), shape = MaterialTheme.shapes.large,
        color = MaterialTheme.colorScheme.surface,
        border = androidx.compose.foundation.BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
    ) {
        Row(Modifier.padding(11.dp), horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.CenterVertically) {
            val image = bitmap
            if (image != null) Image(image.asImageBitmap(), null,
                Modifier.size(46.dp).clip(MaterialTheme.shapes.small), contentScale = ContentScale.Crop)
            else GlyphTile(glyph, size = 46.dp)
            Text(attachment.title, Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
            if (attachment.mime == "application/pdf") Text("PDF", style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
            GlyphIcon(Glyph.Chevron, Modifier.size(17.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}
