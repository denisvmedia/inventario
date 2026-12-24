package uk.vojt.denis.inventario

import android.content.ClipData
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.ClipEntry
import androidx.compose.ui.platform.LocalClipboard
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.core.net.toUri
import java.text.NumberFormat
import java.util.Currency
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch

/** Everything shown on an item page besides the item itself. */
internal data class ItemExtras(
    val files: List<Attachment>, val links: List<Reference>, val care: List<CareRecord>,
    val filesFailure: Failure? = null, val careFailed: Boolean = false,
) {
    val photos get() = files.filter(Attachment::isPicture)
    val documents get() = files.filterNot(Attachment::isPicture)
}

private suspend fun InventoryApi.itemExtras(group: String, id: String): ItemExtras = coroutineScope {
    var filesFailure: Failure? = null
    var careFailed = false
    val files = async {
        val found = mutableListOf<Attachment>()
        attempt({ filesFailure = it }) {
            var page = 1
            do {
                val result = files(group, id, page)
                found += result.entries
            } while (result.hasMore && page++ < 10)
        }
        found.distinctBy(Attachment::id)
    }
    val links = async {
        var found = emptyList<Reference>()
        // Servers without linked documents answer with an error.
        attempt({}) { found = references(group, id) }
        found
    }
    val care = async {
        var found = emptyList<CareRecord>()
        attempt({ careFailed = true }) { found = care(group, id) }
        found
    }
    ItemExtras(files.await(), links.await(), care.await(), filesFailure, careFailed)
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun ItemPage(
    modifier: Modifier, id: String, group: Group, endpoint: Endpoint, api: InventoryApi, photos: Photos, catalog: Catalog,
    places: List<Place>, areas: List<Area>, types: List<ItemType>, reload: Int, lastPhoto: String?, uploading: List<Upload>,
    back: () -> Unit, besideList: Boolean, besideRail: Boolean, refresh: () -> Unit, edit: () -> Unit, deleted: () -> Unit, openArea: (String) -> Unit, openItem: (String) -> Unit,
    attach: () -> Unit, view: (List<Attachment>, Int, Item) -> Unit, more: (ItemTask) -> Unit, lookups: ItemLookups,
    message: SnackbarHostState,
) {
    val context = LocalContext.current
    val resources = LocalResources.current
    val scope = rememberCoroutineScope()
    // The page opens with what is already known and refreshes it in place.
    var loaded by remember(id) { mutableStateOf(catalog.opened[id]?.first) }
    var extras by remember(id) { mutableStateOf(catalog.opened[id]?.second) }
    var failure by remember { mutableStateOf<Failure?>(null) }
    var pulled by remember { mutableStateOf(false) }
    var menu by remember { mutableStateOf(false) }
    var addingLink by rememberSaveable { mutableStateOf(false) }
    var deleting by rememberSaveable { mutableStateOf(false) }
    var changingStatus by rememberSaveable { mutableStateOf(false) }
    var step by remember { mutableStateOf<CareStep?>(null) }
    var removingLink by remember { mutableStateOf<Reference?>(null) }
    val mutation = rememberMutation()
    LaunchedEffect(id, api, reload) {
        failure = null
        try {
            coroutineScope {
                launch { attempt({ failure = it }) { loaded = api.item(group.slug, id) } }
                launch { extras = api.itemExtras(group.slug, id) }
            }
            loaded?.let { item -> extras?.let { catalog.opened[id] = item to it } }
        } finally { pulled = false }
    }
    val item = loaded ?: catalog.find(id)
    if (item == null) {
        AppScreen({}, modifier, back, close = besideList, fill = true) { padding ->
            Box(Modifier.fillMaxSize().padding(padding), contentAlignment = Alignment.Center) {
                if (failure == null) CircularProgressIndicator() else FailureRow(failure, refresh)
            }
        }
        return
    }
    fun openLink(address: String) {
        try {
            val uri = address.toUri()
            if (uri.scheme != "https" && uri.scheme != "http") throw IllegalArgumentException()
            context.startActivity(android.content.Intent(android.content.Intent.ACTION_VIEW, uri))
        } catch (_: Exception) {
            scope.launch { message.showSnackbar(resources.getString(R.string.error_open_link)) }
        }
    }

    val list = rememberLazyListState()
    val pictures = remember(extras, item.cover) {
        val all = extras?.photos.orEmpty()
        // A file that has become a document is no photo, even while the item still names it as its cover.
        val cover = item.cover?.takeIf { cover -> extras?.documents.orEmpty().none { it.id == cover.fileId } } ?: return@remember all
        // The cover comes with the item, so it is there before the list of files.
        val first = all.firstOrNull { it.id == cover.fileId } ?: Attachment(cover.fileId, item.name, "image/jpeg", "images",
            urls = AttachmentUrls("", cover.preview(CoverSize.Tile), cover.preview(CoverSize.Detail)))
        listOf(first) + all.filterNot { it.id == cover.fileId }
    }
    val files = pictures + extras?.documents.orEmpty()
    val density = LocalDensity.current
    // A wide page shows the photos beside the text, and the bar has a line of its own.
    var beside by remember { mutableStateOf(false) }
    val covered by remember(pictures.isEmpty()) {
        derivedStateOf {
            pictures.isEmpty() || beside || list.firstVisibleItemIndex > 0 || with(density) { list.firstVisibleItemScrollOffset.toDp() } > 180.dp
        }
    }
    val colors = MaterialTheme.colorScheme
    val atTop by remember { derivedStateOf { list.firstVisibleItemIndex == 0 } }
    // The bar covers the first lines of the list.
    val bar = with(density) { 64.dp.roundToPx() } + WindowInsets.statusBars.getTop(density)
    val barColor by animateColorAsState(if (covered) colors.surface else Color.Transparent, label = "bar")
    // A photo that does not take the whole width starts below the status bar, whose icons are over other things too.
    LightStatusBarIcons(!covered && !besideRail)

    Scaffold(
        modifier.onSizeChanged { beside = with(density) { it.width.toDp() } >= 840.dp && pictures.isNotEmpty() },
        containerColor = colors.surface, contentWindowInsets = LocalBottomSpace.current,
        floatingActionButton = {
            if (group.canWrite) ExtendedFloatingActionButton(
                onClick = edit, expanded = atTop,
                text = { Text(stringResource(R.string.edit)) },
                icon = { GlyphIcon(Glyph.Edit, description = stringResource(R.string.edit_item)) },
            )
        },
    ) { padding ->
        Box(Modifier.fillMaxSize()) {
            Refreshable(pulled, { pulled = true; refresh() }, 72.dp) { Row {
                if (beside) PhotoStrip(item, pictures, lastPhoto, photos, Modifier.weight(0.8f).statusBarsPadding()
                    .padding(start = 16.dp, top = 72.dp, end = 8.dp).aspectRatio(1f, matchHeightConstraintsFirst = true)
                    .clip(MaterialTheme.shapes.extraLarge), beside = true) { view(files, it, item) }
                LazyColumn(
                    Modifier.weight(1f).fillMaxHeight().testTag("inventory-details"), list,
                    contentPadding = PaddingValues(bottom = padding.calculateBottomPadding() + 88.dp),
                ) {
                    item(key = "photos") {
                        if (pictures.isEmpty() || beside) Spacer(Modifier.padding(top = 64.dp).windowInsetsTopHeight(WindowInsets.statusBars))
                        else PhotoStrip(item, pictures, lastPhoto, photos, if (besideRail) Modifier.statusBarsPadding() else Modifier) { view(files, it, item) }
                    }
                    item(key = "title") {
                        ItemHeading(item, group, areas.firstOrNull { it.id == item.areaId }, places, openArea)
                    }
                    if (failure != null) item(key = "failure") { FailureRow(failure, refresh) }
                    if (uploading.isNotEmpty()) item(key = "uploading") { UploadsRow(uploading, context.uploads) }
                    if (item.draft && group.canWrite) item(key = "review") {
                        Notice(Glyph.Info, stringResource(R.string.item_needs_review), stringResource(R.string.mark_reviewed),
                            enabled = !mutation.busy) { mutation.run(refresh) { api.markReviewed(group.slug, id) } }
                    }
                    val open = extras?.care.orEmpty().filter(CareRecord::open)
                    val (urgent, care) = open.partition { it.kind == CareKind.Loan || it.kind == CareKind.Service }
                    if (group.canWrite && item.status == ItemStatus.InUse.code) item(key = "actions") {
                        // The place is kept while the records load, so that nothing below moves.
                        Column(Modifier.fillMaxWidth().height(64.dp)) {
                            AnimatedVisibility(extras != null, enter = fadeIn(), exit = fadeOut()) {
                                CareActions(CareKind.entries.filter { kind -> urgent.none { it.kind == kind } }) { step = CareStep(it) }
                            }
                        }
                    }
                    items(urgent, key = { "care-${it.record.id}" }) { entry -> CareEntry(entry, group, ::openLink) { step = it } }
                    item(key = "warranty") { ItemWarranty(item, extras, refresh) }
                    item(key = "facts") { ItemFacts(item, group, types.firstOrNull { it.slug == item.type }, lookups, message, ::openLink, openItem) }
                    if (item.comments.isNotBlank()) item(key = "notes") {
                        SectionTitle(stringResource(R.string.notes))
                        Text(item.comments, Modifier.padding(horizontal = 16.dp), style = MaterialTheme.typography.bodyLarge)
                    }
                    if (care.isNotEmpty()) item(key = "care-title") { SectionTitle(stringResource(R.string.care)) }
                    items(care, key = { "care-${it.record.id}" }) { entry -> CareEntry(entry, group, ::openLink) { step = it } }
                    item(key = "files-title") {
                        SectionTitle(stringResource(R.string.photos_and_documents)) {
                            if (group.canWrite) TextButton(onClick = attach) {
                                GlyphIcon(Glyph.Add, Modifier.size(20.dp))
                                Spacer(Modifier.width(6.dp))
                                Text(stringResource(R.string.add))
                            }
                        }
                        // The card with the buttons comes after the photos, the title and a failure of the page.
                        UploadsLine(uploading) { scope.launch { list.animateScrollToItem(if (failure == null) 2 else 3, -bar) } }
                        FailureRow(extras?.filesFailure, refresh)
                        when {
                            extras == null -> LinearProgressIndicator(Modifier.fillMaxWidth().padding(horizontal = 16.dp))
                            files.isEmpty() && extras?.filesFailure == null -> Text(stringResource(R.string.no_files),
                                Modifier.padding(horizontal = 16.dp), color = colors.onSurfaceVariant)
                        }
                    }
                    if (pictures.isNotEmpty()) item(key = "photo-tiles") {
                        PhotoTiles(pictures, photos) { view(files, it, item) }
                    }
                    items(extras?.documents.orEmpty(), key = Attachment::id) { file ->
                        AttachmentRow(file, photos) { view(files, files.indexOf(file), item) }
                    }
                    if (group.canWrite || extras?.links?.isNotEmpty() == true) item(key = "links-title") {
                        SectionTitle(stringResource(R.string.linked_documents)) {
                            if (group.canWrite) TextButton(onClick = { mutation.reset(); addingLink = true }) {
                                GlyphIcon(Glyph.Link, Modifier.size(20.dp))
                                Spacer(Modifier.width(6.dp))
                                Text(stringResource(R.string.link_document))
                            }
                        }
                    }
                    items(extras?.links.orEmpty(), key = { "link-${it.id}" }) { link ->
                        val host = link.url.toUri().host.orEmpty()
                        ListItem(
                            headlineContent = { Text(link.title.ifBlank { host }) },
                            supportingContent = if (link.title.isBlank()) null else { { Text(host) } },
                            leadingContent = { GlyphTile(Glyph.Link) },
                            trailingContent = {
                                if (group.canWrite) IconButton(onClick = { mutation.reset(); removingLink = link }) {
                                    GlyphIcon(Glyph.Unlink, description = stringResource(R.string.unlink_document))
                                } else GlyphIcon(Glyph.Arrow)
                            },
                            modifier = Modifier.clickable { openLink(link.url) },
                        )
                    }
                    item(key = "history") {
                        Spacer(Modifier.height(8.dp))
                        LinkRow(Glyph.History, stringResource(R.string.history), stringResource(R.string.history_hint)) { more(ItemTask.History) }
                    }
                }
            } }
            TopAppBar(
                title = { if (covered && (pictures.isNotEmpty() && !beside || !atTop)) ScreenTitle(item.name) },
                colors = TopAppBarDefaults.topAppBarColors(containerColor = barColor),
                navigationIcon = {
                    if (besideList) BarButton(Glyph.Close, R.string.close, covered, back) else BarButton(Glyph.Back, R.string.back, covered, back)
                },
                actions = {
                    if (group.canWrite && pictures.isNotEmpty()) BarButton(Glyph.Camera, R.string.add_photo, covered, attach)
                    Box {
                        BarButton(Glyph.More, R.string.item_actions, covered) { menu = true }
                        DropdownMenu(menu, { menu = false }) {
                            val entries = buildList {
                                if (group.canWrite) add(Triple(Glyph.Swap, R.string.change_status) { mutation.reset(); changingStatus = true })
                                add(Triple(Glyph.Print, R.string.print_label) { more(ItemTask.Label) })
                                add(Triple(Glyph.Report, R.string.item_report) { more(ItemTask.Report) })
                                add(Triple(Glyph.Share, R.string.share_link) {
                                    shareText(context, endpoint.site("g", group.slug, "commodities", id).toString())
                                })
                                if (group.canWrite && lookups.movable) add(Triple(Glyph.Move, R.string.move_to_inventory) { more(ItemTask.Move) })
                                if (group.canWrite) add(Triple(Glyph.Delete, R.string.move_to_trash) { mutation.reset(); deleting = true })
                            }
                            entries.forEach { (glyph, label, action) ->
                                DropdownMenuItem(text = { Text(stringResource(label)) }, leadingIcon = { GlyphIcon(glyph) },
                                    onClick = { menu = false; action() })
                            }
                        }
                    }
                },
            )
        }
    }
    step?.let { chosen ->
        CareSheet(chosen, group, api, id, item?.count ?: 1, { step = null }) { text ->
            step = null
            refresh()
            scope.launch { message.showSnackbar(resources.getString(text)) }
        }
    }
    if (addingLink) LinkDocumentSheet(mutation.busy, mutation.failure, { addingLink = false }) { title, url ->
        mutation.run({ addingLink = false; refresh() }) { api.linkDocument(group.slug, id, title, url) }
    }
    if (deleting) ConfirmInventoryAction(
        R.string.move_to_trash, stringResource(R.string.trash_item_confirmation, item.name), mutation.busy, mutation.failure,
        close = { deleting = false }, confirm = { mutation.run(deleted) { api.moveToTrash(group.slug, id) } },
    )
    if (changingStatus) StatusEditor(
        item, item.purchaseCurrency.ifBlank { group.currency }, mutation.busy, mutation.failure, { changingStatus = false },
    ) { status, date, note, price ->
        mutation.run({ changingStatus = false; refresh() }) { api.changeStatus(group.slug, item, status, date, note, price) }
    }
    removingLink?.let { link ->
        ConfirmInventoryAction(
            R.string.unlink_document, stringResource(R.string.unlink_document_confirmation), mutation.busy, mutation.failure,
            close = { removingLink = null },
            confirm = { mutation.run({ removingLink = null; refresh() }) { api.unlinkDocument(group.slug, id, link.id) } },
        )
    }
}

@Composable
private fun BarButton(glyph: Glyph, label: Int, plain: Boolean, click: () -> Unit) {
    val colors = MaterialTheme.colorScheme
    IconButton(onClick = click, colors = if (plain) IconButtonDefaults.iconButtonColors() else
        IconButtonDefaults.iconButtonColors(containerColor = Color.Black.copy(alpha = 0.42f), contentColor = Color.White)) {
        GlyphIcon(glyph, description = stringResource(label), tint = if (plain) colors.onSurface else Color.White)
    }
}

@Composable
private fun PhotoStrip(
    item: Item, pictures: List<Attachment>, lastPhoto: String?, photos: Photos, modifier: Modifier = Modifier, beside: Boolean = false, open: (Int) -> Unit,
) {
    // The rest of the photos arrives after the cover, so the pager reads the current list.
    val current by rememberUpdatedState(pictures)
    // After the viewer closes, the page stays on the photo that was open there.
    val pager = key(lastPhoto) {
        rememberPagerState(pictures.indexOfFirst { it.id == lastPhoto }.coerceAtLeast(0)) { current.size }
    }
    BoxWithConstraints(modifier.fillMaxWidth()) {
        // On a low screen, such as a phone on its side, the name stays in view below the photo.
        val window = with(LocalDensity.current) { LocalWindowInfo.current.containerSize.height.toDp() }
        val height = if (beside) maxHeight else minOf(maxWidth * 0.86f, 400.dp, window * 0.5f)
        HorizontalPager(pager, Modifier.fillMaxWidth().height(height).background(MaterialTheme.colorScheme.surfaceContainer),
            key = { current.getOrNull(it)?.id ?: it }, beyondViewportPageCount = 1) { page ->
            val picture = current.getOrNull(page) ?: return@HorizontalPager
            val preview = photos.rememberPreview(picture, CoverSize.Detail)
            val sharp = photos.rememberOriginal(picture, page == pager.settledPage &&
                (photos.originalIsCheap() || picture.urls?.preview.isNullOrBlank()), 1440)
            val bitmap = sharp ?: preview
            Box(Modifier.fillMaxSize().clickable(onClickLabel = stringResource(R.string.open_photo)) { open(page) },
                contentAlignment = Alignment.Center) {
                if (bitmap != null) Image(
                    bitmap.asImageBitmap(), stringResource(R.string.photo_of, item.name), contentScale = ContentScale.Crop,
                    modifier = Modifier.fillMaxSize().sharedPhoto(photoKey(item.id, picture.id)).testTag("inventory-detail-photo"),
                ) else GlyphIcon(Glyph.Photo, Modifier.size(48.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
        // Keeps the system icons readable on a bright photo.
        if (!beside) Box(Modifier.fillMaxWidth().height(96.dp).background(
            Brush.verticalGradient(listOf(Color.Black.copy(alpha = 0.45f), Color.Transparent))))
        if (pictures.size > 1) Surface(
            Modifier.align(Alignment.BottomEnd).padding(12.dp), shape = CircleShape,
            color = Color.Black.copy(alpha = 0.6f), contentColor = Color.White,
        ) {
            Text("${pager.currentPage + 1} / ${pictures.size}", Modifier.padding(horizontal = 12.dp, vertical = 5.dp),
                style = MaterialTheme.typography.labelLarge)
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ItemHeading(item: Item, group: Group, area: Area?, places: List<Place>, openArea: (String) -> Unit) {
    val colors = MaterialTheme.colorScheme
    Column(Modifier.padding(start = 16.dp, end = 16.dp, top = 16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(item.name, style = MaterialTheme.typography.headlineSmall)
        val maker = listOf(item.brand, item.model).filter(String::isNotBlank).joinToString(" ")
        if (maker.isNotBlank()) Text(maker, style = MaterialTheme.typography.bodyLarge, color = colors.onSurfaceVariant)
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            AssistChip(
                onClick = { area?.let { openArea(it.id) } }, enabled = area != null,
                label = { Text(area?.let { areaName(it, places) } ?: stringResource(R.string.unassigned)) },
                leadingIcon = { GlyphIcon(Glyph.Place, Modifier.size(18.dp)) },
            )
            if (item.asset.isNotBlank()) AssistChip(onClick = {}, enabled = false, label = { Text(item.asset, color = colors.onSurface) },
                leadingIcon = { GlyphIcon(Glyph.Tag, Modifier.size(18.dp), tint = colors.onSurfaceVariant) })
        }
        val status = ItemStatus.entries.firstOrNull { it.code == item.status && it != ItemStatus.InUse }
        if (status != null) {
            val price = item.salePrice.takeIf(String::isNotBlank)?.let { money(it, item.purchaseCurrency.ifBlank { group.currency }) }
            val date = item.statusDate.takeIf(String::isNotBlank)?.let { trackingDate(it) }
            Text(listOfNotNull(stringResource(status.label), date, price).joinToString(" · "),
                style = MaterialTheme.typography.titleSmall, color = colors.primary)
            if (item.statusNote.isNotBlank()) Text(item.statusNote, color = colors.onSurfaceVariant)
        }
    }
}

@Composable
internal fun Notice(
    glyph: Glyph, text: String, action: String? = null, enabled: Boolean = true,
    modifier: Modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp), click: () -> Unit = {},
) {
    Surface(modifier.fillMaxWidth(), shape = MaterialTheme.shapes.medium,
        color = MaterialTheme.colorScheme.secondaryContainer) {
        Row(Modifier.padding(start = 14.dp, end = 6.dp).heightIn(min = 52.dp), verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            GlyphIcon(glyph)
            Text(text, Modifier.weight(1f).padding(vertical = 10.dp), style = MaterialTheme.typography.bodyMedium)
            if (action != null) TextButton(onClick = click, enabled = enabled) { Text(action) }
        }
    }
}

@Composable
private fun CareEntry(entry: CareRecord, group: Group, openLink: (String) -> Unit, choose: (CareStep) -> Unit) {
    val edit = CareStep(entry.kind, entry.record)
    CareRow(entry, group.canWrite,
        open = { if (entry.kind == CareKind.Supply) openLink(entry.record.text("url")) else choose(edit) },
        finish = { choose(if (entry.kind == CareKind.Supply) edit else edit.copy(finishing = true)) })
}

@Composable
private fun ItemWarranty(item: Item, extras: ItemExtras?, retry: () -> Unit) {
    val warranty = warrantyState(item)
    if (warranty != null) ListItem(
        headlineContent = { Text(stringResource(warranty.label)) },
        supportingContent = {
            Column {
                Text(stringResource(R.string.warranty_until, trackingDate(item.warrantyExpiresAt)),
                    color = if (warranty.warning) MaterialTheme.colorScheme.error else LocalContentColor.current)
                if (item.warrantyNotes.isNotBlank()) Text(item.warrantyNotes)
            }
        },
        leadingContent = { GlyphTile(Glyph.Shield) },
    )
    if (extras?.careFailed == true) Notice(Glyph.Info, stringResource(R.string.tracking_unavailable), stringResource(R.string.retry), click = retry)
}

internal fun money(value: String, code: String): String {
    val amount = value.toBigDecimalOrNull() ?: return "$value $code"
    return runCatching {
        NumberFormat.getCurrencyInstance().apply {
            currency = Currency.getInstance(code)
            if (amount.stripTrailingZeros().scale() <= 0) maximumFractionDigits = 0
        }.format(amount)
    }.getOrElse { "$value $code" }
}

@Composable
private fun ItemFacts(
    item: Item, group: Group, type: ItemType?, lookups: ItemLookups, message: SnackbarHostState, openLink: (String) -> Unit, openItem: (String) -> Unit,
) {
    val scope = rememberCoroutineScope()
    val clipboard = LocalClipboard.current
    val haptics = LocalHapticFeedback.current
    val copied = stringResource(R.string.copied)
    val resources = LocalResources.current
    val facts = buildList {
        fun add(label: Int, value: String) = add(resources.getString(label) to value)
        type?.let { add(R.string.filter_type, itemTypeLabel(it)) }
        if (item.count > 1) add(R.string.quantity_label, item.count.toString())
        add(R.string.serial_number, (listOf(item.serial) + item.extraSerials).filter(String::isNotBlank).joinToString("\n"))
        add(R.string.part_numbers, item.partNumbers.joinToString("\n"))
        add(R.string.purchase_price, item.purchasePrice.takeIf(String::isNotBlank)
            ?.let { money(it, item.purchaseCurrency.ifBlank { group.currency }) }.orEmpty())
        add(R.string.current_value, item.currentPrice.takeIf(String::isNotBlank)?.let { money(it, group.currency) }.orEmpty())
        add(R.string.purchase_date, item.purchaseDate.takeIf(String::isNotBlank)?.let { trackingDate(it) }.orEmpty())
        add(R.string.seller, lookups.sellers.firstOrNull { it.id == item.sellerId }?.text("name").orEmpty())
        add(R.string.web_tags, item.tags.joinToString(", ") { slug -> lookups.tagLabel(slug) })
        lookups.fields.forEach { field -> add(field.text("name") to customFieldText(field, item.customFields, lookups)) }
        item.urls.forEach { add(R.string.web_link, it) }
    }.filter { it.second.isNotBlank() }
    if (facts.isEmpty()) return
    SectionTitle(stringResource(R.string.item_facts))
    val linked = lookups.fields.filter { it.text("type") == "item_link" }.associate { it.text("name") to item.customFields.text(it.id) }
    facts.forEach { (name, value) ->
        val target = linked[name]
        val opens = value.isWebAddress() || !target.isNullOrBlank()
        Row(Modifier.fillMaxWidth().combinedClickable(onLongClickLabel = stringResource(R.string.copy), onLongClick = {
            haptics.performHapticFeedback(HapticFeedbackType.LongPress)
            scope.launch {
                clipboard.setClipEntry(ClipEntry(ClipData.newPlainText(name, value)))
                message.showSnackbar(copied)
            }
        }) {
            if (!target.isNullOrBlank()) openItem(target) else if (opens) openLink(value)
        }.padding(horizontal = 16.dp, vertical = if (opens) 12.dp else 7.dp), horizontalArrangement = Arrangement.spacedBy(16.dp)) {
            Text(name, Modifier.weight(0.42f), style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
            Text(if (value.isWebAddress()) value.substringAfter("://").trimEnd('/') else value, Modifier.weight(0.58f),
                style = MaterialTheme.typography.bodyMedium, color = if (opens) MaterialTheme.colorScheme.primary else Color.Unspecified)
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun PhotoTiles(pictures: List<Attachment>, photos: Photos, open: (Int) -> Unit) {
    FlowRow(Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, bottom = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        pictures.forEachIndexed { index, picture ->
            Box(Modifier.clickable(onClickLabel = stringResource(R.string.open_photo)) { open(index) }) {
                Thumbnail(photos.rememberPreview(picture, CoverSize.Tile), Glyph.Photo, 84.dp)
            }
        }
    }
}

@Composable
internal fun AttachmentRow(
    file: Attachment, photos: Photos, hold: (() -> Unit)? = null, picked: Boolean? = null, menu: (@Composable () -> Unit)? = null,
    owner: (() -> Unit)? = null, open: () -> Unit,
) {
    ListItem(
        headlineContent = { Text(file.title, maxLines = 2, overflow = TextOverflow.Ellipsis) },
        supportingContent = {
            Column {
                Text(fileKind(file))
                OwnerLine(file, owner)
            }
        },
        leadingContent = {
            Box {
                Thumbnail(photos.rememberPreview(file, CoverSize.Row), when {
                    file.category == "invoices" -> Glyph.Receipt
                    file.isPhoto -> Glyph.Photo
                    else -> Glyph.Document
                }, 48.dp)
                if (picked != null) PickMark(picked, Modifier.align(Alignment.BottomEnd).offset(4.dp, 4.dp))
            }
        },
        trailingContent = menu,
        colors = ListItemDefaults.colors(containerColor = if (picked == true) MaterialTheme.colorScheme.secondaryContainer
            else MaterialTheme.colorScheme.surface),
        modifier = Modifier.testTag("inventory-attachment-row").combinedClickable(onLongClick = hold, onClick = open),
    )
}

/** A file as a picture with its name and the thing it belongs to below. */
@Composable
internal fun FileTile(
    file: Attachment, photos: Photos, picked: Boolean?, hold: (() -> Unit)?, owner: (() -> Unit)?, menu: (() -> Unit)?, open: () -> Unit,
) {
    val colors = MaterialTheme.colorScheme
    val shape = RoundedCornerShape(14.dp)
    Column(
        Modifier.testTag("file-tile").semantics { selected = picked == true }.clip(shape)
            .background(if (picked == true) colors.secondaryContainer else colors.surface).pressable(open, hold).padding(bottom = 6.dp),
    ) {
        Box(Modifier.fillMaxWidth().aspectRatio(1f).clip(shape).background(colors.surfaceContainer), contentAlignment = Alignment.Center) {
            val photo = photos.rememberPreview(file, CoverSize.Tile)
            if (photo != null) Image(photo.asImageBitmap(), null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
            else Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                GlyphIcon(if (file.isPhoto) Glyph.Photo else Glyph.Document, Modifier.size(36.dp), tint = colors.onSurfaceVariant)
                if (!file.isPhoto) Text(fileKind(file), style = MaterialTheme.typography.labelMedium, color = colors.onSurfaceVariant)
            }
            if (picked != null) PickMark(picked, Modifier.align(Alignment.TopEnd).padding(6.dp))
            else if (menu != null) Box(Modifier.align(Alignment.TopEnd).size(44.dp).clickable(onClick = menu), contentAlignment = Alignment.Center) {
                Box(Modifier.size(28.dp).clip(CircleShape).background(colors.surface.copy(alpha = 0.82f)), contentAlignment = Alignment.Center) {
                    GlyphIcon(Glyph.More, Modifier.size(18.dp), stringResource(R.string.attachment_actions))
                }
            }
        }
        Text(file.title, Modifier.padding(start = 4.dp, end = 4.dp, top = 6.dp), style = MaterialTheme.typography.labelLarge,
            maxLines = 1, overflow = TextOverflow.Ellipsis)
        OwnerLine(file, owner, Modifier.padding(horizontal = 4.dp))
    }
}

/** The item or the place a file belongs to. A tap on it opens it. */
@Composable
private fun OwnerLine(file: Attachment, open: (() -> Unit)?, modifier: Modifier = Modifier) {
    val first = file.owners.firstOrNull() ?: return
    val more = file.owners.size - 1
    Row(modifier.then(if (open == null) Modifier else Modifier.clickable(onClickLabel = stringResource(R.string.open_named, first.name), onClick = open)),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        GlyphIcon(first.glyph, Modifier.size(14.dp), tint = MaterialTheme.colorScheme.primary)
        Text(first.name, Modifier.weight(1f, fill = false), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.primary,
            maxLines = 1, overflow = TextOverflow.Ellipsis)
        if (more > 0) Text("+$more", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.primary)
    }
}

internal val AttachmentLink.glyph get() = if (entityType == "commodity") Glyph.Box else Glyph.Place

@Composable
internal fun fileKind(file: Attachment): String = when {
    file.isPhoto -> stringResource(R.string.photo_file_name)
    file.isPdf -> "PDF"
    file.isText -> stringResource(R.string.text_file)
    else -> file.title.substringAfterLast('.', "").takeIf { it.length in 1..5 }?.uppercase() ?: stringResource(R.string.document_file_name)
}
