package uk.vojt.denis.inventario

import android.app.Activity
import android.graphics.Bitmap
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import androidx.compose.animation.*
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animate
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import java.io.File
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlin.math.sqrt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import me.saket.telephoto.zoomable.DoubleClickToZoomListener
import me.saket.telephoto.zoomable.ZoomSpec
import me.saket.telephoto.zoomable.ZoomableContentLocation
import me.saket.telephoto.zoomable.rememberZoomableState
import me.saket.telephoto.zoomable.zoomable

/** Files opened together: the photos and documents of an item, or the list the user tapped. */
internal class ViewedFiles(val files: List<Attachment>, val start: Int, val item: Item? = null) {
    /** The file on the screen when the viewer closes. */
    var last: String? = null
}

private val Paper = Color(0xFF17181A)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun FileViewer(
    viewed: ViewedFiles, group: Group, api: InventoryApi, photos: Photos, message: SnackbarHostState,
    close: () -> Unit, openOwner: (AttachmentLink) -> Unit, changed: () -> Unit,
) {
    val context = LocalContext.current
    val resources = LocalResources.current
    val scope = rememberCoroutineScope()
    val files = viewed.files
    val pager = rememberPagerState(viewed.start.coerceIn(files.indices)) { files.size }
    var controls by remember { mutableStateOf(true) }
    var hidden by remember { mutableStateOf(false) }
    // Another file starts at rest, also one that cannot be shown.
    LaunchedEffect(pager.settledPage) { if (hidden) { controls = true; hidden = false } }
    var menu by remember { mutableStateOf(false) }
    var removing by remember { mutableStateOf<Attachment?>(null) }
    var working by remember { mutableStateOf(false) }
    val mutation = rememberMutation()
    val saving = rememberFileSaver(message)
    val current = files[pager.currentPage]
    val drag = remember { Animatable(0f) }
    val height = LocalView.current.height.coerceAtLeast(1)
    val away = (abs(drag.value) / height * 2.5f).coerceIn(0f, 1f)
    SystemBars(visible = controls)
    LaunchedEffect(current.id) { if (!current.isPhoto) controls = true }
    SideEffect { viewed.last = current.id }

    fun hand(action: suspend (File) -> Unit) {
        if (working) return
        working = true
        scope.launch {
            try {
                attempt({ code ->
                    scope.launch { message.showSnackbar(resources.getString(if (code == Failure.Missing) R.string.error_open else code.message())) }
                }) { action(photos.original(current)) }
            } finally { working = false }
        }
    }
    Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.surface)
        .background((if (current.isPhoto) Color.Black else Paper).copy(alpha = 1f - away)).testTag("file-viewer")) {
        HorizontalPager(pager, Modifier.fillMaxSize(), key = { files[it].id }, pageSpacing = 16.dp, beyondViewportPageCount = 1,
            userScrollEnabled = drag.value == 0f) { page ->
            val file = files[page]
            when {
                file.isPhoto -> PhotoPage(file, viewed.item, photos, page == pager.settledPage, { controls = !controls },
                    zoomed = { on ->
                        // Nothing covers an enlarged photo until it is tapped.
                        if (on && controls) { controls = false; hidden = true } else if (!on && hidden) { controls = true; hidden = false }
                    },
                    Modifier.graphicsLayer {
                        translationY = drag.value
                        val scale = 1f - away * 0.25f
                        scaleX = scale
                        scaleY = scale
                    },
                    drag = { delta -> scope.launch { drag.snapTo(drag.value + delta) } },
                    dropped = { velocity ->
                        if (abs(drag.value) > height / 7f || abs(velocity) > 3000f && abs(drag.value) > 40f) close()
                        else scope.launch { drag.animateTo(0f) }
                    })
                file.isPdf -> PdfPage(file, photos) { hand { openElsewhere(context, it, file) } }
                file.isText -> TextPage(file, photos) { hand { openElsewhere(context, it, file) } }
                else -> OtherPage(file, null) { hand { openElsewhere(context, it, file) } }
            }
        }
        AnimatedVisibility(controls && away < 0.05f, enter = fadeIn(), exit = fadeOut()) {
            Box(Modifier.fillMaxSize()) {
                TopAppBar(
                    title = {
                        Column {
                            Text(current.title, style = MaterialTheme.typography.titleMedium, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            if (files.size > 1) Text(stringResource(R.string.position, pager.currentPage + 1, files.size),
                                style = MaterialTheme.typography.bodySmall)
                        }
                    },
                    navigationIcon = {
                        IconButton(onClick = close) { GlyphIcon(Glyph.Back, description = stringResource(R.string.back)) }
                    },
                    actions = {
                        if (working || saving.busy) CircularProgressIndicator(Modifier.size(22.dp), color = Color.White, strokeWidth = 2.dp)
                        IconButton(onClick = { hand { shareFile(context, it, current) } }) {
                            GlyphIcon(Glyph.Share, description = stringResource(R.string.share))
                        }
                        Box {
                            IconButton(onClick = { menu = true }) {
                                GlyphIcon(Glyph.More, description = stringResource(R.string.attachment_actions))
                            }
                            DropdownMenu(menu, { menu = false }) {
                                // The page of an item opens its own files, so there the item is no news.
                                if (viewed.item == null) current.owners.forEach { owner ->
                                    DropdownMenuItem({ Text(stringResource(R.string.open_named, owner.name)) },
                                        leadingIcon = { GlyphIcon(owner.glyph) }, onClick = { menu = false; openOwner(owner) })
                                }
                                DropdownMenuItem({ Text(stringResource(R.string.save_to_device)) }, leadingIcon = { GlyphIcon(Glyph.Download) },
                                    onClick = {
                                        menu = false
                                        saving.save(current.fileName(), current.mime.ifBlank { "application/octet-stream" }) { output ->
                                            photos.original(current).inputStream().use { it.copyTo(output) }
                                        }
                                    })
                                DropdownMenuItem({ Text(stringResource(R.string.open_elsewhere)) }, leadingIcon = { GlyphIcon(Glyph.Arrow) },
                                    onClick = { menu = false; hand { openElsewhere(context, it, current) } })
                                val item = viewed.item
                                if (item != null && group.canWrite) {
                                    if (current.isPhoto && item.cover?.fileId != current.id) DropdownMenuItem(
                                        { Text(stringResource(R.string.set_cover)) }, leadingIcon = { GlyphIcon(Glyph.Star) }, onClick = {
                                            menu = false
                                            mutation.run({
                                                changed()
                                                scope.launch { message.showSnackbar(resources.getString(R.string.cover_set)) }
                                            }) { api.setCover(group.slug, item.id, current.id) }
                                        })
                                    DropdownMenuItem({ Text(stringResource(R.string.unlink_file)) }, leadingIcon = { GlyphIcon(Glyph.Unlink) },
                                        onClick = { menu = false; mutation.reset(); removing = current })
                                }
                            }
                        }
                    },
                    colors = TopAppBarDefaults.topAppBarColors(
                        containerColor = if (current.isPhoto) Color.Black.copy(alpha = 0.55f) else Paper, titleContentColor = Color.White,
                        navigationIconContentColor = Color.White, actionIconContentColor = Color.White,
                    ),
                )
                if (files.count(Attachment::isPhoto) > 1 && current.isPhoto) Filmstrip(files, pager.currentPage, photos,
                    Modifier.align(Alignment.BottomCenter)) { scope.launch { pager.animateScrollToPage(it) } }
            }
        }
    }
    removing?.let { file ->
        ConfirmInventoryAction(
            R.string.unlink_file, stringResource(R.string.unlink_file_confirmation), mutation.busy, mutation.failure,
            close = { removing = null },
            confirm = {
                mutation.run({ removing = null; changed(); close() }) {
                    file.links.filter { it.entityType == "commodity" && it.entityId == viewed.item?.id }.forEach {
                        try {
                            api.unlinkFile(group.slug, file.id, it.id)
                        } catch (error: AppError) {
                            if (error.failure != Failure.Missing) throw error
                        }
                    }
                }
            },
        )
    }
}

