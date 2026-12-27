package uk.vojt.denis.inventario

import androidx.annotation.DrawableRes
import androidx.annotation.StringRes
import androidx.compose.animation.*
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.util.lerp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.core.content.edit
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.createSavedStateHandle
import androidx.lifecycle.repeatOnLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.navigation.NavBackStackEntry
import androidx.navigation.NavGraph.Companion.findStartDestination
import androidx.navigation.NavHostController
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject

internal fun Active.mediaKey(): String = "$scope-${account?.id.orEmpty()}".asFileName()

/** Whether files under the [mediaKey] of an account stay on this phone. While nobody is signed in, they wait for their account. */
internal fun Active.keeps(key: String) = if (account == null) key.startsWith(scope.asFileName()) else key == mediaKey()

/** Files of another server or account than the ones in [kept] do not stay on this phone. [lost] gets the number of files that were not sent. */
@Composable
internal fun KeepOnlyFilesOf(kept: List<Active>, lost: (Int) -> Unit = {}) {
    val context = LocalContext.current
    LaunchedEffect(kept.map { it.mediaKey() }) {
        if (kept.isEmpty()) return@LaunchedEffect
        withContext(Dispatchers.IO) {
            File(context.filesDir, "capture").listFiles()?.filter { file -> kept.none { it.scope == file.name } }?.forEach { it.deleteRecursively() }
            mediaDirectory(context).listFiles()?.filter { file -> kept.none { it.mediaKey() == file.name } }?.forEach { it.deleteRecursively() }
            File(context.cacheDir, "opened").deleteRecursively()
        }
        lost(context.uploads.keepOnly { key -> kept.any { it.keeps(key) } })
    }
}

/** Asks for a server first, then for the account, and then shows what this app is for. Both get a way to change the server. */
@Composable
internal fun ServerGate(
    connections: Connections, signIn: @Composable (Active, changeServer: () -> Unit) -> Unit, signedIn: @Composable (Active, changeServer: () -> Unit) -> Unit,
) {
    val current = connections.active.collectAsStateWithLifecycle().value
    var configuring by rememberSaveable { mutableStateOf(false) }
    val screens = rememberSaveableStateHolder()
    val stateKey = current?.let { "${it.scope}:${it.account?.id.orEmpty()}" }
    var previousKey by rememberSaveable { mutableStateOf<String?>(null) }
    LaunchedEffect(stateKey) {
        previousKey?.takeIf { it != stateKey }?.let(screens::removeState)
        previousKey = stateKey
    }
    if (current == null) {
        ServerSetup(null, connections, { configuring = false }, { configuring = false })
        return
    }
    screens.SaveableStateProvider(stateKey!!) {
        if (current.account == null) signIn(current) { configuring = true } else signedIn(current) { configuring = true }
    }
    if (configuring) Dialog({ configuring = false }, DialogProperties(usePlatformDefaultWidth = false)) {
        Surface(Modifier.fillMaxSize()) {
            ServerSetup(current.connection.endpoint, connections, { configuring = false }, { configuring = false })
        }
    }
}

