package uk.vojt.denis.inventario

import androidx.compose.foundation.Image
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.MoreVert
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
import androidx.compose.ui.platform.testTag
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
    areas: List<Area>, places: List<Place>, layout: InventoryLayout, reload: Int, refresh: () -> Unit,
    photos: CoverPhotos, selected: String?, open: (String) -> Unit, add: () -> Unit,
    type: String, status: String, sort: String, warranty: String, onlyLent: Boolean,
    changeOptions: (String, String, String, String, Boolean) -> Unit,
) {
    val query = listOf(search, area, unassigned.toString(), type, status, sort, warranty, onlyLent.toString())
    var rows by remember(api, query, reload) { mutableStateOf<List<Item>?>(null) }
    var page by remember(api, query, reload) { mutableIntStateOf(1) }
    var more by remember(api, query, reload) { mutableStateOf(false) }
    var total by remember(api, query, reload) { mutableStateOf<Int?>(null) }
    var pending by remember { mutableStateOf(false) }
    var failure by remember { mutableStateOf<Failure?>(null) }
    var retry by remember { mutableIntStateOf(0) }
    var filtering by rememberSaveable { mutableStateOf(false) }
    val visibleItems = rows.orEmpty()
    var tracking by remember(api, query, reload) { mutableStateOf<Map<String, ItemActivity>>(emptyMap()) }
    var trackingFailure by remember(api, query, reload) { mutableStateOf(false) }
    LaunchedEffect(api, query, page, reload, retry) {
        pending = true
        failure = null
        try {
            if (page == 1 && search.isNotBlank()) delay(250)
            attempt({ failure = it }) {
                val result = api.items(group.slug, search, area, unassigned, page, type, status, sort,
                    warrantyStatus = warranty, onlyLent = onlyLent)
                rows = (rows.orEmpty() + result.entries).distinctBy(Item::id)
                more = result.hasMore
                total = result.total
            }
        } finally { pending = false }
    }
    LaunchedEffect(api, visibleItems, retry, reload) {
        trackingFailure = false
        val missing = visibleItems.map(Item::id).filterNot(tracking::containsKey)
        attempt({ trackingFailure = true }) {
            for (batch in missing.chunked(30)) tracking = tracking + api.itemActivity(group.slug, batch)
        }
    }
    val filter = when {
        unassigned -> stringResource(R.string.unassigned)
        area.isNotEmpty() -> areas.firstOrNull { it.id == area }?.name ?: stringResource(R.string.area)
        type.isNotEmpty() || status.isNotEmpty() || warranty.isNotEmpty() || onlyLent -> stringResource(R.string.filtered_items)
        else -> stringResource(R.string.all_items)
    }
    val noArea = stringResource(R.string.unassigned)
    fun location(item: Item): String? =
        areas.firstOrNull { it.id == item.areaId }?.let { areaName(it, places) }
            ?: if (item.areaId == null) noArea else null

    Column(modifier.fillMaxHeight(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Column(Modifier.fillMaxWidth().padding(horizontal = 18.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(
                Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(group.name, style = MaterialTheme.typography.headlineLarge)
                    total?.let { count ->
                        Text(pluralStringResource(R.plurals.inventory_item_count, count, count),
                            style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
                FilledTonalIconButton(onClick = layout::toggle) {
                    GlyphIcon(
                        if (layout.showGrid) Glyph.List else Glyph.Grid,
                        description = stringResource(if (layout.showGrid) R.string.show_list else R.string.show_grid),
                    )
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
                    selected = area.isNotEmpty() || unassigned || type.isNotEmpty() || status.isNotEmpty() ||
                        sort.isNotEmpty() || warranty.isNotEmpty() || onlyLent,
                    onClick = { filtering = true },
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
        if (filtering) CatalogOptions(
            group, api, areas, places, area, unassigned, type, status, sort, warranty, onlyLent, close = { filtering = false },
            apply = { newArea, onlyUnassigned, newType, newStatus, newSort, warrantyStatus, lent ->
                if (onlyUnassigned) changeUnassigned(true) else changeArea(newArea)
                changeOptions(newType, newStatus, newSort, warrantyStatus, lent)
                filtering = false
            },
        )
        if (trackingFailure) TextButton(onClick = { retry++ }, modifier = Modifier.padding(horizontal = 12.dp)) {
            Text(stringResource(R.string.retry_tracking))
        }
        if (failure != null) Column(Modifier.padding(horizontal = 18.dp)) {
            ErrorText(failure)
            TextButton(onClick = { retry++ }) { Text(stringResource(R.string.retry)) }
        }
        if (pending) LinearProgressIndicator(Modifier.fillMaxWidth().padding(horizontal = 18.dp))
        val horizontalPadding = 18.dp
        val padding = PaddingValues(start = horizontalPadding, end = horizontalPadding, top = 2.dp, bottom = 16.dp)
        val empty = rows?.isEmpty() == true && failure == null && !pending
        val loadMore = more && failure == null
        if (layout.showGrid) {
            BoxWithConstraints(Modifier.weight(1f)) {
                val minimum = when {
                    maxWidth < 430.dp -> 132.dp
                    maxWidth < 560.dp -> 166.dp
                    else -> 174.dp
                }
                val spacing = 10.dp
                val available = maxWidth - horizontalPadding * 2
                val columns = ((available + spacing) / (minimum + spacing)).toInt().coerceAtLeast(1)
                val tileWidth = (available - spacing * (columns - 1)) / columns
                val tileRows = remember(visibleItems, columns) { visibleItems.chunked(columns) }
                SideEffect { layout.resizeGrid(columns) }
                LazyColumn(
                    state = layout.grid, modifier = Modifier.fillMaxSize(), contentPadding = padding,
                    verticalArrangement = Arrangement.spacedBy(spacing),
                ) {
                    if (empty) item {
                        EmptyInventory(Glyph.Box, stringResource(R.string.no_items))
                    }
                    items(tileRows, key = { it.first().id }) { row ->
                        Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min),
                            horizontalArrangement = Arrangement.spacedBy(spacing)) {
                            row.forEach { item ->
                                key(item.id) {
                                    InventoryTile(item, photos.rememberCover(item.cover, CoverSize.Tile), location(item), tileWidth,
                                        item.id == selected, tracking[item.id], Modifier.weight(1f).fillMaxHeight()) {
                                        open(item.id)
                                    }
                                }
                            }
                            repeat(columns - row.size) { Spacer(Modifier.weight(1f)) }
                        }
                    }
                    if (loadMore) item {
                        TextButton(enabled = !pending, onClick = { page++ }) { Text(stringResource(R.string.load_more)) }
                    }
                }
            }
        } else {
            LazyColumn(
                state = layout.list, verticalArrangement = Arrangement.spacedBy(8.dp),
                contentPadding = padding, modifier = Modifier.weight(1f),
            ) {
                if (empty) item { EmptyInventory(Glyph.Box, stringResource(R.string.no_items)) }
                items(visibleItems, key = Item::id) { item ->
                    InventoryRow(item, photos.rememberCover(item.cover, CoverSize.Row), location(item),
                        item.id == selected, tracking[item.id]) { open(item.id) }
                }
                if (loadMore) item {
                    TextButton(onClick = { page++ }, enabled = !pending) { Text(stringResource(R.string.load_more)) }
                }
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
    refresh: () -> Unit, edit: () -> Unit, deleted: () -> Unit, message: SnackbarHostState,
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
    var referenceFailure by remember { mutableStateOf<Failure?>(null) }
    var tracking by remember(id, group.slug, reload) { mutableStateOf<List<TrackingEntry>>(emptyList()) }
    var trackingFailure by remember { mutableStateOf(false) }
    var retryTracking by remember { mutableIntStateOf(0) }
    var itemMenu by remember { mutableStateOf(false) }
    var addingReference by rememberSaveable { mutableStateOf(false) }
    var deleting by rememberSaveable { mutableStateOf(false) }
    var changingStatus by rememberSaveable { mutableStateOf(false) }
    var unlinkingReference by remember { mutableStateOf<Reference?>(null) }
    var unlinkingFile by remember { mutableStateOf<Attachment?>(null) }
    var mutationFailure by remember { mutableStateOf<Failure?>(null) }
    var mutating by remember { mutableStateOf(false) }
    LaunchedEffect(id, api, reload) {
        failure = null
        attempt({ failure = it }) { item = api.item(group.slug, id) }
    }
    LaunchedEffect(id, api, reload, retryTracking) {
        trackingFailure = false
        attempt({ trackingFailure = true }) { tracking = api.itemTracking(group.slug, id) }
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
        referenceFailure = null
        try {
            refs = api.references(group.slug, id)
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            if (error.toFailure() != Failure.Missing) referenceFailure = error.toFailure()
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
    fun mutate(done: () -> Unit = refresh, action: suspend () -> Unit) {
        if (mutating) return
        mutationFailure = null
        mutating = true
        scope.launch {
            try {
                attempt({ mutationFailure = it }) {
                    action()
                    done()
                }
            } finally { mutating = false }
        }
    }
    Box(modifier.fillMaxHeight(), contentAlignment = Alignment.TopCenter) {
        Column(
            Modifier.widthIn(max = 740.dp).fillMaxWidth().testTag("inventory-details")
                .verticalScroll(rememberScrollState()).padding(20.dp),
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
                    val itemStatus = ItemStatus.entries.firstOrNull { it.code == shown.status }
                    if (itemStatus != null && itemStatus != ItemStatus.InUse) {
                        Text(stringResource(itemStatus.label), style = MaterialTheme.typography.labelLarge,
                            color = MaterialTheme.colorScheme.primary)
                        listOf(shown.statusDate, shown.statusNote, shown.salePrice
                            .takeIf(String::isNotBlank)?.let { "$it ${shown.purchaseCurrency.ifBlank { group.currency }}" }.orEmpty())
                            .filter(String::isNotBlank).forEach {
                                Text(it, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            }
                    }
                    val brandModel = listOf(shown.brand, shown.model).filter(String::isNotBlank).joinToString(" · ")
                    if (brandModel.isNotBlank()) Text(brandModel, style = MaterialTheme.typography.bodyLarge,
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                val warrantyState = warrantyState(shown)
                if (tracking.isNotEmpty() || warrantyState != null || trackingFailure) {
                    Surface(shape = MaterialTheme.shapes.large, color = MaterialTheme.colorScheme.surface) {
                        Column(Modifier.fillMaxWidth().padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                            Text(stringResource(R.string.item_tracking), style = MaterialTheme.typography.titleMedium)
                            tracking.forEach { entry ->
                                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                    TrackingEntryStatus(entry)
                                    if (entry.detail.isNotBlank()) Text(entry.detail, style = MaterialTheme.typography.bodyMedium)
                                }
                            }
                            if (warrantyState != null) {
                                TrackingBadge(warrantyState.label, warrantyState.warning)
                                Text(trackingDate(shown.warrantyExpiresAt), style = MaterialTheme.typography.bodySmall)
                            }
                            if (trackingFailure) TextButton(onClick = { retryTracking++ }) {
                                Text(stringResource(R.string.retry_tracking))
                            }
                        }
                    }
                }
                ItemPicture(photos.rememberCover(shown.cover, CoverSize.Detail), shown.type, shown.name)
                val area = areas.firstOrNull { it.id == shown.areaId }
                LocationCard(when {
                    area != null -> areaName(area, places)
                    shown.areaId == null -> stringResource(R.string.unassigned)
                    else -> stringResource(R.string.area)
                })
                if (shown.draft && group.canWrite) OutlinedButton(
                    enabled = !mutating, onClick = { mutate { api.markReviewed(group.slug, id) } },
                ) { Text(stringResource(R.string.mark_reviewed)) }
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                    if (group.canWrite) Button(onClick = edit) {
                        Icon(Icons.Filled.Edit, null, Modifier.size(19.dp))
                        Spacer(Modifier.width(8.dp))
                        Text(stringResource(R.string.edit_item))
                    }
                    OutlinedIconButton(onClick = refresh) {
                        Icon(Icons.Filled.Refresh, stringResource(R.string.refresh))
                    }
                    if (group.canWrite) Box {
                        OutlinedIconButton(onClick = { itemMenu = true }) {
                            Icon(Icons.Filled.MoreVert, stringResource(R.string.item_actions))
                        }
                        DropdownMenu(expanded = itemMenu, onDismissRequest = { itemMenu = false }) {
                            DropdownMenuItem(text = { Text(stringResource(R.string.change_status)) }, onClick = {
                                itemMenu = false
                                mutationFailure = null
                                changingStatus = true
                            })
                            DropdownMenuItem(text = { Text(stringResource(R.string.move_to_trash)) }, onClick = {
                                itemMenu = false
                                mutationFailure = null
                                deleting = true
                            })
                            DropdownMenuItem(text = { Text(stringResource(R.string.full_item_on_web)) }, onClick = {
                                itemMenu = false
                                try {
                                    openWebTool(context, connection.endpoint, "g", group.slug, "commodities", id)
                                } catch (_: android.content.ActivityNotFoundException) {
                                    scope.launch { message.showSnackbar(context.getString(R.string.error_open)) }
                                }
                            })
                        }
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
                if (!deleting && !addingReference && !changingStatus && unlinkingReference == null && unlinkingFile == null) {
                    ErrorText(mutationFailure)
                }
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
                        AttachmentRow(
                            context, connection, group, attachment, open = { openAttachment(attachment) },
                            actions = if (group.canWrite) buildList {
                                val links = attachment.links.filter { it.entityType == "commodity" && it.entityId == id }
                                if (links.any { it.bucket == "images" } && attachment.mime.startsWith("image/") &&
                                    shown.cover?.fileId != attachment.id) {
                                    add(R.string.set_cover to { mutate { api.setCover(group.slug, id, attachment.id) } })
                                }
                                if (links.isNotEmpty()) add(R.string.unlink_file to {
                                    mutationFailure = null
                                    unlinkingFile = attachment
                                })
                            } else emptyList(),
                        )
                    }
                }
                if (hasMore) TextButton(onClick = { currentPage++ }, enabled = !loadingFiles) {
                    Text(stringResource(R.string.load_more))
                }
                if (refs.isNotEmpty() || group.canWrite || referenceFailure != null) {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(stringResource(R.string.linked_documents), Modifier.weight(1f),
                            style = MaterialTheme.typography.titleLarge)
                        if (group.canWrite) TextButton(onClick = {
                            mutationFailure = null
                            addingReference = true
                        }) { Text(stringResource(R.string.link_document)) }
                    }
                    ErrorText(referenceFailure)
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
                                if (group.canWrite) IconButton(onClick = {
                                    mutationFailure = null
                                    unlinkingReference = reference
                                }) { Icon(Icons.Filled.MoreVert, stringResource(R.string.unlink_document)) }
                            }
                        }
                    }
                }
            } else TextButton(onClick = refresh) { Text(stringResource(R.string.retry)) }
        }
    }
    if (addingReference) LinkDocumentDialog(
        mutating, mutationFailure, { addingReference = false },
        save = { title, url ->
            mutate(done = { addingReference = false; refresh() }) { api.linkDocument(group.slug, id, title, url) }
        },
    )
    if (deleting && shown != null) ConfirmInventoryAction(
        R.string.move_to_trash, stringResource(R.string.trash_item_confirmation, shown.name), mutating, mutationFailure,
        close = { deleting = false },
        confirm = { mutate(done = deleted) { api.moveToTrash(group.slug, id) } },
    )
    if (changingStatus && shown != null) StatusEditor(
        shown, shown.purchaseCurrency.ifBlank { group.currency }, mutating, mutationFailure, { changingStatus = false },
        save = { status, date, note, price ->
            mutate(done = { changingStatus = false; refresh() }) {
                api.changeStatus(group.slug, shown, status, date, note, price)
            }
        },
    )
    unlinkingReference?.let { reference ->
        ConfirmInventoryAction(
            R.string.unlink_document, stringResource(R.string.unlink_document_confirmation),
            mutating, mutationFailure, close = { unlinkingReference = null },
            confirm = {
                mutate(done = { unlinkingReference = null; refresh() }) {
                    api.unlinkDocument(group.slug, id, reference.id)
                }
            },
        )
    }
    unlinkingFile?.let { attachment ->
        ConfirmInventoryAction(
            R.string.unlink_file, stringResource(R.string.unlink_file_confirmation),
            mutating, mutationFailure, close = { unlinkingFile = null },
            confirm = {
                mutate(done = { unlinkingFile = null; refresh() }) {
                    attachment.links.filter { it.entityType == "commodity" && it.entityId == id }.forEach {
                        try {
                            api.unlinkFile(group.slug, attachment.id, it.id)
                        } catch (error: AppError) {
                            if (error.failure != Failure.Missing) throw error
                        }
                    }
                }
            },
        )
    }
}

@Composable
internal fun AttachmentRow(
    context: android.content.Context, connection: Connection, group: Group, attachment: Attachment, open: () -> Unit,
    actions: List<Pair<Int, () -> Unit>> = emptyList(),
) {
    var menu by remember { mutableStateOf(false) }
    val bitmap by produceState<android.graphics.Bitmap?>(initialValue = null, connection, group.slug, attachment.id) {
        if (attachment.mime.startsWith("image/")) attempt({}) { value = thumbnail(context, connection, group.slug, attachment) }
    }
    val glyph = when {
        attachment.category == "invoices" -> Glyph.Receipt
        attachment.mime.startsWith("image/") -> Glyph.Photo
        else -> Glyph.Document
    }
    Surface(
        onClick = open, modifier = Modifier.fillMaxWidth().testTag("inventory-attachment-row"), shape = MaterialTheme.shapes.large,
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
            if (actions.isNotEmpty()) Box {
                IconButton(onClick = { menu = true }) {
                    Icon(Icons.Filled.MoreVert, stringResource(R.string.attachment_actions))
                }
                DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                    actions.forEach { (label, action) ->
                        DropdownMenuItem(text = { Text(stringResource(label)) }, onClick = { menu = false; action() })
                    }
                }
            } else GlyphIcon(Glyph.Chevron, Modifier.size(17.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}