/** Hides the system bars together with the viewer's own controls. */
@Composable
private fun SystemBars(visible: Boolean) {
    val view = LocalView.current
    val window = (view.context as? Activity)?.window ?: return
    LightStatusBarIcons(onPicture = true, full = true)
    LaunchedEffect(visible) {
        val bars = WindowCompat.getInsetsController(window, view)
        bars.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        if (visible) bars.show(WindowInsetsCompat.Type.systemBars()) else bars.hide(WindowInsetsCompat.Type.systemBars())
    }
    DisposableEffect(Unit) {
        onDispose { WindowCompat.getInsetsController(window, view).show(WindowInsetsCompat.Type.systemBars()) }
    }
}

@Composable
private fun PhotoPage(
    file: Attachment, item: Item?, photos: Photos, settled: Boolean, tap: () -> Unit, zoomed: (Boolean) -> Unit, modifier: Modifier,
    drag: (Float) -> Unit, dropped: (Float) -> Unit,
) {
    var failure by remember { mutableStateOf<Failure?>(null) }
    val preview = photos.rememberPreview(file, CoverSize.Detail)
    val original = photos.rememberOriginal(file, settled, 3200) { failure = it }
    val bitmap = original ?: preview
    if (bitmap == null) {
        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
            if (failure == null) CircularProgressIndicator(color = Color.White)
            else Text(stringResource(failure!!.message()), Modifier.padding(32.dp), color = Color.White)
        }
        return
    }
    ZoomablePhoto(bitmap, file.title, settled, tap, zoomed, modifier, Modifier.sharedPhoto(item?.let { photoKey(it.id, file.id) }), drag, dropped)
}