/** The inventories of an account. */
@Composable
internal fun SignedIn(current: Active, signOut: suspend () -> Unit, changeServer: () -> Unit) {
    val api = remember(current.connection) { InventoryApi(current.connection) }
    val portrait = remember(current.connection) { mutableStateOf<android.graphics.Bitmap?>(null) }
    LaunchedEffect(api) { attempt({}) { portrait.value = loadPortrait(api) } }
    val context = LocalContext.current
    val settings = remember { context.getSharedPreferences("inventory-display", android.content.Context.MODE_PRIVATE) }
    val groupKey = "group-${current.mediaKey()}"
    var groupSlug by rememberSaveable { mutableStateOf(settings.getString(groupKey, "").orEmpty()) }
    LaunchedEffect(groupSlug) { if (groupSlug.isNotEmpty() && !current.borrowed) settings.edit { putString(groupKey, groupSlug) } }
    // The last inventory opens at once, and the server's answer then replaces what was stored about it.
    var groups by remember {
        val stored = settings.getString(LAST_GROUP, null)?.takeIf { it.startsWith("$groupKey\n") }?.substringAfter('\n')
        val last = stored?.let { runCatching { Wire.group(JSONObject(it)) }.getOrNull() }
        mutableStateOf(last?.takeIf { it.slug == groupSlug }?.let(::listOf))
    }
    // Known before the server answers, because the button of the account does something else if there is one inventory.
    val severalKey = "several-${current.mediaKey()}"
    var several by remember { mutableStateOf(settings.getBoolean(severalKey, false)) }
    /** Stays the same when another inventory opens. */
    var openTab by rememberSaveable { mutableStateOf(Tab.Items.route) }
    var choosing by rememberSaveable { mutableStateOf(false) }
    var creating by rememberSaveable { mutableStateOf(false) }
    var joining by rememberSaveable { mutableStateOf(false) }
    var leaving by rememberSaveable { mutableStateOf(false) }
    var failure by remember { mutableStateOf<Failure?>(null) }
    var retry by remember { mutableIntStateOf(0) }
    LaunchedEffect(api, retry) {
        failure = null
        attempt({ failure = it }) {
            val available = api.groups()
            groups = available
            several = available.size > 1
            if (!current.borrowed) settings.edit { putBoolean(severalKey, several) }
            if (available.size == 1) groupSlug = available.single().slug
        }
    }
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    LaunchedEffect(lifecycle, current.connection) {
        // Files that found no connection are tried again while the app is open.
        lifecycle.repeatOnLifecycle(Lifecycle.State.STARTED) { while (true) { context.uploads.resume(); delay(30_000) } }
    }
    val group = groups?.firstOrNull { it.slug == groupSlug }
    LaunchedEffect(group) { if (group != null && !current.borrowed) settings.edit { putString(LAST_GROUP, "$groupKey\n${Wire.stored(group)}") } }
    // The first start opens the inventory the account names as its default.
    LaunchedEffect(groups) {
        if (groupSlug.isEmpty() && groups.orEmpty().size > 1) attempt({}) {
            val preferred = api.call("auth", "me").text("default_group_id")
            groups?.firstOrNull { it.id == preferred }?.let { groupSlug = it.slug }
        }
    }
    when {
        group != null -> key(group.slug) {
            CompositionLocalProvider(LocalPortrait provides portrait) {
                InventoryWorkspace(current, group, groups.orEmpty(), several, api, changeServer, chooseGroup = { choosing = true; if (failure != null) retry++ },
                    openTab, { openTab = it }, refreshGroups = { retry++ },
                    lost = { groups = groups?.filter { it.id != group.id }; groupSlug = ""; retry++ },
                    signOut = signOut) { openSettings ->
                    if (choosing) InventorySheet(groups.orEmpty(), group.slug, current.account, failure, { retry++ }, { choosing = false },
                        choose = { choosing = false; groupSlug = it }, create = { choosing = false; creating = true },
                        join = { choosing = false; joining = true }, settings = openSettings?.let { { choosing = false; it() } })
                }
            }
        }
        groups == null && failure == null -> Loading()
        else -> SingleForm(stringResource(R.string.choose_group), current.account?.email) {
            FailureRow(failure, { retry++ })
            if (failure == null && groups?.isEmpty() == true) Text(stringResource(R.string.no_groups))
            groups.orEmpty().forEach { available ->
                SheetAction(Glyph.Box, available.title) { choosing = false; groupSlug = available.slug }
            }
            if (groups != null) {
                Button({ creating = true }, Modifier.fillMaxWidth()) { Text(stringResource(R.string.new_inventory)) }
                OutlinedButton({ joining = true }, Modifier.fillMaxWidth()) { Text(stringResource(R.string.join_inventory)) }
            }
            if (!current.borrowed) {
                TextButton(onClick = changeServer) { Text(stringResource(R.string.change_server)) }
                TextButton(onClick = { leaving = true }) { Text(stringResource(R.string.sign_out)) }
            }
        }
    }
    if (leaving) ConfirmSignOut({ leaving = false }, signOut)
    if (creating) NewInventorySheet(api, group?.currency ?: localCurrency(), { creating = false }) { slug ->
        creating = false
        groupSlug = slug
        retry++
    }
    if (joining) JoinSheet(api, "", { joining = false }) {
        joining = false
        retry++
        if (group != null) choosing = true
    }
}

private fun localCurrency(): String =
    runCatching { java.util.Currency.getInstance(java.util.Locale.getDefault()).currencyCode }.getOrDefault("EUR")

private enum class Tab(
    val route: String, @get:StringRes val title: Int, @get:DrawableRes val icon: Int, @get:DrawableRes val chosenIcon: Int,
) {
    Items("items", R.string.items, R.drawable.ic_box, R.drawable.ic_box_filled),
    Places("places", R.string.places, R.drawable.ic_rooms, R.drawable.ic_rooms_filled),
    Activity("activity", R.string.activity, R.drawable.ic_activity, R.drawable.ic_activity_filled),
    Files("files", R.string.files, R.drawable.ic_documents, R.drawable.ic_documents_filled),
    Inbox("inbox", R.string.inbox, R.drawable.ic_inbox, R.drawable.ic_inbox_filled),
}

/** The style of the bottom bar's labels: the phone's text size, or the largest one at which every label fits its [room]. */
@Composable
private fun tabLabelStyle(room: Dp): TextStyle {
    val measurer = rememberTextMeasurer()
    val titles = Tab.entries.map { stringResource(it.title) }
    val usual = MaterialTheme.typography.labelMedium
    val limit = with(LocalDensity.current) { (room - 4.dp).toPx() }
    fun widest(style: TextStyle) = titles.maxOf { measurer.measure(it, style, softWrap = false).size.width }
    if (widest(usual) <= limit) return usual
    val tight = usual.copy(letterSpacing = 0.sp)
    val size = with(LocalDensity.current) { (tight.fontSize.toPx() * (limit / widest(tight)).coerceAtMost(1f)).toSp() }
    return tight.copy(fontSize = size, lineHeight = size * 1.33f)
}

private const val SETTINGS = "settings"
private val editorRoutes = setOf("new", "edit/{id}", "draft/{id}")
private val nestedInSettings = setOf(SETTINGS, "trash", "reports", "about", "inventory", "currency", "storage", "recognition", "collection",
    "failed-jobs", "members", "notifications", "backups", "backup/{id}", "tags", "sellers", "types", "fields", "views", "insurance", "labels",
    "account", "two-step", "sessions", "login-history", "api-tokens", "personal-export", "delivery", "app-lock", "connected")

/** The camera is above every screen, so the screen that asked for photos keeps its state. */
internal class CameraRequest(
    val purpose: CameraPurpose, val limit: Int, val byHand: (() -> Unit)? = null, val done: (List<StagedFile>) -> Unit,
)

@Composable
private fun TabIcon(tab: Tab, chosen: Boolean, count: Int) {
    BadgedBox({ if (count > 0) Badge { Text(if (count > 99) "99+" else count.toString()) } }) {
        Icon(painterResource(if (chosen) tab.chosenIcon else tab.icon), null)
    }
}

