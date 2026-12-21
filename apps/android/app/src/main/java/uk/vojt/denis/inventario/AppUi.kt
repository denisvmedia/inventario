package uk.vojt.denis.inventario

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.LocalOnBackPressedDispatcherOwner
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.annotation.StringRes
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavHostController
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import com.journeyapps.barcodescanner.ScanContract
import com.journeyapps.barcodescanner.ScanOptions
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File

@Composable
internal fun Inventario(connections: Connections, mobileSignIn: MobileSignIn) {
    val active by connections.active.collectAsStateWithLifecycle()
    var configuring by rememberSaveable { mutableStateOf(false) }
    val current = active
    val screens = rememberSaveableStateHolder()
    val stateKey = current?.let { "${it.scope}:${it.account?.id.orEmpty()}" }
    var previousKey by rememberSaveable { mutableStateOf<String?>(null) }
    val context = LocalContext.current
    LaunchedEffect(stateKey) {
        previousKey?.takeIf { it != stateKey }?.let(screens::removeState)
        previousKey = stateKey
    }
    LaunchedEffect(current?.scope) {
        val keep = current?.scope ?: return@LaunchedEffect
        withContext(Dispatchers.IO) {
            File(context.filesDir, "capture").listFiles()?.filter { it.name != keep }?.forEach { it.deleteRecursively() }
        }
    }
    if (current == null) {
        ServerSetup(current?.connection?.endpoint, connections, { configuring = false }, { configuring = false })
    } else {
        screens.SaveableStateProvider(stateKey!!) {
            if (current.account == null) SignIn(current, mobileSignIn) { configuring = true }
            else SignedIn(current, connections) { configuring = true }
        }
        if (configuring) {
            Dialog(
                onDismissRequest = { configuring = false },
                properties = DialogProperties(usePlatformDefaultWidth = false),
            ) {
                Surface(Modifier.fillMaxSize()) {
                    ServerSetup(current.connection.endpoint, connections, { configuring = false }, { configuring = false })
                }
            }
        }
    }
}

