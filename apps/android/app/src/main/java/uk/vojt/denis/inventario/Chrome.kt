package uk.vojt.denis.inventario

import android.net.ConnectivityManager
import android.net.Network
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibilityScope
import androidx.compose.animation.ExperimentalSharedTransitionApi
import androidx.compose.animation.SharedTransitionScope
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.*
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyGridItemSpanScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.material3.pulltorefresh.PullToRefreshDefaults
import androidx.compose.material3.pulltorefresh.rememberPullToRefreshState
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.launch

internal val BottomBarHeight = 64.dp

/** Space at the bottom that the system bar and the app's own bar take from a screen. */
internal val LocalBottomSpace = compositionLocalOf { WindowInsets(0) }

@OptIn(ExperimentalSharedTransitionApi::class)
internal val LocalSharedScope = compositionLocalOf<SharedTransitionScope?> { null }
internal val LocalPane = compositionLocalOf<AnimatedVisibilityScope?> { null }

internal fun photoKey(item: String, file: String) = "photo/$item/$file"

/** Lets a picture fly between the list, the item page and the viewer. */
@OptIn(ExperimentalSharedTransitionApi::class)
@Composable
internal fun Modifier.sharedPhoto(key: String?, corner: Dp = 0.dp): Modifier {
    val shared = LocalSharedScope.current
    val pane = LocalPane.current
    if (key == null || shared == null || pane == null) return clip(RoundedCornerShape(corner))
    return with(shared) {
        this@sharedPhoto.sharedElement(
            rememberSharedContentState(key), pane,
            clipInOverlayDuringTransition = OverlayClip(RoundedCornerShape(corner)),
        ).clip(RoundedCornerShape(corner))
    }
}

/** Whether the bar around a search field has the tone it takes on while rows pass under it. */
private val LocalBarTinted = compositionLocalOf { false }

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun AppScreen(
    title: @Composable () -> Unit,
    modifier: Modifier = Modifier,
    back: (() -> Unit)? = null,
    close: Boolean = false,
    actions: @Composable RowScope.() -> Unit = {},
    fab: @Composable () -> Unit = {},
    hidesOnScroll: Boolean = back == null,
    atTop: (() -> Boolean)? = null,
    shown: Any? = null,
    fill: Boolean = back == null,
    below: @Composable () -> Unit = {},
    content: @Composable (PaddingValues) -> Unit,
) = BoxWithConstraints(modifier) {
    // A page that does not fill a wide window keeps its rows short and stands in the middle.
    val side = if (fill) 0.dp else ((maxWidth - 720.dp) / 2).coerceAtLeast(0.dp)
    val behavior = if (hidesOnScroll) TopAppBarDefaults.enterAlwaysScrollBehavior()
    else TopAppBarDefaults.pinnedScrollBehavior()
    val colors = MaterialTheme.colorScheme
    // A jump to the start of the list is not a scroll gesture, so the bar has to be brought back here.
    if (atTop != null) LaunchedEffect(behavior) {
        snapshotFlow(atTop).filter { it }.collect {
            animate(behavior.state.heightOffset, 0f) { value, _ -> behavior.state.heightOffset = value }
        }
    }
    // Neither is a change of what the page shows.
    LaunchedEffect(shown) { behavior.state.heightOffset = 0f }
    val start by rememberUpdatedState(atTop)
    val covering by remember(behavior) { derivedStateOf { start?.invoke()?.not() ?: (behavior.state.overlappedFraction > 0.01f) } }
    // A bar that stays gets a tone of its own while rows pass under it, together with what is below it.
    val tone by animateColorAsState(if (covering && !hidesOnScroll) colors.surfaceContainer else colors.surface, label = "bar")
    Scaffold(
        modifier = Modifier.nestedScroll(behavior.nestedScrollConnection),
        containerColor = colors.surface,
        contentWindowInsets = LocalBottomSpace.current.add(WindowInsets(left = side, right = side)),
        floatingActionButton = fab,
        topBar = {
            // What is below the bar stays when the bar hides.
            Column(Modifier.drawBehind { drawRect(tone) }) {
            CompositionLocalProvider(LocalBarTinted provides (covering && !hidesOnScroll)) { TopAppBar(
                title = title, actions = actions, scrollBehavior = behavior,
                windowInsets = TopAppBarDefaults.windowInsets.add(WindowInsets(left = side, right = side)),
                navigationIcon = {
                    if (back != null) IconButton(onClick = back) {
                        GlyphIcon(if (close) Glyph.Close else Glyph.Back,
                            description = stringResource(if (close) R.string.close else R.string.back))
                    }
                },
                colors = TopAppBarDefaults.topAppBarColors(
                    containerColor = Color.Transparent, scrolledContainerColor = Color.Transparent,
                ),
            ) }
            below()
            }
        },
        content = content,
    )
}