@OptIn(ExperimentalMaterial3Api::class, ExperimentalSharedTransitionApi::class)
@Composable
private fun InventoryWorkspace(
    active: Active, group: Group, groups: List<Group>, several: Boolean, api: InventoryApi, changeServer: () -> Unit, chooseGroup: () -> Unit,
    openTab: String, keepTab: (String) -> Unit, refreshGroups: () -> Unit, lost: () -> Unit, signOut: suspend () -> Unit,
    chooser: @Composable (openSettings: (() -> Unit)?) -> Unit,
) {
    val context = LocalContext.current
    val resources = LocalResources.current
    val scope = rememberCoroutineScope()
    val haptics = LocalHapticFeedback.current
    val nav = rememberNavController()
    val destination by nav.currentBackStackEntryAsState()
    val route = destination?.destination?.route ?: Tab.Items.route
    val firstTab = remember { openTab }
    // The tab that the user is in, also on a page that lies over it.
    var tab by rememberSaveable { mutableStateOf(firstTab) }
    var arrived by rememberSaveable { mutableStateOf(firstTab == Tab.Items.route) }
    LaunchedEffect(destination?.destination?.route) {
        if (destination == null) return@LaunchedEffect
        if (!arrived) { if (route == firstTab) arrived = true else nav.goTo(firstTab) }
        else if (Tab.entries.any { it.route == route }) { tab = route; keepTab(route) }
    }
    val message = remember { SnackbarHostState() }
    var reload by remember { mutableIntStateOf(0) }
    val homeQuery = rememberSaveable(stateSaver = CatalogQuery.Saver) { mutableStateOf(CatalogQuery()) }
    val homePicked = rememberSaveable(stateSaver = SetSaver) { mutableStateOf(emptySet<String>()) }
    // The list of the first tab. A list that opens from a place, a tag or a report is one of its own.
    val home = remember(api, group.slug) { ItemList(Catalog(api, group.slug), homeQuery, homePicked) }
    val shape = rememberListShape("grid")
    val layout = rememberInventoryLayout(shape)
    val photos = remember(active.connection, group.slug) {
        Photos(context.applicationContext, active.connection, group.slug, active.mediaKey())
    }
    var places by remember { mutableStateOf<List<Place>?>(null) }
    var areas by remember { mutableStateOf<List<Area>?>(null) }
    var types by remember { mutableStateOf<List<ItemType>>(emptyList()) }
    var placeError by remember { mutableStateOf<Failure?>(null) }
    var unfinished by remember { mutableIntStateOf(0) }
    var camera by remember { mutableStateOf<CameraRequest?>(null) }
    var viewed by remember { mutableStateOf<ViewedFiles?>(null) }
    var captured by remember { mutableStateOf<List<StagedFile>>(emptyList()) }
    var acting by remember { mutableStateOf<ItemList?>(null) }
    var task by rememberSaveable { mutableStateOf<ItemTask?>(null) }
    var taskItems by rememberSaveable { mutableStateOf(emptyList<String>()) }
    var labelAreas by rememberSaveable { mutableStateOf(emptyList<String>()) }
    var refused by remember { mutableStateOf<BulkResult?>(null) }
    var lookups by remember { mutableStateOf(ItemLookups()) }
    var newArea by rememberSaveable { mutableStateOf("") }
    var savingView by rememberSaveable { mutableStateOf<String?>(null) }
    /** Whether a page has something that is lost when another one takes its place. */
    var held by remember { mutableStateOf(false) }

    fun notify(@StringRes text: Int) { scope.launch { message.showSnackbar(resources.getString(text)) } }
    val queue = context.uploads
    val uploads = queue.of(active.mediaKey(), group.slug)
    val sent = remember { queue.finished }
    LaunchedEffect(queue.finished) { if (queue.finished != sent) reload++ }
    OnConnected {
        queue.resume()
        if (home.catalog.failure == Failure.Network || placeError == Failure.Network) reload++
    }
    val stuck = uploads.firstNotNullOfOrNull { it.note(R.string.upload_offline) }
    LaunchedEffect(stuck) {
        // An item page and the list of files say it themselves.
        if (stuck != null && route != ITEM && route != Tab.Files.route) message.showSnackbar(resources.getString(stuck))
    }
    LaunchedEffect(photos) { photos.trim() }
    LaunchedEffect(home, home.query, reload) { home.load(reload) }
    LaunchedEffect(api, reload) {
        placeError = null
        attempt({ placeError = it }) {
            places = api.locations(group.slug)
            areas = api.areas(group.slug)
        }
    }
    LaunchedEffect(api, reload) {
        attempt({}) {
            types = api.itemTypes(group.slug)
            typeGlyphs.clear()
            types.forEach { type -> typeIcons[type.icon]?.let { typeGlyphs[type.slug] = it } }
        }
        attempt({}) { unfinished = api.inbox(group.slug, "", 1).total ?: 0 }
    }
    // Each list is optional: a server without one of them still shows the items.
    LaunchedEffect(api, reload, groups) {
        lookups = lookups.copy(movable = groups.count { it.canWrite } > 1)
        launch { attempt({}) { val found = api.tags(group.slug); lookups = lookups.copy(tags = found) } }
        launch { attempt({}) { val found = api.records("g", group.slug, "sellers"); lookups = lookups.copy(sellers = found) } }
        launch {
            attempt({ lookups = lookups.copy(fieldsFailure = it) }) {
                val found = api.records("g", group.slug, "custom-fields")
                lookups = lookups.copy(fields = found, fieldsFailure = null)
            }
        }
        launch { attempt({}) { val found = api.records("g", group.slug, "saved-views"); lookups = lookups.copy(views = found) } }
    }
    fun openItem(id: String) = nav.navigate("item/${encodeRoute(id)}") { launchSingleTop = true }
    /** Opens a list over the current page, so that going back returns there and the list of the first tab stays as it is. */
    fun show(next: CatalogQuery) {
        val text = next.text()
        val top = nav.currentBackStackEntry
        if (next == CatalogQuery()) { home.search(next, layout); nav.openRoot(Tab.Items.route) }
        else next.spot?.let { (kind, id) ->
            if (top?.destination?.route != PLACE || top.id() != id) nav.navigate("place/$kind/${encodeRoute(id)}")
        } ?: if (top?.destination?.route != LIST || top.id() != text) nav.navigate("list/${encodeRoute(text)}") else Unit
    }
    fun openArea(id: String) = show(CatalogQuery(area = id))
    fun openOwner(link: AttachmentLink) = when (link.entityType) {
        "area" -> openArea(link.entityId)
        "location" -> show(CatalogQuery(place = link.entityId))
        else -> openItem(link.entityId)
    }
    fun start(next: ItemTask, items: List<String>, list: ItemList? = null) {
        acting = list
        taskItems = items
        labelAreas = emptyList()
        when (next) {
            ItemTask.Label -> nav.navigate("labels")
            ItemTask.Report -> nav.navigate("insurance")
            ItemTask.History -> nav.navigate("history/${encodeRoute(items.single())}")
            else -> task = next
        }
    }
    fun openLabel(value: String) {
        camera = null
        val label = active.connection.endpoint.label(value)
        if (label == null || label.group != group.slug) notify(R.string.error_label)
        else if (label.area) openArea(label.id) else openItem(label.id)
    }
    fun enter(photosTaken: List<StagedFile>, area: String = "") {
        newArea = area
        captured = photosTaken
        camera = null
        nav.navigate("new") { launchSingleTop = true }
    }
    fun marks(tab: Tab) = when (tab) {
        Tab.Inbox -> unfinished
        Tab.Files -> uploads.count { it.failure != null && !it.target.backup }
        else -> 0
    }
    fun target(item: String) = UploadTarget(active.mediaKey(), group.slug, item)

    // The first tab is not shown on the way to the one that was open in the other inventory.
    BoxWithConstraints(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.surface).alpha(if (arrived) 1f else 0f)) {
        val rail = maxWidth >= 600.dp
        val split = maxWidth >= 840.dp
        val listWidth = (maxWidth * 0.39f).coerceIn(340.dp, 480.dp)
        val chosen = Tab.entries.firstOrNull { it.route == route } ?: when (route) {
            "draft/{id}", "batch/{id}" -> Tab.Inbox
            in nestedInSettings -> null
            else -> Tab.entries.firstOrNull { it.route == tab } ?: Tab.Items
        }
        val root = route == LIST || route == PLACE || Tab.entries.any { it.route == route }
        val immersive = route == "viewer"
        // On a wide screen the list fills the window until an item is opened, and then makes room for it.
        val besideList = split && route == ITEM && nav.previousBackStackEntry?.destination?.route.let { it == null || it == Tab.Items.route }
        fun go(next: Tab) {
            haptics.performHapticFeedback(HapticFeedbackType.SegmentTick)
            // A tap on the tab that is open leads back step by step: to its first page, to the list of everything, and to the top.
            when {
                route != next.route -> if (next != chosen || !nav.popBackStack(next.route, inclusive = false)) nav.goTo(next.route)
                next != Tab.Items -> {}
                home.query.search.isNotEmpty() || home.query.narrows(home.start) ->
                    home.search(home.query.copy(search = "").withoutFilters(), layout)
                else -> scope.launch { layout.scrollToTop() }
            }
            tab = next.route
        }
        fun openSettings() { if (rail) nav.openRoot(SETTINGS) else nav.navigate(SETTINGS) { launchSingleTop = true } }
        val menu = active.account?.let { AccountMenu(it, group.title.takeIf { several }, if (several) chooseGroup else ::openSettings) }
        Row(Modifier.fillMaxSize().then(if (immersive) Modifier else
            Modifier.windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Horizontal)))) {
            AnimatedVisibility(rail && !immersive && !held && route !in editorRoutes,
                enter = expandHorizontally() + fadeIn(), exit = shrinkHorizontally() + fadeOut()) {
                NavigationRail(containerColor = MaterialTheme.colorScheme.surface) {
                    Column(Modifier.fillMaxHeight().verticalScroll(rememberScrollState()),
                        verticalArrangement = Arrangement.spacedBy(6.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                        if (several) AccountButton(menu = menu)
                        Tab.entries.forEach { tab ->
                            NavigationRailItem(chosen == tab, { go(tab) }, label = { Text(stringResource(tab.title)) },
                                icon = { TabIcon(tab, chosen == tab, marks(tab)) })
                        }
                        NavigationRailItem(route in nestedInSettings, ::openSettings,
                            icon = { GlyphIcon(Glyph.Settings) }, label = { Text(stringResource(R.string.settings)) })
                    }
                }
            }
            SharedTransitionLayout(Modifier.weight(1f)) {
                val density = androidx.compose.ui.platform.LocalDensity.current
                val shared = this
                @Composable
                fun AnimatedContentScope.Pane(root: Boolean = false, content: @Composable () -> Unit) {
                    val bars = WindowInsets.navigationBars
                    val bar = with(density) { BottomBarHeight.roundToPx() }
                    CompositionLocalProvider(
                        LocalSharedScope provides shared.takeUnless { split }, LocalPane provides this.takeUnless { split },
                        LocalAccountMenu provides menu.takeUnless { rail }, LocalPhotos provides photos, LocalBottomSpace provides if (root && !rail) bars.add(WindowInsets(bottom = bar)) else bars, content = content,
                    )
                }

                @Composable
                fun items(
                    modifier: Modifier, wide: Boolean, selected: String?, list: ItemList = home, shown: InventoryLayout = layout, page: PageHead? = null, back: (() -> Unit)? = null,
                ) = ItemsScreen(
                    modifier, group, list, areas.orEmpty(), places.orEmpty(), types, shown, photos,
                    wide, selected, { reload++ }, { id -> home.catalog.meet(list.catalog.find(id)); openItem(id) },
                    { start(it, list.picked.toList(), list) }, lookups.movable, lookups,
                    saveView = { savingView = list.query.text() }, manageViews = { nav.navigate("views") }, add = { enter(emptyList(), list.query.area) },
                    scanItem = {
                        camera = CameraRequest(CameraPurpose.NewItem, SCAN_PHOTO_COUNT, { enter(emptyList(), list.query.area) }) { enter(it, list.query.area) }
                    },
                    // The camera for items reads labels too. Without the right to add items, only the labels are left.
                    scanLabel = if (group.canWrite) null else { { camera = CameraRequest(CameraPurpose.Label, 1) {} } }, back = back, show = ::show, page = page,
                )

                @Composable
                fun details(id: String, modifier: Modifier, beside: Boolean) {
                    var attaching by rememberSaveable { mutableStateOf(false) }
                    // Read one time, so that the page that is closing under the viewer stays as it is.
                    val lastPhoto = remember { viewed?.last }
                    ItemPage(
                        modifier, id, group, active.connection.endpoint, api, photos, home.catalog, places.orEmpty(),
                        areas.orEmpty(), types, reload, lastPhoto, uploads.filter { it.target.item == id }, { nav.popBackStack() }, beside, rail, { reload++ },
                        edit = { nav.navigate("edit/${encodeRoute(id)}") },
                        deleted = {
                            reload++
                            nav.popBackStack()
                            notify(R.string.item_trashed)
                        },
                        ::openArea, ::openItem, attach = { attaching = true },
                        view = { files, start, item -> viewed = ViewedFiles(files, start, item); nav.navigate("viewer") },
                        more = { start(it, listOf(id)) }, lookups = lookups, message = message,
                    )
                    AttachMenu(
                        attaching, { attaching = false }, group, api, id, "commodity",
                        camera = { document ->
                            camera = CameraRequest(CameraPurpose.Attach, 10) { shots ->
                                camera = null
                                queue.add(target(id), shots.map { it.copy(document = document) })
                            }
                        },
                        picked = { files, photo -> queue.take(context, target(id), files, photo) { notify(it.message()) } },
                        existing = { file ->
                            scope.launch { attempt({ notify(it.message()) }) { api.attach(group.slug, file.id, id, file.isPicture); reload++ } }
                        },
                    )
                }

                @Composable
                fun editor(id: String?, draft: String?) = ItemEditor(
                    id, draft, captured, active.scope, group, active.connection, api, places.orEmpty(), areas.orEmpty(),
                    lookups, { reload++ }, back = { captured = emptyList(); nav.popBackStack() },
                    takePhotos = { limit, done -> camera = CameraRequest(CameraPurpose.Attach, limit) { camera = null; done(it) } },
                    done = { saved ->
                        captured = emptyList()
                        reload++
                        val editing = nav.currentDestination?.route
                        if (id != null) nav.popBackStack()
                        else nav.navigate("item/${encodeRoute(saved)}") { editing?.let { popUpTo(it) { inclusive = true } } }
                        haptics.performHapticFeedback(HapticFeedbackType.Confirm)
                        notify(R.string.saved)
                    },
                    draftSaved = {
                        captured = emptyList()
                        reload++
                        nav.popBackStack()
                        nav.openRoot(Tab.Inbox.route)
                        notify(R.string.draft_saved)
                    },
                    area = if (id == null && draft == null) newArea else "", openBatch = { batch ->
                        captured = emptyList()
                        reload++
                        nav.popBackStack()
                        nav.navigate("batch/${encodeRoute(batch)}")
                    },
                )

                NavHost(
                    nav, startDestination = Tab.Items.route, modifier = Modifier.fillMaxSize(),
                    enterTransition = { if (!arrived) EnterTransition.None else if (split && isListAndItem()) slideInHorizontally(tween(PANE_MOTION)) { it / 8 } + fadeIn(tween(210, 60)) else if (isTabSwitch()) fadeIn(tween(210, 60)) else PageMotion.enter },
                    exitTransition = { if (!arrived) ExitTransition.None else if (split && isListAndItem()) ExitTransition.None else if (isTabSwitch()) fadeOut(tween(90)) else PageMotion.exit },
                    popEnterTransition = { if (split && isListAndItem()) EnterTransition.None else if (isTabSwitch()) fadeIn(tween(210, 60)) else PageMotion.popEnter },
                    popExitTransition = { if (split && isListAndItem()) slideOutHorizontally(tween(PANE_MOTION)) { it / 8 } + fadeOut(tween(PANE_MOTION)) else if (isTabSwitch()) fadeOut(tween(90)) else PageMotion.popExit },
                ) {
                    composable(Tab.Items.route) {
                        Pane(root = true) {
                            // On a wide screen the list lies over this place, see ListPane.
                            if (!split) items(Modifier.fillMaxSize(), rail, null)
                        }
                    }
                    composable(LIST) { entry ->
                        val list = viewModel { OpenedList(createSavedStateHandle()) }.of(api, group.slug, CatalogQuery.parse(entry.id()))
                        LaunchedEffect(list, list.query, reload) { list.load(reload) }
                        OnConnected { if (list.catalog.failure == Failure.Network) reload++ }
                        Pane(root = true) {
                            items(Modifier.fillMaxSize(), rail, null, list, rememberInventoryLayout(shape)) { nav.popBackStack() }
                        }
                    }
                    composable(PLACE) { entry ->
                        val id = entry.id()
                        val isArea = entry.arguments?.getString("kind") == "area"
                        val list = viewModel { OpenedList(createSavedStateHandle()) }.of(api, group.slug, if (isArea) CatalogQuery(area = id) else CatalogQuery(place = id))
                        LaunchedEffect(list, list.query, reload) { list.load(reload) }
                        OnConnected { if (list.catalog.failure == Failure.Network) reload++ }
                        val shown = rememberInventoryLayout(shape)
                        Pane(root = true) {
                            val area = areas?.firstOrNull { isArea && it.id == id }
                            val leave: () -> Unit = { nav.popBackStack() }
                            val place = places?.firstOrNull { it.id == if (isArea) area?.locationId else id }
                            if (if (isArea) area == null else place == null) NoPlacePage(places == null || areas == null, placeError, { reload++ }, leave)
                            else PlacePage(
                                place, area, places.orEmpty(), areas.orEmpty(), active, group,
                                api, photos, uploads.filter { it.target.item == id }, reload, { reload++ }, message, leave, ::openArea, ::openOwner,
                                printLabels = { taskItems = emptyList(); labelAreas = it; nav.navigate("labels") },
                                view = { files, start -> viewed = ViewedFiles(files, start); nav.navigate("viewer") },
                                openBatch = { nav.navigate("batch/${encodeRoute(it)}") },
                                takePhotos = { done -> camera = CameraRequest(CameraPurpose.Attach, 10) { camera = null; done(it) } },
                                removed = { gone -> if (home.query.area in gone) home.search(home.query.copy(area = ""), layout) },
                            ) { head -> items(Modifier.fillMaxSize(), rail, null, list, shown, head, leave) }
                        }
                    }
                    composable(ITEM) { entry ->
                        val id = entry.id()
                        val beside = split && remember(entry.id) { nav.previousBackStackEntry?.destination?.route.let { it == null || it == Tab.Items.route } }
                        Pane {
                            Box(Modifier.fillMaxSize().padding(start = if (beside) listWidth else 0.dp)) {
                                key(id) { details(id, Modifier.fillMaxSize(), beside) }
                            }
                        }
                    }
                    composable("viewer", enterTransition = { fadeIn(tween(240)) }, exitTransition = { fadeOut(tween(200)) },
                        popEnterTransition = { fadeIn(tween(240)) }, popExitTransition = { fadeOut(tween(200)) }) {
                        val files = viewed
                        if (files == null) LaunchedEffect(Unit) { nav.popBackStack() }
                        else Pane {
                            FileViewer(files, group, api, photos, message, { nav.popBackStack("viewer", inclusive = true) },
                                openOwner = { nav.popBackStack("viewer", inclusive = true); openOwner(it) }) { reload++ }
                        }
                    }
                    composable(Tab.Places.route) {
                        Pane(root = true) {
                            PlacesScreen(places, areas, placeError, group, api, { reload++ }, ::openArea,
                                openPlace = { show(CatalogQuery(place = it)) },
                                printLabels = { taskItems = emptyList(); labelAreas = it; nav.navigate("labels") }) { removed ->
                                if (home.query.area == removed) home.search(home.query.copy(area = ""), layout)
                            }
                        }
                    }
                    composable(Tab.Activity.route) {
                        Pane(root = true) { ActivityScreen(group, api, photos, reload, { reload++ }, message, ::openItem) }
                    }
                    composable(Tab.Files.route) {
                        Pane(root = true) {
                            FilesScreen(active, group, api, photos, uploads.filterNot { it.target.backup }, reload, { reload++ }, message, ::openOwner,
                                view = { files, start -> viewed = ViewedFiles(files, start); nav.navigate("viewer") },
                                openBatch = { nav.navigate("batch/${encodeRoute(it)}") })
                        }
                    }
                    composable(Tab.Inbox.route) {
                        Pane(root = true) {
                            InboxScreen(group, api, reload, { reload++ }, ::openItem,
                                openDraft = { nav.navigate("draft/${encodeRoute(it)}") },
                                openBatch = { nav.navigate("batch/${encodeRoute(it)}") })
                        }
                    }
                    composable(SETTINGS) {
                        Pane {
                            SettingsScreen(active, group, api, message, if (rail) null else { { nav.popBackStack() } }, changeServer, chooseGroup, refreshGroups, signOut) { page ->
                                if (page == "labels") {
                                    taskItems = emptyList()
                                    labelAreas = areas.orEmpty().map(Area::id)
                                }
                                nav.navigate(page) { launchSingleTop = true }
                            }
                        }
                    }
                    composable("trash") {
                        Pane { if (group.canWrite) TrashScreen(group, api, message, { nav.popBackStack() }) { reload++ } }
                    }
                    composable("reports") {
                        Pane {
                            ReportsScreen(group, api, { nav.popBackStack() }, { taskItems = emptyList(); nav.navigate("insurance") }) { show(it) }
                        }
                    }
                    composable("history/{id}") { entry ->
                        Pane { HistoryScreen(group, api, entry.id(), areas.orEmpty(), places.orEmpty(), reload) { nav.popBackStack() } }
                    }
                    composable("labels") {
                        Pane { LabelsScreen(group, api, taskItems, areas.orEmpty(), labelAreas, places.orEmpty(), message) { nav.popBackStack() } }
                    }
                    composable("insurance") {
                        Pane {
                            InsuranceScreen(group, api, ReportScope(taskItems), places.orEmpty(), areas.orEmpty(), types, lookups, photos, message) {
                                nav.popBackStack()
                            }
                        }
                    }
                    composable("tags") {
                        Pane { TagsScreen(group, api, { nav.popBackStack() }, { reload++ }) { show(CatalogQuery(tags = listOf(it))) } }
                    }
                    composable("sellers") {
                        Pane { SellersScreen(group, api, { nav.popBackStack() }, { reload++ }) { show(CatalogQuery(seller = it)) } }
                    }
                    composable("types") {
                        Pane { ItemTypesScreen(group, api, { nav.popBackStack() }, { reload++ }) { show(CatalogQuery(type = it)) } }
                    }
                    composable("fields") { Pane { CustomFieldsScreen(group, api, types, { nav.popBackStack() }) { reload++ } } }
                    composable("views") {
                        Pane {
                            SavedViewsScreen(group, api, { nav.popBackStack() }, { reload++ }) { show(CatalogQuery.parse(it.text("query"))) }
                        }
                    }
                    composable("members") {
                        Pane { active.account?.let { MembersScreen(group, it, active.connection.endpoint, api, message) { nav.popBackStack() } } }
                    }
                    composable("inventory") {
                        Pane {
                            InventorySettingsScreen(group, api, message, uploads.size, { nav.popBackStack() }, { nav.navigate(it) }, refreshGroups) {
                                queue.discard(uploads)
                                lost()
                            }
                        }
                    }
                    composable("currency") {
                        Pane { CurrencyScreen(group, api, { nav.popBackStack() }) { refreshGroups(); reload++ } }
                    }
                    composable("storage") { Pane { StorageScreen(group, api) { nav.popBackStack() } } }
                    composable("recognition") { Pane { RecognitionScreen(group, api, message) { nav.popBackStack() } } }
                    composable("collection") { Pane { CollectionScreen(group, api, message, { nav.popBackStack() }) { reload++ } } }
                    composable("failed-jobs") { Pane { FailedJobsScreen(group, api) { nav.popBackStack() } } }
                    composable("app-lock") { Pane { AppLockScreen(context.appLock, message) { nav.popBackStack() } } }
                    composable("delivery") { Pane { DeliveryScreen(group, api, message, { held = it }) { nav.popBackStack() } } }
                    composable("notifications") { Pane { NotificationsScreen(group, several, api) { nav.popBackStack() } } }
                    composable("backups") {
                        Pane {
                            BackupsScreen(active, group, api, places.orEmpty(), uploads.filter { it.target.backup }, { nav.popBackStack() }) { nav.navigate("backup/${encodeRoute(it)}") }
                        }
                    }
                    composable("backup/{id}") { entry ->
                        Pane { BackupScreen(entry.id(), group, api, message, { nav.popBackStack() }) { reload++ } }
                    }
                    composable("account") { Pane { AccountScreen(api, groups, message, active.borrowed, { nav.popBackStack() }) { nav.navigate(it) } } }
                    composable("two-step") { Pane { TwoStepScreen(api, active.account?.email.orEmpty(), message, { held = it }) { nav.popBackStack() } } }
                    composable("sessions") { Pane { SessionsScreen(api) { nav.popBackStack() } } }
                    composable("login-history") { Pane { LoginHistoryScreen(api) { nav.popBackStack() } } }
                    composable("api-tokens") { Pane { ApiTokensScreen(api, groups, message, { held = it }) { nav.popBackStack() } } }
                    composable("connected") { Pane { ConnectedScreen(api, context.mobileLink, message, active.borrowed) { nav.popBackStack() } } }
                    composable("personal-export") { Pane { PersonalExportScreen(api, message) { nav.popBackStack() } } }
                    composable("about") { Pane { AboutScreen { nav.popBackStack() } } }
                    composable("new") { Pane { if (group.canWrite) editor(null, null) } }
                    composable("edit/{id}") { entry -> Pane { if (group.canWrite) editor(entry.id(), null) } }
                    composable("draft/{id}") { entry -> Pane { if (group.canWrite) editor(null, entry.id()) } }
                    composable("batch/{id}") { entry ->
                        Pane {
                            BatchReview(group, api, entry.id(), back = { nav.popBackStack() },
                                openDraft = { nav.navigate("draft/${encodeRoute(it)}") },
                                openFiles = { nav.popBackStack(); nav.openRoot(Tab.Files.route) },
                                done = { reload++; nav.popBackStack(); nav.openRoot(Tab.Inbox.route) })
                        }
                    }
                }
                val listShown = split && (route == Tab.Items.route || besideList)
                // While another page covers the list, it keeps its last shape.
                var shownItem by remember { mutableStateOf<String?>(null) }
                if (listShown) shownItem = if (besideList) destination?.id() else null
                AnimatedVisibility(listShown, enter = fadeIn(tween(210)), exit = fadeOut(tween(160))) {
                    val bars = WindowInsets.navigationBars
                    CompositionLocalProvider(LocalPhotos provides photos, LocalBottomSpace provides bars) {
                        ListPane(shownItem != null, listWidth) { items(Modifier.fillMaxSize(), shownItem == null, shownItem) }
                    }
                }
            }
        }
        if (!immersive) SystemButtonStrip()
        chooser(if (route in nestedInSettings) null else ::openSettings)
        AnimatedVisibility(!rail && root, Modifier.align(Alignment.BottomCenter),
            enter = slideInVertically { it } + fadeIn(), exit = slideOutVertically { it } + fadeOut()) {
            ShortNavigationBar(containerColor = MaterialTheme.colorScheme.surfaceContainer) {
                val style = tabLabelStyle(this@BoxWithConstraints.maxWidth / Tab.entries.size)
                Tab.entries.forEach { tab ->
                    ShortNavigationBarItem(chosen == tab, { go(tab) }, label = { Text(stringResource(tab.title), style = style, maxLines = 1) },
                        icon = { TabIcon(tab, chosen == tab, marks(tab)) })
                }
            }
        }
        // The message stays clear of the bottom bar and of the buttons above it.
        val lift = when (route) {
            Tab.Items.route, LIST, PLACE -> if (group.canWrite) 124.dp else 0.dp
            Tab.Places.route -> if (group.canManagePlaces) 72.dp else 0.dp
            Tab.Files.route, ITEM -> if (group.canWrite) 72.dp else 0.dp
            else -> 0.dp
        } + if (!rail && root) BottomBarHeight else 0.dp
        SnackbarHost(message, Modifier.align(Alignment.BottomCenter).navigationBarsPadding().imePadding().padding(bottom = lift))
        AnimatedContent(camera, transitionSpec = {
            (slideInVertically(tween(280)) { it / 8 } + fadeIn(tween(200))) togetherWith fadeOut(tween(180))
        }, label = "camera") { request ->
            if (request != null) CameraScreen(
                request.purpose, active.scope, request.limit, { active.connection.endpoint.label(it) != null },
                close = { camera = null }, ::openLabel, request.done, request.byHand,
            )
        }
    }
    task?.let { current ->
        BulkSheet(current, taskItems, group, groups, api, types, areas.orEmpty(), places.orEmpty(), lookups, { task = null }) { result ->
            task = null
            (acting ?: home).let { it.picked = emptySet(); it.choosing = false }
            reload++
            // An item that left the inventory has no page to return to.
            if (current in setOf(ItemTask.Trash, ItemTask.Move) && result.changed.isNotEmpty() && nav.currentDestination?.route == ITEM) {
                nav.popBackStack()
            }
            if (result.failed.isNotEmpty()) refused = result
            else scope.launch {
                message.showSnackbar(resources.getQuantityString(R.plurals.bulk_changed, result.changed.size, result.changed.size))
            }
        }
    }
    refused?.let { BulkFailures(it) { refused = null } }
    savingView?.let { text -> ViewForm(group, api, null, text, { savingView = null }) {
        savingView = null
        reload++
        notify(R.string.view_saved)
    } }
}