@Composable
private fun SignedIn(current: Active, connections: Connections, changeServer: () -> Unit) {
    val api = remember(current.connection) { InventoryApi(current.connection) }
    var groups by remember { mutableStateOf<List<Group>?>(null) }
    var groupSlug by rememberSaveable { mutableStateOf("") }
    var choosing by rememberSaveable { mutableStateOf(false) }
    var failure by remember { mutableStateOf<Failure?>(null) }
    var retry by remember { mutableIntStateOf(0) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(api, retry) {
        failure = null
        attempt({ failure = it }) {
            val available = api.groups()
            groups = available
            if (available.size == 1) groupSlug = available.single().slug
        }
    }
    val group = groups?.firstOrNull { it.slug == groupSlug }
    if (group == null) {
        SingleForm(stringResource(R.string.choose_group), current.account?.email) {
            ErrorText(failure)
            when {
                failure != null -> Button(onClick = { retry++ }) { Text(stringResource(R.string.retry)) }
                groups == null -> LinearProgressIndicator(Modifier.fillMaxWidth())
                groups?.isEmpty() == true -> Text(stringResource(R.string.no_groups))
                else -> groups.orEmpty().forEach { available ->
                    OutlinedButton(onClick = { groupSlug = available.slug }, modifier = Modifier.fillMaxWidth()) {
                        Text(available.name)
                    }
                }
            }
            TextButton(onClick = changeServer) { Text(stringResource(R.string.change_server)) }
            TextButton(onClick = { scope.launch { attempt({ failure = it }) { connections.signOut(current) } } }) {
                Text(stringResource(R.string.sign_out))
            }
        }
    } else {
        key(group.slug) {
            InventoryWorkspace(
                current, group, api, changeServer, { choosing = true },
                { connections.signOut(current) },
            )
        }
    }
    if (choosing) {
        AlertDialog(
            onDismissRequest = { choosing = false },
            title = { Text(stringResource(R.string.choose_group)) },
            text = {
                Column(Modifier.heightIn(max = 400.dp).verticalScroll(rememberScrollState())) {
                    groups.orEmpty().forEach { option ->
                        ListItem(
                            headlineContent = { Text(option.name) },
                            leadingContent = { GlyphTile(Glyph.Box) },
                            supportingContent = if (option.canWrite) null else {
                                { Text(stringResource(R.string.read_only)) }
                            },
                            modifier = Modifier.clickable { groupSlug = option.slug; choosing = false },
                        )
                    }
                }
            },
            confirmButton = { TextButton(onClick = { choosing = false }) { Text(stringResource(R.string.close)) } },
        )
    }
}

private enum class Section(val route: String, @get:StringRes val title: Int, val tracking: TrackingKind? = null) {
    Items("items", R.string.items), Places("places", R.string.places),
    Files("files", R.string.files), Inbox("inbox", R.string.inbox),
    Loans(TrackingKind.Loans), Service(TrackingKind.Service),
    Warranties(TrackingKind.Warranties), Upcoming(TrackingKind.Upcoming),
    Settings("settings", R.string.settings), More("more", R.string.nav_more);

    constructor(tracking: TrackingKind) : this(tracking.path, tracking.label, tracking)

    @Composable fun Icon() {
        when (this) {
            Items -> GlyphIcon(Glyph.Box)
            Places -> GlyphIcon(Glyph.Rooms)
            Files -> GlyphIcon(Glyph.Document)
            Inbox -> GlyphIcon(Glyph.Receipt)
            Settings -> androidx.compose.material3.Icon(Icons.Filled.Settings, null)
            More -> androidx.compose.material3.Icon(Icons.Filled.MoreVert, null)
            Loans, Service, Warranties, Upcoming -> GlyphIcon(checkNotNull(tracking).glyph)
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun InventoryWorkspace(
    active: Active, group: Group, api: InventoryApi, changeServer: () -> Unit, chooseGroup: () -> Unit,
    signOut: suspend () -> Unit,
) {
    val nav = rememberNavController()
    val destination by nav.currentBackStackEntryAsState()
    val route = destination?.destination?.route ?: Section.Items.route
    val isDraft = route == "draft/{id}"
    val isBatch = route == "batch/{id}"
    val isEdit = route == "new" || route == "edit/{id}" || isDraft
    val sectionRoute = if (route == "item/{id}") nav.previousBackStackEntry?.destination?.route else route
    val section = when {
        route == "trash" || route == "reports" || route == "web-tools" -> Section.Settings
        isBatch || isDraft -> Section.Inbox
        else -> Section.entries.firstOrNull { it.route == sectionRoute } ?: Section.Items
    }
    val message = remember { SnackbarHostState() }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val backDispatcher = LocalOnBackPressedDispatcherOwner.current?.onBackPressedDispatcher
    var reload by remember { mutableIntStateOf(0) }
    var search by rememberSaveable { mutableStateOf("") }
    var area by rememberSaveable { mutableStateOf("") }
    var unassigned by rememberSaveable { mutableStateOf(false) }
    var itemType by rememberSaveable { mutableStateOf("") }
    var itemStatus by rememberSaveable { mutableStateOf("") }
    var itemSort by rememberSaveable { mutableStateOf("") }
    var warranty by rememberSaveable { mutableStateOf("") }
    var onlyLent by rememberSaveable { mutableStateOf(false) }
    val layout = rememberInventoryLayout()
    val photos = remember(active.connection, group.slug) { CoverPhotos(active.connection, group.slug) }
    var lastQuery by rememberSaveable { mutableStateOf("") }
    LaunchedEffect(search, area, unassigned, itemType, itemStatus, itemSort, warranty, onlyLent) {
        val query = listOf(search, area, unassigned, itemType, itemStatus, itemSort, warranty, onlyLent).joinToString("\n")
        if (lastQuery.isNotEmpty() && query != lastQuery) layout.resetScroll()
        lastQuery = query
    }
    var places by remember { mutableStateOf<List<Place>?>(null) }
    var areas by remember { mutableStateOf<List<Area>?>(null) }
    var placeError by remember { mutableStateOf<Failure?>(null) }
    LaunchedEffect(api, reload) {
        placeError = null
        attempt({ placeError = it }) {
            places = api.locations(group.slug)
            areas = api.areas(group.slug)
        }
    }
    val openItem: (String) -> Unit = { id -> nav.navigate("item/${encodeRoute(id)}") { launchSingleTop = true } }
    val openArea: (String) -> Unit = { id ->
        area = id
        unassigned = false
        nav.clearBackStack(Section.Items.route)
        nav.navigate(Section.Items.route) {
            popUpTo(Section.Items.route)
            launchSingleTop = true
        }
    }
    fun openLabel(value: String) {
        val label = active.connection.endpoint.label(value)
        if (label == null || label.group != group.slug) {
            scope.launch { message.showSnackbar(context.getString(R.string.error_label)) }
        } else if (label.area) openArea(label.id) else openItem(label.id)
    }
    var scanMenu by remember { mutableStateOf(false) }
    val scanner = rememberLauncherForActivityResult(ScanContract()) { result -> result.contents?.let(::openLabel) }
    val imageScan = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri != null) scope.launch {
            attempt({ code -> scope.launch { message.showSnackbar(context.getString(code.message())) } }) {
                val result = readQr(context, active.scope, uri)
                withContext(Dispatchers.Main.immediate) { openLabel(result) }
            }
        }
    }
    fun launchScanner() {
        try {
            scanner.launch(ScanOptions().setDesiredBarcodeFormats(ScanOptions.QR_CODE)
                .setOrientationLocked(false).setBeepEnabled(false)
                .setPrompt(context.getString(R.string.scan_label)))
        } catch (_: Exception) {
            scope.launch { message.showSnackbar(context.getString(R.string.error_camera)) }
        }
    }
    val cameraPermission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (granted) launchScanner()
        else scope.launch { message.showSnackbar(context.getString(R.string.camera_denied)) }
    }
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val rail = maxWidth >= 600.dp
        val split = maxWidth >= 840.dp
        val listWidth = (maxWidth * 0.39f).coerceIn(320.dp, 472.dp)
        val colors = MaterialTheme.colorScheme
        val details = route == "item/{id}"
        val trash = route == "trash"
        val reports = route == "reports"
        val webTools = route == "web-tools"
        val fromMore = !rail && nav.previousBackStackEntry?.destination?.route == Section.More.route
        val nested = isEdit || trash || reports || webTools || isBatch || details && !split
        Scaffold(
            containerColor = colors.background,
            topBar = {
                TopAppBar(
                    colors = TopAppBarDefaults.topAppBarColors(containerColor = colors.background),
                    title = {
                        if (section == Section.Items && !nested && !details) BrandLockup()
                        else Text(
                            stringResource(when {
                                isDraft -> R.string.edit_draft
                                route == "new" -> R.string.add_item
                                isEdit -> R.string.edit_item
                                trash -> R.string.trash
                                reports -> R.string.reports
                                webTools -> R.string.web_tools
                                isBatch -> R.string.review_batch
                                else -> section.title
                            }),
                        )
                    },
                    navigationIcon = {
                        if (details || isEdit || trash || reports || webTools || isBatch || fromMore) IconButton(onClick = {
                            if (isEdit) backDispatcher?.onBackPressed() else nav.popBackStack()
                        }) {
                            Icon(Icons.AutoMirrored.Filled.ArrowBack, stringResource(R.string.back))
                        }
                    },
                    actions = {
                        if (!isEdit && !trash && section == Section.Items) {
                            Box {
                                FilledTonalIconButton(onClick = { scanMenu = true }, modifier = Modifier.padding(end = 10.dp)) {
                                    GlyphIcon(Glyph.Scan, description = stringResource(R.string.scan_label))
                                }
                                DropdownMenu(expanded = scanMenu, onDismissRequest = { scanMenu = false }) {
                                    DropdownMenuItem(text = { Text(stringResource(R.string.scan_label)) },
                                        leadingIcon = { GlyphIcon(Glyph.Scan) }, onClick = {
                                        scanMenu = false
                                        val permission = android.Manifest.permission.CAMERA
                                        if (androidx.core.content.ContextCompat.checkSelfPermission(context, permission) ==
                                            android.content.pm.PackageManager.PERMISSION_GRANTED) launchScanner()
                                        else cameraPermission.launch(permission)
                                    })
                                    DropdownMenuItem(text = { Text(stringResource(R.string.label_alternative)) },
                                        leadingIcon = { GlyphIcon(Glyph.Photo) }, onClick = {
                                        scanMenu = false
                                        imageScan.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
                                    })
                                }
                            }
                        }
                    },
                )
            },
            snackbarHost = { SnackbarHost(message) },
            bottomBar = {
                if (!rail && !nested) NavigationBar(containerColor = colors.surface, tonalElevation = 0.dp) {
                    val tabs = listOf(Section.Items, Section.Places, Section.Files, Section.Inbox, Section.More)
                    tabs.forEach { tab ->
                        NavigationBarItem(selected = section == tab || tab == Section.More && section !in tabs,
                            onClick = { if (tab == Section.More) nav.openRoot(tab.route) else nav.goTo(tab.route) },
                            icon = { tab.Icon() }, label = { Text(stringResource(tab.title)) })
                    }
                }
            },
        ) { padding ->
            Row(Modifier.fillMaxSize().padding(padding)) {
                if (rail && !isEdit) NavigationRail(containerColor = colors.surface, modifier = Modifier.width(100.dp)) {
                    Column(Modifier.fillMaxHeight().verticalScroll(rememberScrollState())) {
                        Section.entries.filter { it != Section.More }.forEach { tab ->
                            NavigationRailItem(selected = section == tab, onClick = { nav.goTo(tab.route) },
                                icon = { tab.Icon() }, label = { Text(stringResource(tab.title)) })
                        }
                    }
                }
                val inventory: @Composable (Modifier, String?) -> Unit = { modifier, selected ->
                    ItemList(modifier, group, api, search, { search = it }, area, unassigned,
                        { area = it; unassigned = false }, { area = ""; unassigned = it }, areas.orEmpty(),
                        places.orEmpty(), layout, reload, { reload++ }, photos, selected, openItem, { nav.navigate("new") },
                        itemType, itemStatus, itemSort, warranty, onlyLent, { type, status, sort, warrantyStatus, lent ->
                            itemType = type
                            itemStatus = status
                            itemSort = sort
                            warranty = warrantyStatus
                            onlyLent = lent
                        })
                }
                val detail: @Composable (String, Modifier) -> Unit = { id, modifier ->
                    ItemDetails(modifier, id, group, active.connection, api, places.orEmpty(), areas.orEmpty(), reload, photos,
                        refresh = { reload++ }, edit = { nav.navigate("edit/${encodeRoute(id)}") },
                        deleted = {
                            reload++
                            nav.popBackStack()
                            scope.launch { message.showSnackbar(context.getString(R.string.item_trashed)) }
                        }, message = message)
                }
                fun afterDraftSaved() {
                    reload++
                    nav.popBackStack()
                    nav.openRoot(Section.Inbox.route)
                    scope.launch { message.showSnackbar(context.getString(R.string.draft_saved)) }
                }
                NavHost(nav, startDestination = Section.Items.route, modifier = Modifier.fillMaxSize()) {
                    composable(Section.Items.route) {
                        if (split && !layout.showGrid) Row(Modifier.fillMaxSize()) {
                            inventory(Modifier.width(listWidth), null)
                            VerticalDivider(Modifier.fillMaxHeight(), color = colors.outlineVariant)
                            Box(Modifier.weight(1f).fillMaxHeight().background(colors.surfaceContainerLow).padding(24.dp),
                                contentAlignment = Alignment.Center) {
                                EmptyInventory(Glyph.Box, stringResource(R.string.select_item))
                            }
                        } else inventory(Modifier.fillMaxSize(), null)
                    }
                    composable("item/{id}") { entry ->
                        val id = entry.arguments!!.getString("id")!!
                        if (split && section == Section.Items) Row(Modifier.fillMaxSize()) {
                            inventory(Modifier.width(listWidth), id)
                            VerticalDivider(Modifier.fillMaxHeight(), color = colors.outlineVariant)
                            key(id) { detail(id, Modifier.weight(1f).background(colors.surfaceContainerLow)) }
                        } else detail(id, Modifier.fillMaxSize())
                    }
                    composable(Section.Places.route) {
                        PlacesScreen(places, areas, placeError, group, api, { reload++ }, openArea) { deletedArea ->
                            if (area == deletedArea) {
                                area = ""
                                unassigned = false
                            }
                        }
                    }
                    composable(Section.Files.route) {
                        FilesScreen(active, group, api, reload, { reload++ }, message,
                            openBatch = { nav.navigate("batch/${encodeRoute(it)}") })
                    }
                    composable(Section.Inbox.route) {
                        InboxScreen(group, api, reload, { reload++ }, openItem,
                            openDraft = { nav.navigate("draft/${encodeRoute(it)}") },
                            openBatch = { nav.navigate("batch/${encodeRoute(it)}") })
                    }
                    composable(Section.More.route) { MoreSections { nav.navigate(it.route) { launchSingleTop = true } } }
                    Section.entries.forEach { tab ->
                        val kind = tab.tracking ?: return@forEach
                        composable(tab.route) {
                            TrackingScreen(group, active.connection.endpoint, api, kind, photos, reload, openItem)
                        }
                    }
                    composable(Section.Settings.route) {
                        SettingsScreen(active, group, api, changeServer, chooseGroup, signOut,
                            openTrash = { nav.navigate("trash") }, openReports = { nav.navigate("reports") },
                            openWebTools = { nav.navigate("web-tools") })
                    }
                    composable("trash") { if (group.canWrite) TrashScreen(group, api, message) { reload++ } }
                    composable("reports") { ReportsScreen(group, api) }
                    composable("web-tools") { WebTools(active.connection.endpoint, group) }
                    composable("new") {
                        if (group.canWrite) ItemEditor(null, active.scope, group, active.connection, api,
                            places.orEmpty(), areas.orEmpty(), { nav.popBackStack() }, done = { id ->
                                reload++
                                nav.navigate("item/${encodeRoute(id)}") {
                                    popUpTo("new") { inclusive = true }
                                }
                                scope.launch { message.showSnackbar(context.getString(R.string.saved)) }
                            }, afterDraftSaved = ::afterDraftSaved)
                    }
                    composable("edit/{id}") { entry ->
                        if (group.canWrite) ItemEditor(entry.arguments!!.getString("id"), active.scope, group,
                            active.connection, api, places.orEmpty(), areas.orEmpty(), { nav.popBackStack() }, done = {
                                reload++
                                nav.popBackStack()
                                scope.launch { message.showSnackbar(context.getString(R.string.saved)) }
                            }, afterDraftSaved = ::afterDraftSaved)
                    }
                    composable("draft/{id}") { entry ->
                        if (group.canWrite) ItemEditor(null, active.scope, group, active.connection, api,
                            places.orEmpty(), areas.orEmpty(), { nav.popBackStack() }, done = { id ->
                                reload++
                                nav.navigate("item/${encodeRoute(id)}") { popUpTo("draft/{id}") { inclusive = true } }
                                scope.launch { message.showSnackbar(context.getString(R.string.saved)) }
                            }, resumeDraft = entry.arguments!!.getString("id")!!, afterDraftSaved = ::afterDraftSaved)
                    }
                    composable("batch/{id}") { entry ->
                        BatchReview(group, api, entry.arguments!!.getString("id")!!,
                            openDraft = { nav.navigate("draft/${encodeRoute(it)}") },
                            openFiles = { nav.popBackStack(); nav.openRoot(Section.Files.route) },
                            done = { reload++; nav.popBackStack() })
                    }
                }
            }
        }
    }
}

