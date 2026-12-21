package com.github.denisvmedia.inventario

import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.io.File
import java.util.UUID

private fun areaName(area: Area, places: List<Place>): String =
    places.firstOrNull { it.id == area.locationId }?.name?.let { "$it / ${area.name}" } ?: area.name

@Composable
internal fun ItemList(
    modifier: Modifier, group: Group, api: InventoryApi, search: String, searchChanged: (String) -> Unit,
    area: String, unassigned: Boolean, changeArea: (String) -> Unit, changeUnassigned: (Boolean) -> Unit,
    areas: List<Area>, places: List<Place>, state: LazyListState, reload: Int, refresh: () -> Unit,
    open: (String) -> Unit, add: () -> Unit,
) {
    var rows by remember(api, search, area, unassigned, reload) { mutableStateOf<List<Item>?>(null) }
    var page by remember(api, search, area, unassigned, reload) { mutableIntStateOf(1) }
    var more by remember(api, search, area, unassigned, reload) { mutableStateOf(false) }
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
            }
        } finally { pending = false }
    }
    Column(modifier.fillMaxHeight().padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(group.name, style = MaterialTheme.typography.titleMedium)
        OutlinedTextField(
            search, searchChanged, modifier = Modifier.fillMaxWidth(), singleLine = true,
            label = { Text(stringResource(R.string.search)) },
            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
        )
        Column {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
                OutlinedButton(onClick = { filtering = true }, modifier = Modifier.weight(1f)) {
                    Text(when {
                        unassigned -> stringResource(R.string.unassigned)
                        area.isNotEmpty() -> areas.firstOrNull { it.id == area }?.name ?: stringResource(R.string.area)
                        else -> stringResource(R.string.all_items)
                    })
                }
                TextButton(onClick = refresh) { Text(stringResource(R.string.refresh)) }
            }
            if (group.canWrite) FilledTonalButton(onClick = add) { Text(stringResource(R.string.add_item)) }
        }
        if (filtering) AreaDialog(areas, places, stringResource(R.string.all_items), {
            changeArea(it)
            filtering = false
        }, extra = {
            TextButton(onClick = { changeUnassigned(true); filtering = false }) { Text(stringResource(R.string.unassigned)) }
        }, dismiss = { filtering = false })
        ErrorText(failure)
        if (pending) LinearProgressIndicator(Modifier.fillMaxWidth())
        if (failure != null) TextButton(onClick = { retry++ }) { Text(stringResource(R.string.retry)) }
        if (rows?.isEmpty() == true && failure == null && !pending) Text(stringResource(R.string.no_items))
        LazyColumn(state = state, verticalArrangement = Arrangement.spacedBy(6.dp), modifier = Modifier.weight(1f)) {
            items(rows.orEmpty(), key = Item::id) { item ->
                ElevatedCard(onClick = { open(item.id) }, modifier = Modifier.fillMaxWidth()) {
                    Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(5.dp)) {
                        Text(item.name, style = MaterialTheme.typography.titleMedium)
                        val location = areas.firstOrNull { it.id == item.areaId }?.let { areaName(it, places) }
                        val line = listOfNotNull(item.asset.takeIf(String::isNotBlank),
                            location ?: if (item.areaId == null) stringResource(R.string.unassigned) else null)
                        if (line.isNotEmpty()) Text(line.joinToString(" · "), style = MaterialTheme.typography.bodyMedium)
                    }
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
    places: List<Place>, areas: List<Area>, reload: Int, refresh: () -> Unit, edit: () -> Unit, message: SnackbarHostState,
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
    Column(modifier.fillMaxHeight().verticalScroll(rememberScrollState()).padding(20.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)) {
        ErrorText(failure)
        if (shown != null) {
            Text(shown.name, style = MaterialTheme.typography.headlineMedium)
            if (shown.asset.isNotBlank()) Text(shown.asset, style = MaterialTheme.typography.titleSmall)
            val area = areas.firstOrNull { it.id == shown.areaId }
            Text(when {
                area != null -> areaName(area, places)
                shown.areaId == null -> stringResource(R.string.unassigned)
                else -> stringResource(R.string.area)
            }, style = MaterialTheme.typography.titleMedium)
            val metadata = listOf(R.string.brand to shown.brand, R.string.model to shown.model,
                R.string.serial_number to shown.serial, R.string.notes to shown.comments)
            metadata.filter { it.second.isNotBlank() }.forEach { (label, text) ->
                Column { Text(stringResource(label), style = MaterialTheme.typography.labelLarge); Text(text) }
            }
            if (shown.count > 1) Text(stringResource(R.string.quantity, shown.count))
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                if (group.canWrite) Button(onClick = edit) { Text(stringResource(R.string.edit_item)) }
                TextButton(onClick = refresh) { Text(stringResource(R.string.refresh)) }
            }
            HorizontalDivider()
            Text(stringResource(R.string.files), style = MaterialTheme.typography.titleLarge)
            ErrorText(fileFailure)
            if (loadingFiles) LinearProgressIndicator(Modifier.fillMaxWidth())
            if (!loadingFiles && docs.isEmpty() && fileFailure == null) Text(stringResource(R.string.no_files))
            docs.forEach { attachment ->
                key(attachment.id) {
                    AttachmentRow(context, connection, group, attachment) {
                        scope.launch {
                            attempt({ code ->
                                scope.launch { message.showSnackbar(context.getString(
                                    if (code == Failure.Missing) R.string.error_open else code.message(),
                                )) }
                            }) { openFile(context, connection, group.slug, attachment) }
                        }
                    }
                }
            }
            if (hasMore) TextButton(onClick = { currentPage++ }, enabled = !loadingFiles) {
                Text(stringResource(R.string.load_more))
            }
            if (refs.isNotEmpty()) {
                Text(stringResource(R.string.linked_documents), style = MaterialTheme.typography.titleLarge)
                refs.forEach { reference ->
                    TextButton(onClick = {
                        try {
                            val uri = android.net.Uri.parse(reference.url)
                            if (uri.scheme != "https" && uri.scheme != "http") throw IllegalArgumentException()
                            context.startActivity(android.content.Intent(android.content.Intent.ACTION_VIEW, uri))
                        } catch (_: Exception) {
                            scope.launch { message.showSnackbar(context.getString(R.string.error_open)) }
                        }
                    }) { Text(reference.title.ifBlank { android.net.Uri.parse(reference.url).host ?: "" }) }
                }
            }
        } else TextButton(onClick = refresh) { Text(stringResource(R.string.retry)) }
    }
}

@Composable
private fun AttachmentRow(
    context: android.content.Context, connection: Connection, group: Group, attachment: Attachment, open: () -> Unit,
) {
    val bitmap by produceState<android.graphics.Bitmap?>(initialValue = null, connection, group.slug, attachment.id) {
        if (attachment.mime.startsWith("image/")) attempt({}) { value = thumbnail(context, connection, group.slug, attachment) }
    }
    ListItem(
        headlineContent = { Text(attachment.title) },
        supportingContent = { Text(attachment.mime) },
        leadingContent = bitmap?.let { img -> {
            Image(img.asImageBitmap(), contentDescription = null, Modifier.size(56.dp), contentScale = ContentScale.Crop)
        } },
        modifier = Modifier.clickable(onClick = open),
    )
}