internal const val LAST_GROUP = "last-group"
private const val ITEM = "item/{id}"
/** A list of items that was opened from another page. Its id is the query. */
private const val LIST = "list/{id}"
/** A location or an area. */
private const val PLACE = "place/{kind}/{id}"
private const val PANE_MOTION = 260

/** How one page takes the place of another, and how it leaves again. */
internal object PageMotion {
    val enter = slideInHorizontally(tween(320)) { it / 6 } + fadeIn(tween(210, 40))
    val exit = slideOutHorizontally(tween(320)) { -it / 6 } + fadeOut(tween(160))
    val popEnter = slideInHorizontally(tween(320)) { -it / 6 } + fadeIn(tween(210, 40))
    val popExit = slideOutHorizontally(tween(320)) { it / 6 } + fadeOut(tween(160))
}

/**
 * The list of a wide screen. It is as wide as the window, or [narrow] while an item is [open] beside it. Its content
 * takes the new width at once and only the edge moves, so the list is laid out one time and not on every frame.
 */
@Composable
private fun ListPane(open: Boolean, narrow: Dp, content: @Composable () -> Unit) {
    val share by animateFloatAsState(if (open) 1f else 0f, tween(PANE_MOTION), label = "list")
    val colors = MaterialTheme.colorScheme
    Box(
        Modifier.fillMaxHeight().clipToBounds().background(colors.surface).drawWithContent {
            drawContent()
            val line = 1.dp.toPx()
            drawRect(colors.outlineVariant.copy(alpha = share), Offset(size.width - line, 0f), Size(line, size.height))
        }.layout { measurable, constraints ->
            val full = constraints.maxWidth
            val width = if (open) narrow.roundToPx() else full
            val placeable = measurable.measure(constraints.copy(minWidth = width, maxWidth = width))
            layout(lerp(full, narrow.roundToPx(), share), placeable.height) { placeable.place(0, 0) }
        },
    ) { content() }
}