@Composable
private fun MoreSections(open: (Section) -> Unit) {
    LazyColumn(
        Modifier.fillMaxSize(), contentPadding = PaddingValues(18.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        items(Section.entries.filter { it.tracking != null || it == Section.Settings }) { tab ->
            Surface(
                onClick = { open(tab) }, shape = MaterialTheme.shapes.large,
                color = MaterialTheme.colorScheme.surface,
            ) {
                Row(
                    Modifier.fillMaxWidth().padding(16.dp), verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    tab.Icon()
                    Text(stringResource(tab.title), Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
                    GlyphIcon(Glyph.Chevron, Modifier.size(18.dp))
                }
            }
        }
    }
}

private fun encodeRoute(value: String): String = android.net.Uri.encode(value)
private fun NavHostController.openRoot(route: String) {
    if (currentDestination?.route == route || popBackStack(route, inclusive = false)) return
    clearBackStack(route)
    navigate(route) {
        popUpTo(graph.startDestinationId) { saveState = true }
        launchSingleTop = true
    }
}

private fun NavHostController.goTo(route: String) {
    navigate(route) {
        popUpTo(graph.startDestinationId) { saveState = true }
        restoreState = true
        launchSingleTop = true
    }
}

@Composable
internal fun PlacesScreen(
    places: List<Place>?, areas: List<Area>?, failure: Failure?, group: Group, api: InventoryApi,
    reload: () -> Unit, openArea: (String) -> Unit, clearArea: (String) -> Unit,
) {
    var editing by rememberSaveable { mutableStateOf(false) }
    var editingArea by rememberSaveable { mutableStateOf(false) }
    var storageId by rememberSaveable { mutableStateOf<String?>(null) }
    var parentId by rememberSaveable { mutableStateOf("") }
    fun edit(isArea: Boolean, id: String? = null, parent: String = "") {
        editingArea = isArea
        storageId = id
        parentId = parent
        editing = true
    }

    if (failure != null) {
        Column(Modifier.padding(24.dp)) {
            ErrorText(failure)
            TextButton(onClick = reload) { Text(stringResource(R.string.retry)) }
        }
    } else if (places == null || areas == null) Loading()
    else Box(Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
        LazyColumn(Modifier.widthIn(max = 780.dp).fillMaxSize(), contentPadding = PaddingValues(20.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)) {
            if (group.canManagePlaces) item {
                Button(onClick = { edit(false) }) {
                    Icon(Icons.Filled.Add, null)
                    Spacer(Modifier.width(6.dp))
                    Text(stringResource(R.string.add_location))
                }
            }
            if (places.isEmpty()) item {
                EmptyInventory(Glyph.Rooms, stringResource(R.string.no_places))
            }
            items(places, key = Place::id) { place ->
                Surface(
                    Modifier.fillMaxWidth(), shape = MaterialTheme.shapes.extraLarge,
                    color = MaterialTheme.colorScheme.surface,
                    border = androidx.compose.foundation.BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
                ) {
                    Column {
                        Row(Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.secondaryContainer).padding(15.dp),
                            horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                            GlyphIcon(Glyph.Rooms, Modifier.size(29.dp), tint = MaterialTheme.colorScheme.onSecondaryContainer)
                            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                                Text(place.name, style = MaterialTheme.typography.titleLarge,
                                    color = MaterialTheme.colorScheme.onSecondaryContainer)
                                if (place.address.isNotBlank()) Text(place.address, style = MaterialTheme.typography.bodyMedium,
                                    color = MaterialTheme.colorScheme.onSecondaryContainer)
                            }
                            if (group.canManagePlaces) IconButton(onClick = { edit(false, place.id) }) {
                                Icon(Icons.Filled.Edit, stringResource(R.string.edit_named_place, place.name))
                            }
                        }
                        areas.filter { it.locationId == place.id }.forEach { area ->
                            ListItem(
                                headlineContent = { Text(area.name, style = MaterialTheme.typography.titleMedium) },
                                leadingContent = { GlyphIcon(Glyph.Place, Modifier.size(20.dp)) },
                                trailingContent = {
                                    if (group.canManagePlaces) IconButton(onClick = { edit(true, area.id, place.id) }) {
                                        Icon(Icons.Filled.Edit, stringResource(R.string.edit_named_place, area.name))
                                    } else GlyphIcon(Glyph.Chevron, Modifier.size(16.dp))
                                },
                                modifier = Modifier.clickable { openArea(area.id) },
                                colors = ListItemDefaults.colors(containerColor = MaterialTheme.colorScheme.surface),
                            )
                        }
                        if (group.canManagePlaces) TextButton(
                            onClick = { edit(true, parent = place.id) },
                            modifier = Modifier.padding(start = 12.dp, bottom = 5.dp),
                        ) {
                            Icon(Icons.Filled.Add, null, Modifier.size(18.dp))
                            Spacer(Modifier.width(6.dp))
                            Text(stringResource(R.string.add_area))
                        }
                    }
                }
            }
        }
        if (editing) StorageEditor(
            editingArea, storageId, parentId, group, api, places, areas,
            close = { editing = false },
            saved = { deleted ->
                if (deleted) {
                    if (editingArea) storageId?.let(clearArea)
                    else areas.filter { it.locationId == storageId }.forEach { clearArea(it.id) }
                }
                editing = false
                reload()
            },
        )
    }
}