@Composable
internal fun ScreenTitle(text: String) = Text(text, maxLines = 1, overflow = TextOverflow.Ellipsis)

/** The background that the system's navigation buttons need. The gesture bar does not take space from the content. */
@Composable
internal fun BoxScope.SystemButtonStrip() = Box(Modifier.align(Alignment.BottomCenter).fillMaxWidth()
    .windowInsetsBottomHeight(WindowInsets.tappableElement).background(MaterialTheme.colorScheme.surface.copy(alpha = 0.92f)))

/** The padding of a list that ends with room for the button floating above it. */
@Composable
internal fun PaddingValues.withButton(): PaddingValues {
    val direction = LocalLayoutDirection.current
    return PaddingValues(calculateStartPadding(direction), calculateTopPadding(), calculateEndPadding(direction), calculateBottomPadding() + 88.dp)
}

/** Whether the phone's text size is so large that things which normally stand side by side need a line each. */
internal val Density.largeText get() = fontScale >= LARGE_TEXT
private const val LARGE_TEXT = 1.3f

/** One column of rows on a phone, more of them on a wide screen. */
internal val RowColumns = GridCells.Adaptive(340.dp)

/** A phone on its side: a wide window with little height, where low cards show more items at once. */
internal val lowCards @Composable get() = with(LocalDensity.current) {
    !largeText && LocalWindowInfo.current.containerSize.height.toDp() < 480.dp
}

/** Item cards of a wide screen. */
private val CardWidth @Composable get() = if (LocalDensity.current.largeText) 440.dp else if (lowCards) 260.dp else 320.dp
internal val CardColumns @Composable get() = GridCells.Adaptive(CardWidth)
internal val CardGap = 10.dp
internal val CardHeight @Composable get() = cardHeight(LocalDensity.current.fontScale, lowCards)
internal val CardPhotoWidth @Composable get() = if (LocalDensity.current.largeText) 156.dp else if (lowCards) 104.dp else 132.dp

/** Room for the padding of a card and its lines of text: the name in two lines, or in one on a low card, the place, the label, and the value. */
internal fun cardHeight(fontScale: Float, low: Boolean): Dp =
    maxOf(22.dp + (if (low) 80.dp else 104.dp) * fontScale, if (fontScale >= LARGE_TEXT) 184.dp else if (low) 104.dp else 132.dp)

/** Three photos in a row on a phone, and larger ones where there is room or where the text below them is large. Never fewer than two. */
internal data class PhotoGrid(private val low: Boolean) : GridCells {
    override fun Density.calculateCrossAxisCellSizes(availableSize: Int, spacing: Int): List<Int> {
        val wanted = if ((low || availableSize < 520.dp.roundToPx()) && !largeText) 108.dp else 156.dp
        val least = wanted.roundToPx().coerceAtMost((availableSize - spacing) / 2).coerceAtLeast(1)
        return with(GridCells.Adaptive(least.toDp())) { calculateCrossAxisCellSizes(availableSize, spacing) }
    }
}
internal val PhotoColumns @Composable get() = PhotoGrid(lowCards)
internal val FullRow: LazyGridItemSpanScope.() -> GridItemSpan = { GridItemSpan(maxLineSpan) }