/** A photo that follows the fingers: the point between them stays where it is, and an enlarged photo moves in every direction. */
@Composable
internal fun ZoomablePhoto(
    bitmap: Bitmap, title: String, settled: Boolean, tap: () -> Unit, zoomed: (Boolean) -> Unit, frame: Modifier, image: Modifier,
    drag: (Float) -> Unit, dropped: (Float) -> Unit,
) = BoxWithConstraints(Modifier.fillMaxSize()) {
    // Both limits count from the size at which the whole photo is on the screen, whatever the size of its file.
    val zoom = rememberZoomableState(ZoomSpec(maxZoomFactor = 8f))
    val ratio = bitmap.width.toFloat() / bitmap.height
    val width = minOf(maxWidth, maxHeight * ratio)
    // An enlarged photo has to cover the place it takes when it is not enlarged, and not the whole screen. Otherwise a wide photo on
    // a tall screen would stay in the middle, and its top and bottom could not be moved.
    val margins = PaddingValues(horizontal = (maxWidth - width) / 2, vertical = (maxHeight - width / ratio) / 2)
    LaunchedEffect(bitmap, margins) {
        zoom.contentPadding = margins
        zoom.setContentLocation(ZoomableContentLocation.scaledToFitAndCenterAligned(Size(bitmap.width.toFloat(), bitmap.height.toFloat())))
    }
    LaunchedEffect(settled) { if (!settled) zoom.resetZoom(animationSpec = androidx.compose.animation.core.snap()) }
    val resting = (zoom.zoomFraction ?: 0f) < 0.005f
    LaunchedEffect(settled, resting) { if (settled) zoomed(!resting) }
    Box(
        Modifier.fillMaxSize().testTag("zoomable-photo").draggable(rememberDraggableState(drag), Orientation.Vertical, enabled = resting,
            onDragStopped = { dropped(it) }).zoomable(zoom, onClick = { tap() }, onDoubleClick = DoubleClickToZoomListener.cycle(maxZoomFactor = 2.5f)),
        contentAlignment = Alignment.Center,
    ) {
        Box(frame.fillMaxSize(), contentAlignment = Alignment.Center) {
            Image(bitmap.asImageBitmap(), title, contentScale = ContentScale.Crop, modifier = Modifier.aspectRatio(ratio).then(image))
        }
    }
}

