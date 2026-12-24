package uk.vojt.denis.inventario

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch

/** What a page shows around its list of items: its own title in place of the search field, tabs, and more actions. */
internal class PageHead(val title: @Composable () -> Unit, val tabs: @Composable () -> Unit, val actions: List<PlaceAction>)

private enum class PlaceTab(val title: Int) { Items(R.string.items), Areas(R.string.areas), Files(R.string.files) }

/** A location, or an [area] in one, with what is in it: the items, the areas of a location, and the files. */
@Composable
internal fun PlacePage(
    place: Place?, area: Area?, places: List<Place>, areas: List<Area>, active: Active, group: Group, api: InventoryApi, photos: Photos,
    uploads: List<Upload>, reload: Int, refresh: () -> Unit, message: SnackbarHostState, back: () -> Unit,
    openArea: (String) -> Unit, openOwner: (AttachmentLink) -> Unit, printLabels: (List<String>) -> Unit,
    view: (List<Attachment>, Int) -> Unit, openBatch: (String) -> Unit, takePhotos: ((List<StagedFile>) -> Unit) -> Unit,
    removed: (List<String>) -> Unit, itemList: @Composable (PageHead) -> Unit,
) {
    val id = area?.id ?: place!!.id
    val kind = if (area != null) "area" else "location"
    val inside = if (area != null) emptyList() else areas.filter { it.locationId == id }
    val tabs = if (area != null) listOf(PlaceTab.Items, PlaceTab.Files) else PlaceTab.entries
    var tab by rememberSaveable { mutableStateOf(PlaceTab.Items) }
    var editing by rememberSaveable { mutableStateOf(false) }
    var adding by rememberSaveable { mutableStateOf(false) }
    val totals = rememberPlaceTotals(api, group, areas, reload)
    val name = area?.name ?: place?.name.orEmpty()
    val icon = area?.icon ?: place?.icon.orEmpty()
    val head = PageHead(
        title = {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                PlaceIcon(icon, 40.dp)
                Column {
                    Text(name, maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.titleLarge)
                    val about = listOfNotNull(
                        totals[id]?.takeIf { it.items > 0 }?.let { pluralStringResource(R.plurals.item_count, it.items, it.items) },
                        if (area == null) place?.address?.lineSequence()?.firstOrNull()?.ifBlank { null } else place?.name?.takeIf { places.size > 1 },
                    ).joinToString(" · ")
                    if (about.isNotEmpty()) Text(about, maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
        },
        tabs = {
            PrimaryTabRow(tabs.indexOf(tab), containerColor = MaterialTheme.colorScheme.surface) {
                tabs.forEach { each -> Tab(tab == each, { tab = each }, text = { Text(stringResource(each.title)) }) }
            }
        },
        actions = listOfNotNull(
            PlaceAction(Glyph.Edit, if (area != null) R.string.edit_area else R.string.edit_location) { editing = true }.takeIf { group.canManagePlaces },
            PlaceAction(Glyph.Qr, if (area != null) R.string.print_label else R.string.print_labels) {
                printLabels(if (area != null) listOf(id) else inside.map(Area::id))
            }.takeIf { area != null || inside.isNotEmpty() },
        ),
    )
    when (tab) {
        PlaceTab.Items -> itemList(head)
        PlaceTab.Areas -> AppScreen(
            title = head.title, back = back, actions = { ActionMenu(stringResource(R.string.more_actions), head.actions) }, hidesOnScroll = true, fill = true, below = head.tabs,
            fab = {
                if (group.canManagePlaces) ExtendedFloatingActionButton(onClick = { adding = true }, icon = { GlyphIcon(Glyph.Add, description = stringResource(R.string.add_area)) }, text = { Text(stringResource(R.string.add_area)) })
            },
        ) { padding ->
            LazyVerticalGrid(RowColumns, Modifier.fillMaxSize(), contentPadding = padding.withButton()) {
                if (inside.isEmpty()) item(key = "empty", span = FullRow) { EmptyInventory(Glyph.Rooms, stringResource(R.string.no_areas)) }
                items(inside, key = Area::id) { AreaRow(it, totals[it.id], group.currency) { openArea(it.id) } }
            }
        }
        PlaceTab.Files -> PlaceFiles(kind, id, head, active, group, api, photos, uploads, reload, refresh, message, back, openOwner, view, openBatch, takePhotos)
    }
    if (editing || adding) StorageEditor(
        adding || area != null, if (adding) null else id, area?.locationId ?: id, group, api, places, areas, close = { editing = false; adding = false },
        saved = { deleted ->
            if (deleted) { removed(if (area != null) listOf(id) else inside.map(Area::id)); back() }
            editing = false
            adding = false
            refresh()
        },
    )
}

/** Stands in for the page of a place that is not loaded yet, could not be loaded, or is gone. */
@Composable
internal fun NoPlacePage(loading: Boolean, failure: Failure?, refresh: () -> Unit, back: () -> Unit) = AppScreen(
    title = { ScreenTitle(stringResource(R.string.places)) }, back = back,
) { padding ->
    Column(Modifier.padding(padding)) {
        when {
            failure != null -> FailureRow(failure, refresh)
            loading -> SkeletonRows()
            else -> EmptyInventory(Glyph.Place, stringResource(R.string.place_gone))
        }
    }
}

/** The files of a location or an area. */
@Composable
private fun PlaceFiles(
    kind: String, id: String, head: PageHead, active: Active, group: Group, api: InventoryApi, photos: Photos, uploads: List<Upload>, reload: Int,
    refresh: () -> Unit, message: SnackbarHostState, back: () -> Unit, openOwner: (AttachmentLink) -> Unit, view: (List<Attachment>, Int) -> Unit,
    openBatch: (String) -> Unit, takePhotos: ((List<StagedFile>) -> Unit) -> Unit,
) {
    val context = LocalContext.current
    val resources = LocalResources.current
    val scope = rememberCoroutineScope()
    val list = rememberPaged(api, id, reload = reload, key = Attachment::id) { page -> api.files(group.slug, id, page, of = kind) }
    val target = UploadTarget(active.mediaKey(), group.slug, id, kind = kind)
    var attaching by rememberSaveable { mutableStateOf(false) }
    val grid = rememberLazyGridState()
    ShowNewUploads(uploads, grid)
    var chosen by remember { mutableStateOf<Attachment?>(null) }
    var step by remember { mutableStateOf(FileStep.Menu) }
    var tags by remember { mutableStateOf<List<Record>>(emptyList()) }
    LaunchedEffect(api, reload) { attempt({}) { tags = api.tags(group.slug, "file") } }
    fun say(text: Int) { scope.launch { message.showSnackbar(resources.getString(text)) } }
    fun attach(file: Attachment, entity: String, to: String) {
        scope.launch { attempt({ say(it.message()) }) { api.attach(group.slug, file.id, entity, file.isPicture, to); refresh() } }
    }
    AppScreen(
        title = head.title, back = back, actions = { ActionMenu(stringResource(R.string.more_actions), head.actions) }, hidesOnScroll = true, fill = true, below = head.tabs,
        fab = {
            if (group.canWrite) ExtendedFloatingActionButton(onClick = { attaching = true }, icon = { GlyphIcon(Glyph.Attach, description = stringResource(R.string.add_files)) }, text = { Text(stringResource(R.string.add_files)) })
        },
    ) { padding ->
        Refreshable(list.pulled, { list.pulled = true; refresh() }, padding.calculateTopPadding()) {
            LazyVerticalGrid(
                PhotoColumns, Modifier.fillMaxSize(), grid, horizontalArrangement = Arrangement.spacedBy(CardGap), verticalArrangement = Arrangement.spacedBy(CardGap),
                contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = padding.calculateTopPadding() + 12.dp, bottom = padding.calculateBottomPadding() + 88.dp),
            ) {
                item(key = "uploads", span = FullRow) { UploadsRow(uploads, context.uploads) }
                paged(list, Attachment::id, {
                    EmptyInventory(Glyph.Documents, stringResource(R.string.no_files), if (group.canWrite) stringResource(R.string.no_place_files_hint) else null)
                }) { file ->
                    val menu = { step = FileStep.Menu; chosen = file }
                    // Its other owners are news here, and this place is not.
                    FileTile(file.copy(links = file.links.filterNot { it.entityType == kind && it.entityId == id }), photos, null, null, null, if (group.canWrite) menu else null) { list.rows.orEmpty().let { view(it, it.indexOf(file)) } }
                }
            }
        }
    }
    AttachMenu(attaching, { attaching = false }, group, api, id, kind,
        camera = { document -> takePhotos { shots -> context.uploads.add(target, shots.map { it.copy(document = document) }) } },
        picked = { files, photo -> context.uploads.take(context, target, files, photo) { say(it.message()) } },
        existing = { attach(it, id, kind) })
    chosen?.let { file ->
        FileActions(file, step, { step = it }, group, api, tags, message, { chosen = null }, openOwner, { chosen = null; attach(file, it.id, "commodity") },
            { chosen = null; refresh(); say(it) }, openBatch, here = file.links.firstOrNull { it.entityType == kind && it.entityId == id })
    }
}