/** Pull to refresh with its spinner below the app bar. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun Refreshable(
    refreshing: Boolean, refresh: () -> Unit, top: Dp, modifier: Modifier = Modifier, content: @Composable BoxScope.() -> Unit,
) {
    val state = rememberPullToRefreshState()
    val haptics = LocalHapticFeedback.current
    PullToRefreshBox(
        isRefreshing = refreshing, state = state, modifier = modifier,
        onRefresh = {
            haptics.performHapticFeedback(HapticFeedbackType.GestureThresholdActivate)
            refresh()
        },
        indicator = {
            PullToRefreshDefaults.Indicator(state, refreshing, Modifier.align(Alignment.TopCenter).padding(top = top))
        },
        content = content,
    )
}

/** The search field that takes the place of an app bar title. */
@Composable
internal fun SearchPill(
    value: String, change: (String) -> Unit, placeholder: String, gap: Dp = 12.dp, ready: Boolean = false, trailing: @Composable RowScope.() -> Unit = {},
) {
    val colors = MaterialTheme.colorScheme
    val focus = LocalFocusManager.current
    val field = remember { FocusRequester() }
    val fill by animateColorAsState(if (LocalBarTinted.current) colors.surface else colors.surfaceContainerHigh, label = "field")
    // A field that was opened by a tap is ready to type in.
    if (ready) LaunchedEffect(Unit) { runCatching { field.requestFocus() } }
    Surface(
        Modifier.fillMaxWidth().padding(end = gap).height(52.dp), shape = CircleShape, color = fill,
    ) {
        Row(Modifier.padding(start = 16.dp, end = 4.dp), verticalAlignment = Alignment.CenterVertically) {
            GlyphIcon(Glyph.Search, tint = colors.onSurfaceVariant)
            BasicTextField(
                value, change, singleLine = true, cursorBrush = SolidColor(colors.primary),
                textStyle = MaterialTheme.typography.bodyLarge.copy(color = colors.onSurface),
                keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                keyboardActions = KeyboardActions(onSearch = { focus.clearFocus() }),
                modifier = Modifier.weight(1f).fillMaxHeight().focusRequester(field).testTag("search").semantics { contentDescription = placeholder },
                decorationBox = { input ->
                    Box(Modifier.padding(horizontal = 12.dp), contentAlignment = Alignment.CenterStart) {
                        if (value.isEmpty()) Text(placeholder, style = MaterialTheme.typography.bodyLarge,
                            color = colors.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        input()
                    }
                },
            )
            if (value.isNotEmpty()) IconButton(onClick = { change("") }) {
                GlyphIcon(Glyph.Close, description = stringResource(R.string.clear_search))
            }
            trailing()
        }
    }
}

/** What a list offers beside its search: how it looks, and picking several entries. */
@Composable
internal fun ListMenu(shape: ListShape, choose: (() -> Unit)?, archive: (() -> Unit)? = null, more: List<PlaceAction> = emptyList()) {
    var open by remember { mutableStateOf(false) }
    Box {
        IconButton({ open = true }) { GlyphIcon(Glyph.More, description = stringResource(R.string.more_actions)) }
        DropdownMenu(open, { open = false }) {
            Text(stringResource(R.string.list_view), Modifier.padding(horizontal = 12.dp, vertical = 8.dp).semantics { heading() },
                style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            listOf(false to R.string.view_as_list, true to R.string.view_as_tiles).forEach { (tiles, label) ->
                val chosen = shape.tiles == tiles
                DropdownMenuItem({ Text(stringResource(label)) }, { open = false; shape.choose(tiles) }, Modifier.semantics { selected = chosen },
                    leadingIcon = { GlyphIcon(if (tiles) Glyph.Grid else Glyph.List) },
                    trailingIcon = if (chosen) { { GlyphIcon(Glyph.Check) } } else null)
            }
            if (choose != null || archive != null) HorizontalDivider()
            if (choose != null) DropdownMenuItem({ Text(stringResource(R.string.choose_several)) }, { open = false; choose() },
                leadingIcon = { GlyphIcon(Glyph.Select) })
            if (archive != null) DropdownMenuItem({ Text(stringResource(R.string.archive)) }, { open = false; archive() },
                leadingIcon = { GlyphIcon(Glyph.Archive) })
            if (more.isNotEmpty()) HorizontalDivider()
            more.forEach { action ->
                DropdownMenuItem({ Text(stringResource(action.label)) }, { open = false; action.run() }, leadingIcon = { GlyphIcon(action.glyph) })
            }
        }
    }
}

/**
 * A sheet over the page. It cannot be dismissed while it is [busy], so that the person sees the answer of the server. Material hides a sheet
 * before it calls onDismissRequest, and a hidden sheet still takes every tap. So a check in [dismiss] comes too late, and each caller has to
 * say whether its sheet is busy.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun AppSheet(dismiss: () -> Unit, title: String?, busy: Boolean, content: @Composable ColumnScope.() -> Unit) {
    val working by rememberUpdatedState(busy)
    // The state is made anew for another function, and the sheet would slide in again.
    val mayHide = remember { { value: SheetValue -> value != SheetValue.Hidden || !working } }
    val state = rememberModalBottomSheetState(skipPartiallyExpanded = true, confirmValueChange = mayHide)
    val scope = rememberCoroutineScope()
    ModalBottomSheet(
        onDismissRequest = { if (!working) dismiss() }, sheetState = state, containerColor = MaterialTheme.colorScheme.surfaceContainerLow,
    ) {
        // Without this, the back gesture makes the sheet smaller and leaves it so.
        BackHandler(busy) {}
        // The work can begin while the sheet is on its way out. The way back must not be cancelled when the work ends: Material leaves a new
        // height of the content to the animation that runs, so without it the last rows stay below the edge of the screen.
        LaunchedEffect(busy) { if (busy && state.hasExpandedState && state.targetValue == SheetValue.Hidden) scope.launch { state.show() } }
        if (title != null) Text(title, Modifier.padding(start = 24.dp, end = 24.dp, bottom = 12.dp).semantics { heading() },
            style = MaterialTheme.typography.titleLarge)
        content()
        Spacer(Modifier.height(8.dp))
    }
}

@Composable
internal fun SheetAction(
    glyph: Glyph, label: String, description: String? = null, danger: Boolean = false, enabled: Boolean = true,
    edge: androidx.compose.ui.unit.Dp = 24.dp, click: () -> Unit,
) {
    val tint = if (danger) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurface
    ListItem(
        headlineContent = { Text(label, color = tint) },
        supportingContent = description?.let { { Text(it) } },
        leadingContent = { GlyphIcon(glyph, tint = if (danger) tint else MaterialTheme.colorScheme.primary) },
        modifier = Modifier.clickable(enabled = enabled, onClick = click).padding(horizontal = edge - 16.dp),
        colors = ListItemDefaults.colors(containerColor = Color.Transparent),
    )
}

internal data class Choice(val key: String, val label: String, val glyph: Glyph? = null, val description: String? = null)

@Composable
internal fun ChoiceRow(choice: Choice, chosen: Boolean, indent: Boolean = false, enabled: Boolean = true, click: () -> Unit) {
    val colors = MaterialTheme.colorScheme
    ListItem(
        headlineContent = { Text(choice.label) },
        supportingContent = choice.description?.let { { Text(it) } },
        leadingContent = choice.glyph?.let { { GlyphIcon(it, tint = if (chosen) colors.primary else colors.onSurfaceVariant) } },
        trailingContent = if (chosen) { { GlyphIcon(Glyph.Check, tint = colors.primary) } } else null,
        modifier = Modifier.semantics { selected = chosen }.clickable(enabled = enabled, onClick = click)
            .padding(start = if (indent) 20.dp else 8.dp, end = 8.dp),
        colors = ListItemDefaults.colors(containerColor = Color.Transparent),
    )
}

/** [change] is the request that a choice sends while the sheet is open. Without it, [choose] closes the sheet. */
@Composable
internal fun ChoiceSheet(
    title: String, choices: List<Choice>, chosen: String?, dismiss: () -> Unit, change: Mutation? = null, choose: (String) -> Unit,
) {
    val busy = change?.busy == true
    AppSheet(dismiss, title, busy) {
        if (busy) LinearProgressIndicator(Modifier.fillMaxWidth().padding(horizontal = 24.dp))
        Box(Modifier.padding(horizontal = 24.dp)) { ErrorText(change?.failure) }
        LazyColumn { items(choices, key = Choice::key) { ChoiceRow(it, it.key == chosen, enabled = !busy) { choose(it.key) } } }
    }
}

/** Areas grouped by location. [extra] choices come first; their keys are passed to [choose] as they are. */
@Composable
internal fun AreaSheet(
    areas: List<Area>, places: List<Place>, extra: List<Choice>, chosen: String?, dismiss: () -> Unit, choose: (String) -> Unit,
) {
    AppSheet(dismiss, stringResource(R.string.area), busy = false) {
        LazyColumn {
            items(extra, key = Choice::key) { ChoiceRow(it, it.key == chosen) { choose(it.key) } }
            places.forEach { place ->
                val inside = areas.filter { it.locationId == place.id }
                if (inside.isNotEmpty()) {
                    if (places.size > 1) item(key = "place-${place.id}") { SectionLabel(place.name, 24.dp) }
                    items(inside, key = Area::id) { area ->
                        ChoiceRow(Choice(area.id, area.name, Glyph.Place), area.id == chosen) { choose(area.id) }
                    }
                }
            }
        }
    }
}

/** [edge] is the margin of the rows below: 16 dp on a screen, 24 dp in a sheet. */
@Composable
internal fun SectionLabel(text: String, edge: androidx.compose.ui.unit.Dp = 16.dp) = Text(
    text, Modifier.padding(start = edge, end = edge, top = 16.dp, bottom = 4.dp).semantics { heading() },
    style = MaterialTheme.typography.titleSmall, color = MaterialTheme.colorScheme.primary,
)

@Composable
internal fun SectionTitle(text: String, action: (@Composable () -> Unit)? = null) {
    Row(Modifier.fillMaxWidth().padding(start = 16.dp, end = 8.dp, top = 12.dp).heightIn(min = 48.dp),
        verticalAlignment = Alignment.CenterVertically) {
        Text(text, Modifier.weight(1f).semantics { heading() }, style = MaterialTheme.typography.titleMedium)
        action?.invoke()
    }
}

/** Calls [act] when the phone gets a network after it had none. */
@Composable
internal fun OnConnected(act: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val latest by rememberUpdatedState(act)
    DisposableEffect(context) {
        val networks = context.getSystemService(ConnectivityManager::class.java)
        val callback = object : ConnectivityManager.NetworkCallback() {
            /** Android reports the network that is there already as the first one. */
            private var known = networks.activeNetwork != null
            override fun onAvailable(network: Network) {
                if (known) known = false else scope.launch { latest() }
            }
        }
        networks.registerDefaultNetworkCallback(callback)
        onDispose { networks.unregisterNetworkCallback(callback) }
    }
}

/** A failed load with the one thing the user can do about it. */
@Composable
internal fun FailureRow(failure: Failure?, retry: () -> Unit, modifier: Modifier = Modifier) {
    if (failure == null) return
    if (failure == Failure.Network) OnConnected(retry)
    Row(modifier.fillMaxWidth().padding(start = 16.dp, end = 8.dp, top = 4.dp, bottom = 4.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        GlyphIcon(Glyph.Error, tint = MaterialTheme.colorScheme.error)
        Text(stringResource(failure.message()), Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium)
        TextButton(onClick = retry) { Text(stringResource(R.string.retry)) }
    }
}

/** Stands in for the cards or tiles while they load. */
@Composable
internal fun SkeletonCards() = BoxWithConstraints(Modifier.fillMaxWidth()) {
    val pulse by rememberInfiniteTransition(label = "loading").animateFloat(
        0.45f, 1f, infiniteRepeatable(tween(750), RepeatMode.Reverse), label = "loading",
    )
    val columns = ((maxWidth + CardGap) / (CardWidth + CardGap)).toInt().coerceAtLeast(1)
    Column(Modifier.graphicsLayer { alpha = pulse }.padding(top = CardGap), verticalArrangement = Arrangement.spacedBy(CardGap)) {
        repeat(6) {
            Row(horizontalArrangement = Arrangement.spacedBy(CardGap)) {
                repeat(columns) {
                    Box(Modifier.weight(1f).height(CardHeight)
                        .background(MaterialTheme.colorScheme.surfaceContainerHigh, RoundedCornerShape(18.dp)))
                }
            }
        }
    }
}

@Composable
internal fun SkeletonRows(count: Int = 9) {
    val pulse by rememberInfiniteTransition(label = "loading").animateFloat(
        0.45f, 1f, infiniteRepeatable(tween(750), RepeatMode.Reverse), label = "loading",
    )
    val color = MaterialTheme.colorScheme.surfaceContainerHigh
    Column(Modifier.graphicsLayer { alpha = pulse }) {
        repeat(count) { index ->
            Row(Modifier.padding(horizontal = 16.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                Box(Modifier.size(56.dp).background(color, RoundedCornerShape(12.dp)))
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Box(Modifier.size((130 + index * 37 % 90).dp, 14.dp).background(color, CircleShape))
                    Box(Modifier.size((90 + index * 23 % 60).dp, 11.dp).background(color, CircleShape))
                }
            }
        }
    }
}

@Composable
internal fun LoadMoreRow(failure: Failure?, retry: () -> Unit) {
    if (failure != null) FailureRow(failure, retry)
    else Box(Modifier.fillMaxWidth().padding(16.dp), contentAlignment = Alignment.Center) {
        CircularProgressIndicator(Modifier.size(28.dp), strokeWidth = 3.dp)
    }
}

/** A form in a sheet. The fields scroll; [failure] and [actions] stay in view above the keyboard. */
@Composable
internal fun ColumnScope.SheetForm(failure: Failure?, actions: @Composable RowScope.() -> Unit, content: @Composable ColumnScope.() -> Unit) {
    val scroll = rememberScrollState()
    Column(
        Modifier.fillMaxWidth().weight(1f, fill = false).verticalScroll(scroll).padding(horizontal = 24.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp), content = content,
    )
    if (scroll.canScrollForward) HorizontalDivider()
    Column(Modifier.fillMaxWidth().padding(start = 24.dp, end = 24.dp, top = 12.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        ErrorText(failure)
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically, content = actions)
    }
}