@Composable
private fun Filmstrip(files: List<Attachment>, current: Int, photos: Photos, modifier: Modifier, choose: (Int) -> Unit) {
    val state = rememberLazyListState()
    LaunchedEffect(current) { state.animateScrollToItem((current - 2).coerceAtLeast(0)) }
    Box(modifier.fillMaxWidth().background(Color.Black.copy(alpha = 0.55f)).navigationBarsPadding(), contentAlignment = Alignment.Center) {
        LazyRow(state = state, contentPadding = PaddingValues(12.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            itemsIndexed(files, key = { _, file -> file.id }) { index, file ->
                val shape = RoundedCornerShape(8.dp)
                Box(Modifier.size(52.dp).clip(shape).border(2.dp, if (index == current) Color.White else Color.Transparent, shape)
                    .clickable { choose(index) }, contentAlignment = Alignment.Center) {
                    val photo = photos.rememberPreview(file, CoverSize.Row)
                    if (photo != null) Image(photo.asImageBitmap(), file.title, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
                    else GlyphIcon(if (file.isPhoto) Glyph.Photo else Glyph.Document, tint = Color.White, description = file.title)
                }
            }
        }
    }
}

/** 48 MB for the picture of one page. The system refuses to draw one of 100 MB. */
private const val PAGE_PIXELS = 12_000_000f

/** Renders pages one at a time; the platform renderer allows a single open page. */
private class PdfPages(file: File) : AutoCloseable {
    private val descriptor = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
    private val renderer = try { PdfRenderer(descriptor) } catch (error: Exception) { descriptor.close(); throw error }
    private val turn = Mutex()
    private var closed = false
    val ratios = List(renderer.pageCount) { index -> renderer.openPage(index).use { it.width.toFloat() / it.height } }

    /** Draws a page [wanted] pixels wide, or narrower when the page is so long that its picture would not fit in memory. */
    suspend fun render(index: Int, wanted: Int): Bitmap? = withContext(Dispatchers.IO) {
        val width = minOf(wanted, sqrt(PAGE_PIXELS * ratios[index]).toInt()).coerceAtLeast(1)
        turn.withLock {
            if (closed) return@withLock null
            try {
                renderer.openPage(index).use { page ->
                    Bitmap.createBitmap(width, (width / ratios[index]).toInt().coerceAtLeast(1), Bitmap.Config.ARGB_8888).also {
                        it.eraseColor(android.graphics.Color.WHITE)
                        page.render(it, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                    }
                }
            } catch (_: OutOfMemoryError) {
                null
            }
        }
    }

    override fun close() {
        closed = true
        if (turn.tryLock()) {
            renderer.close()
            turn.unlock()
        }
    }
}

private sealed interface Opened<out T> {
    data object Waiting : Opened<Nothing>
    data class Ready<T>(val value: T) : Opened<T>
    data class Failed(val failure: Failure) : Opened<Nothing>
}

/** Pages of a document on the phone, below whatever takes [top] of the screen. */
@Composable
internal fun PdfPreview(file: File, top: androidx.compose.ui.unit.Dp, modifier: Modifier = Modifier) {
    val pages by produceState<PdfPages?>(null, file, file.lastModified()) { value = withContext(Dispatchers.IO) { PdfPages(file) } }
    val shown = pages
    DisposableEffect(shown) { onDispose { shown?.close() } }
    Box(modifier) { if (shown != null) PdfContent(shown, top) }
}

@Composable
private fun PdfPage(file: Attachment, photos: Photos, elsewhere: () -> Unit) {
    var document by remember(file.id) { mutableStateOf<Opened<PdfPages>>(Opened.Waiting) }
    LaunchedEffect(file.id) {
        attempt({ document = Opened.Failed(it) }) {
            val source = photos.original(file)
            document = Opened.Ready(withContext(Dispatchers.IO) { PdfPages(source) })
        }
    }
    val state = document
    DisposableEffect(state) { onDispose { (state as? Opened.Ready)?.value?.close() } }
    when (state) {
        Opened.Waiting -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = Color.White) }
        is Opened.Failed -> OtherPage(file, state.failure.takeIf { it != Failure.Unexpected }, elsewhere)
        is Opened.Ready -> PdfContent(state.value, WindowInsets.statusBars.asPaddingValues().calculateTopPadding() + 72.dp)
    }
}

/** A point of a page, in parts of its width and its height. It stays under the fingers while the pages grow. */
private class PagePoint(val page: Int, val x: Float, val y: Float)

@Composable
private fun PdfContent(pages: PdfPages, top: androidx.compose.ui.unit.Dp) = BoxWithConstraints(Modifier.fillMaxSize().testTag("pdf-pages")) {
    val list = rememberLazyListState()
    val scope = rememberCoroutineScope()
    var scale by remember { mutableFloatStateOf(1f) }
    /** The part of the pages' width that is in the middle of the screen. It stays there when the phone is turned. */
    var middle by remember { mutableFloatStateOf(0.5f) }
    var growing by remember { mutableStateOf<Job?>(null) }
    val width = maxWidth.coerceAtMost(900.dp)
    val screen = constraints.maxWidth.toFloat()
    val pixels = with(LocalDensity.current) { width.toPx() }
    val edge = with(LocalDensity.current) { 8.dp.toPx() }

    fun room(scale: Float) = (pixels * scale - screen).coerceAtLeast(0f)
    fun left() = (middle * pixels * scale - screen / 2).coerceIn(0f, room(scale))
    fun moveTo(left: Float) { middle = (left.coerceIn(0f, room(scale)) + screen / 2) / (pixels * scale) }
    fun start(scale: Float) = ((screen - pixels * scale) / 2).coerceAtLeast(0f) + edge
    fun paper(scale: Float) = pixels * scale - edge * 2
    fun pointAt(place: Offset): PagePoint? {
        val y = place.y + list.layoutInfo.viewportStartOffset
        val page = list.layoutInfo.visibleItemsInfo.run { lastOrNull { it.offset <= y } ?: firstOrNull() } ?: return null
        return PagePoint(page.index, (left() + place.x - start(scale)) / paper(scale), (y - page.offset) / page.size)
    }
    /** Several of these can come before the pages are laid out again, so nothing here is read from the layout of the pages. */
    fun zoomTo(wanted: Float, point: PagePoint, place: Offset) {
        scale = wanted.coerceIn(1f, 4f)
        moveTo(point.x * paper(scale) + start(scale) - place.x)
        val below = point.y * paper(scale) / pages.ratios[point.page]
        list.requestScrollToItem(point.page, (below - place.y - list.layoutInfo.viewportStartOffset).roundToInt())
    }
    val sideways = rememberScrollableState { delta ->
        val before = left()
        moveTo(before - delta)
        before - left()
    }
    // Rendering follows the zoom in steps, so text stays sharp without a render per frame.
    val sharpness = if (scale > 2.4f) 3 else if (scale > 1.2f) 2 else 1
    LazyColumn(
        Modifier.fillMaxSize().pointerInput(pages, screen) {
            detectTapGestures(onDoubleTap = { at ->
                val point = pointAt(at) ?: return@detectTapGestures
                growing?.cancel()
                growing = scope.launch { animate(scale, if (scale > 1.2f) 1f else 2.2f) { value, _ -> zoomTo(value, point, at) } }
            })
        }.pointerInput(pages, screen) {
            awaitEachGesture {
                awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
                var held: PagePoint? = null
                var fingers = 0
                do {
                    val event = awaitPointerEvent(PointerEventPass.Initial)
                    val down = event.changes.count { it.pressed && it.previousPressed }
                    if (down > 1) {
                        growing?.cancel()
                        if (down != fingers) held = pointAt(event.calculateCentroid(useCurrent = false))
                        held?.let { zoomTo(scale * event.calculateZoom(), it, event.calculateCentroid()) }
                        event.changes.forEach { it.consume() }
                    }
                    fingers = down
                } while (event.changes.any { it.pressed })
            }
        }.scrollable(sideways, Orientation.Horizontal).clipToBounds().layout { measurable, constraints ->
            val content = measurable.measure(constraints.copy(maxWidth = maxOf(constraints.maxWidth, (pixels * scale).roundToInt())))
            layout(constraints.maxWidth, content.height) { content.place(-left().roundToInt(), 0) }
        }, list, horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp),
        contentPadding = PaddingValues(top = top,
            bottom = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding() + 24.dp),
    ) {
        itemsIndexed(pages.ratios) { index, ratio ->
            val image by produceState<Bitmap?>(null, pages, index, sharpness, pixels) {
                value = pages.render(index, (pixels * sharpness).roundToInt().coerceAtMost(3600)) ?: value
            }
            Box(Modifier.width(width * scale).padding(horizontal = 8.dp), contentAlignment = Alignment.Center) {
                Box(Modifier.fillMaxWidth().aspectRatio(ratio).background(Color.White)) {
                    image?.let {
                        Image(it.asImageBitmap(), stringResource(R.string.page_number, index + 1), Modifier.fillMaxSize(),
                            contentScale = ContentScale.FillBounds)
                    }
                }
            }
        }
    }
    Box(Modifier.align(Alignment.BottomCenter).fillMaxWidth().windowInsetsBottomHeight(WindowInsets.tappableElement).background(Paper))
    if (pages.ratios.size > 1) PageCounter(list, pages.ratios.size, Modifier.align(Alignment.BottomCenter))
}