@Composable
private fun SettingsScreen(
    current: Active, group: Group, api: InventoryApi, changeServer: () -> Unit, chooseGroup: () -> Unit,
    signOut: suspend () -> Unit, openTrash: () -> Unit, openReports: () -> Unit, openWebTools: () -> Unit,
) {
    val user = current.account ?: return
    var deleting by rememberSaveable { mutableStateOf(false) }
    var password by remember { mutableStateOf("") }
    var failure by remember { mutableStateOf<Failure?>(null) }
    var busy by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    fun perform(work: suspend () -> Unit) {
        failure = null
        busy = true
        scope.launch {
            try { attempt({ failure = it }, work) } finally { busy = false }
        }
    }
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
        Column(
            Modifier.widthIn(max = 620.dp).fillMaxWidth().verticalScroll(rememberScrollState()).padding(24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                GlyphTile(Glyph.Shield, size = 56.dp, glyphSize = 29.dp)
                Column {
                    Text(user.name.ifBlank { user.email }, style = MaterialTheme.typography.headlineSmall)
                    if (user.name.isNotBlank()) Text(user.email, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
            SettingsPanel(Glyph.Server, current.connection.endpoint.display, null,
                stringResource(R.string.change_server), !busy, changeServer)
            SettingsPanel(Glyph.Box, group.name, if (group.canWrite) null else stringResource(R.string.read_only),
                stringResource(R.string.change_group), !busy, chooseGroup)
            if (group.canWrite) SettingsPanel(Glyph.Box, stringResource(R.string.trash), null,
                stringResource(R.string.view_trash), !busy, openTrash)
            SettingsPanel(Glyph.Document, stringResource(R.string.reports), null,
                stringResource(R.string.view_reports), !busy, openReports)
            SettingsPanel(Glyph.Link, stringResource(R.string.web_tools), null,
                stringResource(R.string.view_web_tools), !busy, openWebTools)
            TextButton(enabled = !busy, onClick = { perform(signOut) }) { Text(stringResource(R.string.sign_out)) }
            TextButton(enabled = !busy, onClick = { failure = null; deleting = true }) {
                Text(stringResource(R.string.delete_account), color = MaterialTheme.colorScheme.error)
            }
            if (!deleting) ErrorText(failure)
            TextButton(onClick = {
                val language = java.util.Locale.getDefault().language
                val localePath = if (language in setOf("cs", "ru")) "$language/" else ""
                val uri = android.net.Uri.parse("https://denisvmedia.github.io/inventario/edge/${localePath}android/#privacy")
                try {
                    context.startActivity(android.content.Intent(android.content.Intent.ACTION_VIEW, uri))
                } catch (_: android.content.ActivityNotFoundException) {
                    failure = Failure.Missing
                }
            }) { Text(stringResource(R.string.privacy)) }
            AboutAndLicensesButton()
            Text(stringResource(R.string.app_version, BuildConfig.VERSION_NAME), style = MaterialTheme.typography.bodySmall)
        }
    }
    if (deleting) {
        AlertDialog(
            onDismissRequest = { if (!busy) { deleting = false; password = ""; failure = null } },
            title = { Text(stringResource(R.string.delete_account)) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Text(stringResource(R.string.delete_intro))
                    OutlinedTextField(
                        password, { password = it }, enabled = !busy, singleLine = true,
                        label = { Text(stringResource(R.string.password)) }, visualTransformation = PasswordVisualTransformation(),
                    )
                    if (failure != null) Text(stringResource(R.string.deletion_error), color = MaterialTheme.colorScheme.error)
                }
            },
            confirmButton = {
                TextButton(enabled = !busy && password.isNotBlank(), onClick = {
                    perform {
                        api.deleteAccount(password)
                        password = ""
                        deleting = false
                        signOut()
                    }
                }) { Text(stringResource(R.string.delete_confirm)) }
            },
            dismissButton = {
                TextButton(enabled = !busy, onClick = { deleting = false; password = ""; failure = null }) {
                    Text(stringResource(R.string.cancel))
                }
            },
        )
    }
}


@Composable
private fun SettingsPanel(glyph: Glyph, title: String, description: String?, action: String, enabled: Boolean, click: () -> Unit) {
    Surface(Modifier.fillMaxWidth(), shape = MaterialTheme.shapes.large,
        color = MaterialTheme.colorScheme.surface,
        border = androidx.compose.foundation.BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant)) {
        Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                GlyphTile(glyph)
                Column {
                    Text(title, style = MaterialTheme.typography.titleMedium)
                    if (description != null) Text(description, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
            TextButton(onClick = click, enabled = enabled) { Text(action) }
        }
    }
}
