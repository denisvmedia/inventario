package com.github.denisvmedia.inventario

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
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Settings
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
internal fun Inventario(connections: Connections) {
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
            if (current.account == null) SignIn(current) { configuring = true }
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

private enum class Section(val route: String, @get:StringRes val title: Int) {
    Items("items", R.string.items), Places("places", R.string.places), Settings("settings", R.string.settings);

    @Composable fun Icon() {
        when (this) {
            Items -> GlyphIcon(Glyph.Box)
            Places -> GlyphIcon(Glyph.Rooms)
            Settings -> androidx.compose.material3.Icon(Icons.Filled.Settings, null)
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
    val isEdit = route == "new" || route == "edit/{id}"
    val section = Section.entries.firstOrNull { it.route == route } ?: Section.Items
    val message = remember { SnackbarHostState() }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val backDispatcher = LocalOnBackPressedDispatcherOwner.current?.onBackPressedDispatcher
    var reload by remember { mutableIntStateOf(0) }
    var search by rememberSaveable { mutableStateOf("") }
    var area by rememberSaveable { mutableStateOf("") }
    var unassigned by rememberSaveable { mutableStateOf(false) }
    val listState = rememberLazyListState()
    val photos = remember(active.connection, group.slug) { CoverPhotos(active.connection, group.slug) }
    var lastQuery by rememberSaveable { mutableStateOf("") }
    LaunchedEffect(search, area, unassigned) {
        val query = "$search\n$area\n$unassigned"
        if (lastQuery.isNotEmpty() && query != lastQuery) listState.scrollToItem(0)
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
        val nested = isEdit || details && !split
        Scaffold(
            containerColor = colors.background,
            topBar = {
                TopAppBar(
                    colors = TopAppBarDefaults.topAppBarColors(containerColor = colors.background),
                    title = {
                        if (section == Section.Items && !nested && !details) BrandLockup()
                        else Text(
                            if (isEdit) stringResource(if (route == "new") R.string.add_item else R.string.edit_item)
                            else stringResource(section.title),
                        )
                    },
                    navigationIcon = {
                        if (details || isEdit) IconButton(onClick = {
                            if (isEdit) backDispatcher?.onBackPressed() else nav.popBackStack()
                        }) {
                            Icon(Icons.AutoMirrored.Filled.ArrowBack, stringResource(R.string.back))
                        }
                    },
                    actions = {
                        if (isEdit) TextButton(onClick = changeServer) { Text(stringResource(R.string.change_server)) }
                        if (!isEdit && section == Section.Items) {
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
                    Section.entries.forEach { tab ->
                        NavigationBarItem(selected = section == tab, onClick = { nav.goTo(tab.route) },
                            icon = { tab.Icon() }, label = { Text(stringResource(tab.title)) })
                    }
                }
            },
        ) { padding ->
            Row(Modifier.fillMaxSize().padding(padding)) {
                if (rail && !isEdit) NavigationRail(containerColor = colors.surface) {
                    Section.entries.forEach { tab ->
                        NavigationRailItem(selected = section == tab, onClick = { nav.goTo(tab.route) },
                            icon = { tab.Icon() }, label = { Text(stringResource(tab.title)) })
                    }
                }
                val inventory: @Composable (Modifier, String?) -> Unit = { modifier, selected ->
                    ItemList(modifier, group, api, search, { search = it }, area, unassigned,
                        { area = it; unassigned = false }, { area = ""; unassigned = it }, areas.orEmpty(),
                        places.orEmpty(), listState, reload, { reload++ }, photos, selected, openItem, { nav.navigate("new") })
                }
                val detail: @Composable (String, Modifier) -> Unit = { id, modifier ->
                    ItemDetails(modifier, id, group, active.connection, api, places.orEmpty(), areas.orEmpty(), reload, photos,
                        { reload++ }, { nav.navigate("edit/${encodeRoute(id)}") }, message)
                }
                NavHost(nav, startDestination = Section.Items.route, modifier = Modifier.fillMaxSize()) {
                    composable(Section.Items.route) {
                        if (split) Row(Modifier.fillMaxSize()) {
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
                        if (split) Row(Modifier.fillMaxSize()) {
                            inventory(Modifier.width(listWidth), id)
                            VerticalDivider(Modifier.fillMaxHeight(), color = colors.outlineVariant)
                            key(id) { detail(id, Modifier.weight(1f).background(colors.surfaceContainerLow)) }
                        } else detail(id, Modifier.fillMaxSize())
                    }
                    composable(Section.Places.route) {
                        PlacesScreen(places, areas, placeError, { reload++ }, openArea)
                    }
                    composable(Section.Settings.route) {
                        SettingsScreen(active, group, api, changeServer, chooseGroup, signOut)
                    }
                    composable("new") {
                        if (group.canWrite) ItemEditor(null, active.scope, group, active.connection, api,
                            places.orEmpty(), areas.orEmpty(), { nav.popBackStack() }, { id ->
                                reload++
                                nav.navigate("item/${encodeRoute(id)}") {
                                    popUpTo("new") { inclusive = true }
                                }
                                scope.launch { message.showSnackbar(context.getString(R.string.saved)) }
                            })
                    }
                    composable("edit/{id}") { entry ->
                        if (group.canWrite) ItemEditor(entry.arguments!!.getString("id"), active.scope, group,
                            active.connection, api, places.orEmpty(), areas.orEmpty(), { nav.popBackStack() }, {
                                reload++
                                nav.popBackStack()
                                scope.launch { message.showSnackbar(context.getString(R.string.saved)) }
                            })
                    }
                }
            }
        }
    }
}

private fun encodeRoute(value: String): String = android.net.Uri.encode(value)
private fun NavHostController.goTo(route: String) {
    navigate(route) {
        popUpTo(graph.startDestinationId) { saveState = true }
        restoreState = true
        launchSingleTop = true
    }
}

@Composable
internal fun PlacesScreen(places: List<Place>?, areas: List<Area>?, failure: Failure?, retry: () -> Unit, openArea: (String) -> Unit) {
    if (failure != null) {
        Column(Modifier.padding(24.dp)) {
            ErrorText(failure)
            TextButton(onClick = retry) { Text(stringResource(R.string.retry)) }
        }
    } else if (places == null || areas == null) Loading()
    else if (places.isEmpty()) Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        EmptyInventory(Glyph.Rooms, stringResource(R.string.no_places))
    } else Box(Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
        LazyColumn(Modifier.widthIn(max = 780.dp).fillMaxSize(), contentPadding = PaddingValues(20.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)) {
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
                            Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
                                Text(place.name, style = MaterialTheme.typography.titleLarge,
                                    color = MaterialTheme.colorScheme.onSecondaryContainer)
                                if (place.address.isNotBlank()) Text(place.address, style = MaterialTheme.typography.bodyMedium,
                                    color = MaterialTheme.colorScheme.onSecondaryContainer)
                            }
                        }
                        areas.filter { it.locationId == place.id }.forEach { area ->
                            ListItem(
                                headlineContent = { Text(area.name, style = MaterialTheme.typography.titleMedium) },
                                leadingContent = { GlyphIcon(Glyph.Place, Modifier.size(20.dp)) },
                                trailingContent = { GlyphIcon(Glyph.Chevron, Modifier.size(16.dp)) },
                                modifier = Modifier.clickable { openArea(area.id) },
                                colors = ListItemDefaults.colors(containerColor = MaterialTheme.colorScheme.surface),
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun SettingsScreen(
    current: Active, group: Group, api: InventoryApi, changeServer: () -> Unit, chooseGroup: () -> Unit,
    signOut: suspend () -> Unit,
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