internal fun NavBackStackEntry.id(): String = arguments?.getString("id").orEmpty()

private fun AnimatedContentTransitionScope<NavBackStackEntry>.isTabSwitch(): Boolean {
    val roots = Tab.entries.map(Tab::route)
    return initialState.destination.route in roots && targetState.destination.route in roots
}

private fun AnimatedContentTransitionScope<NavBackStackEntry>.isListAndItem(): Boolean {
    val pair = setOf(Tab.Items.route, ITEM)
    return initialState.destination.route in pair && targetState.destination.route in pair
}

internal fun encodeRoute(value: String): String = android.net.Uri.encode(value)

private fun NavHostController.openRoot(route: String) {
    if (currentDestination?.route == route || popBackStack(route, inclusive = false)) return
    clearBackStack(route)
    navigate(route) {
        popUpTo(graph.startDestinationId) { saveState = true }
        launchSingleTop = true
    }
}

private fun NavHostController.goTo(route: String) {
    // The first tab lies under all others. Navigation would restore the last saved tab in its place.
    if (route == graph.findStartDestination().route) {
        popBackStack(route, inclusive = false, saveState = true)
        return
    }
    navigate(route) {
        popUpTo(graph.startDestinationId) { saveState = true }
        restoreState = true
        launchSingleTop = true
    }
}