@Composable
private fun PageCounter(list: LazyListState, count: Int, modifier: Modifier) {
    val page by remember {
        derivedStateOf {
            val info = list.layoutInfo
            val middle = info.viewportSize.height / 2
            (info.visibleItemsInfo.lastOrNull { it.offset <= middle }?.index ?: 0) + 1
        }
    }
    Surface(modifier.navigationBarsPadding().padding(16.dp), shape = CircleShape, color = Color.Black.copy(alpha = 0.7f),
        contentColor = Color.White) {
        Text("$page / $count", Modifier.padding(horizontal = 14.dp, vertical = 6.dp), style = MaterialTheme.typography.labelLarge)
    }
}

@Composable
private fun TextPage(file: Attachment, photos: Photos, elsewhere: () -> Unit) {
    var text by remember(file.id) { mutableStateOf<Opened<String>>(Opened.Waiting) }
    LaunchedEffect(file.id) {
        attempt({ text = Opened.Failed(it) }) {
            val source = photos.original(file)
            text = Opened.Ready(withContext(Dispatchers.IO) {
                source.reader().use { reader -> CharArray(400_000).let { String(it, 0, reader.read(it).coerceAtLeast(0)) } }
            })
        }
    }
    when (val state = text) {
        Opened.Waiting -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = Color.White) }
        is Opened.Failed -> OtherPage(file, state.failure, elsewhere)
        is Opened.Ready -> SelectionContainer {
            Text(state.value, Modifier.fillMaxSize().verticalScroll(rememberScrollState()).systemBarsPadding()
                .padding(top = 72.dp, start = 16.dp, end = 16.dp, bottom = 24.dp),
                color = Color.White, fontFamily = FontFamily.Monospace, style = MaterialTheme.typography.bodyMedium)
        }
    }
}

/** A format Android cannot show by itself. */
@Composable
private fun OtherPage(file: Attachment, failure: Failure?, elsewhere: () -> Unit) {
    Column(Modifier.fillMaxSize().padding(32.dp), horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(16.dp, Alignment.CenterVertically)) {
        GlyphTile(Glyph.Document, 88.dp, 44.dp)
        Text(file.title, color = Color.White, style = MaterialTheme.typography.titleMedium)
        Text(stringResource(failure?.message() ?: R.string.no_preview), color = Color.White.copy(alpha = 0.8f),
            style = MaterialTheme.typography.bodyMedium)
        Button(onClick = elsewhere) { Text(stringResource(R.string.open_elsewhere)) }
    }
}
