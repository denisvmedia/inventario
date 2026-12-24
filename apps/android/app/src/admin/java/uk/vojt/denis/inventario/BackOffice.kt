package uk.vojt.denis.inventario

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.LazyGridScope
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.rememberNavController
import java.time.LocalDate
import java.time.ZoneOffset
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private const val PLATFORM_ADMIN = "platform_admin"

/** What the pages of the server administration share. */
internal class Office(
    val api: InventoryApi, role: String, val message: SnackbarHostState, private val scope: CoroutineScope, private val text: (Int) -> String,
) {
    /** A support agent looks and helps, but does not change tenants or act as somebody else. The server decides, this only hides buttons. */
    var full by mutableStateOf(role == PLATFORM_ADMIN)

    /** Goes up after every change, so that the pages below the open one read their lists again. */
    var changes by mutableIntStateOf(0)
        private set

    fun changed(done: Int) {
        changes++
        scope.launch { message.showSnackbar(text(done)) }
    }
}

/** The administration of the whole server. */
@Composable
internal fun BackOffice(current: Active, acting: Acting, signOut: suspend () -> Unit, changeServer: () -> Unit) {
    val account = current.account ?: return
    val context = LocalContext.current
    val message = remember { SnackbarHostState() }
    val resources = LocalResources.current
    val scope = rememberCoroutineScope()
    val office = remember(current.connection) { Office(InventoryApi(current.connection), account.role, message, scope) { resources.getString(it) } }
    val profile = rememberLoaded(office) { Record.of(office.api.call("backoffice", "auth", "me")) }.value
    LaunchedEffect(profile) { if (profile != null) office.full = profile.text("role") == PLATFORM_ADMIN }
    val nav = rememberNavController()
    fun open(kind: String, id: String) = nav.navigate("$kind/${encodeRoute(id)}")
    fun back() { nav.popBackStack() }
    Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.surface)) {
        CompositionLocalProvider(LocalBottomSpace provides WindowInsets.navigationBars, LocalPortrait provides remember { mutableStateOf(null) }) {
            NavHost(nav, "home", Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Horizontal)),
                enterTransition = { PageMotion.enter }, exitTransition = { PageMotion.exit },
                popEnterTransition = { PageMotion.popEnter }, popExitTransition = { PageMotion.popExit }) {
                composable("home") { OfficeHome(office, account, { nav.navigate("settings") }, ::open) }
                composable("tenant/{id}") { TenantPage(office, it.id(), ::back, ::open) }
                composable("inventory/{id}") { OfficeInventoryPage(office, it.id(), ::back, ::open) }
                composable("user/{id}") { OfficeUserPage(office, it.id(), acting, ::back, ::open) }
                composable("settings") { OfficeSettings(current, account, profile, signOut, changeServer, ::back) { page -> nav.navigate(page) } }
                composable("app-lock") { AppLockScreen(context.appLock, message, ::back) }
                composable("about") { AboutScreen(::back) }
            }
        }
        SystemButtonStrip()
        SnackbarHost(message, Modifier.align(Alignment.BottomCenter).navigationBarsPadding().imePadding().padding(bottom = 72.dp))
    }
}

@Composable
internal fun OperatorSignIn(active: Active, locked: Boolean, changeServer: () -> Unit) {
    val connection = active.connection
    var email by rememberSaveable { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var token by remember { mutableStateOf("") }
    var code by remember { mutableStateOf("") }
    var backup by rememberSaveable { mutableStateOf(false) }
    val mutation = rememberMutation()
    val second = token.isNotEmpty()
    // A code that is on its way signs the operator in, so the page waits for the answer.
    fun leave() { if (!mutation.busy) { token = ""; code = ""; mutation.reset() } }
    BackHandler(second, ::leave)
    fun submit() = mutation.run({}) {
        val result = try {
            if (second) connection.verify(token, code, backup) else connection.login(email.trim(), password)
        } finally { password = ""; code = "" }
        if (result is LoginResult.Challenge) token = result.token
    }
    val ready = !mutation.busy && if (second) code.isNotBlank() else email.isNotBlank() && password.isNotBlank()
    SingleForm(stringResource(if (second) R.string.mfa_title else R.string.sign_in), stringResource(R.string.office_sign_in_intro).takeUnless { second }) {
        SessionEnded(active)
        ServerRow(connection.endpoint, !mutation.busy, changeServer)
        if (second) CodeFields(code, { code = it }, backup, { backup = it; code = ""; mutation.reset() }, !mutation.busy) { if (ready) submit() }
        else {
            EmailField(email, { email = it; mutation.reset() }, !mutation.busy, stringResource(R.string.operator_email))
            PasswordField(password, { password = it }, stringResource(R.string.password), enabled = !mutation.busy) { if (ready) submit() }
        }
        if (mutation.busy) LinearProgressIndicator(Modifier.fillMaxWidth())
        ErrorText(mutation.failure)
        if (mutation.failure == Failure.OperatorTwoStep) SelectionContainer {
            Surface(shape = MaterialTheme.shapes.medium, color = MaterialTheme.colorScheme.surfaceContainerHigh) {
                Text("inventario backoffice mfa setup --email ${email.trim()}", Modifier.fillMaxWidth().padding(14.dp),
                    fontFamily = FontFamily.Monospace, style = MaterialTheme.typography.bodyMedium)
            }
        }
        Button(::submit, Modifier.fillMaxWidth(), enabled = ready) { Text(stringResource(if (second) R.string.verify else R.string.sign_in)) }
        if (second) TextButton(::leave, enabled = !mutation.busy) { Text(stringResource(R.string.cancel)) }
        else if (!locked) Text(stringResource(R.string.stay_signed_in_later), style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
private fun OfficeHome(office: Office, account: Account, settings: () -> Unit, open: (String, String) -> Unit) {
    val pager = rememberPagerState { 3 }
    var adding by rememberSaveable { mutableStateOf(false) }
    AppScreen(
        { ScreenTitle(stringResource(R.string.office)) }, hidesOnScroll = false, fill = true,
        actions = { IconButton(settings) { Avatar(account.name.ifBlank { account.email }, 32.dp, stringResource(R.string.settings), own = false) } },
        fab = {
            if (pager.currentPage == 0 && office.full) ExtendedFloatingActionButton(onClick = { adding = true }, text = { Text(stringResource(R.string.new_tenant)) },
                icon = { GlyphIcon(Glyph.Add, description = stringResource(R.string.new_tenant)) })
        },
    ) { padding ->
        OfficeTabs(pager, listOf(R.string.tenants, R.string.inventories, R.string.failed_jobs_short), padding) { page, bottom ->
            when (page) {
                0 -> TenantList(office, bottom) { open("tenant", it) }
                1 -> InventoryList(office, "", bottom) { open("inventory", it) }
                else -> JobList(office, bottom, open)
            }
        }
    }
    if (adding) TenantForm(office, null) { adding = false }
}

@Composable
private fun OfficeSettings(
    current: Active, account: Account, profile: Record?, signOut: suspend () -> Unit, changeServer: () -> Unit, back: () -> Unit, open: (String) -> Unit,
) {
    var leaving by rememberSaveable { mutableStateOf(false) }
    val mutation = rememberMutation()
    AppScreen({ ScreenTitle(stringResource(R.string.settings)) }, back = back, hidesOnScroll = false, fill = false) { padding ->
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(padding)) {
            Row(Modifier.padding(16.dp), horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
                Avatar(account.name.ifBlank { account.email }, 52.dp, "", own = false)
                Column {
                    Text(account.name.ifBlank { account.email }, style = MaterialTheme.typography.titleMedium)
                    if (account.name.isNotBlank()) Text(account.email, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
            if (profile != null) {
                Fact(R.string.role, stringResource(if (profile.text("role") == PLATFORM_ADMIN) R.string.platform_admin else R.string.support_agent))
                Fact(R.string.two_step, stringResource(if (profile.flag("mfa_enforced")) R.string.two_step_required else R.string.two_step_optional))
                profile.text("last_login_at").takeIf(String::isNotBlank)?.let { Fact(R.string.last_sign_in, momentText(it)) }
            }
            SectionLabel(stringResource(R.string.settings_app))
            AppSettings(current, changeServer, open)
            SectionLabel(stringResource(R.string.settings_account))
            SettingsRow(Glyph.Logout, stringResource(R.string.sign_out)) { mutation.reset(); leaving = true }
        }
    }
    if (leaving) ConfirmInventoryAction(R.string.sign_out, stringResource(R.string.sign_out_confirmation), mutation.busy, mutation.failure,
        { leaving = false }) { mutation.run({ leaving = false }, signOut) }
}

/** Tabs over pages that can be swiped. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun OfficeTabs(
    pager: androidx.compose.foundation.pager.PagerState, titles: List<Int>, padding: PaddingValues, header: @Composable () -> Unit = {},
    page: @Composable (Int, Dp) -> Unit,
) {
    val scope = rememberCoroutineScope()
    Column(Modifier.fillMaxSize().padding(top = padding.calculateTopPadding())) {
        header()
        val tabs = @Composable {
            titles.forEachIndexed { index, title ->
                Tab(pager.currentPage == index, { scope.launch { pager.animateScrollToPage(index) } }, text = { Text(stringResource(title), maxLines = 1) },
                    unselectedContentColor = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
        val surface = MaterialTheme.colorScheme.surface
        if (LocalDensity.current.largeText) PrimaryScrollableTabRow(pager.currentPage, edgePadding = 8.dp, containerColor = surface, tabs = tabs)
        else PrimaryTabRow(pager.currentPage, containerColor = surface, tabs = tabs)
        HorizontalPager(pager, Modifier.fillMaxSize()) { page(it, padding.calculateBottomPadding() + 88.dp) }
    }
}

@Composable
internal fun Fact(label: Int, text: String, edge: Dp = 16.dp) = Row(
    Modifier.fillMaxWidth().padding(horizontal = edge, vertical = 6.dp), horizontalArrangement = Arrangement.spacedBy(16.dp),
) {
    Text(stringResource(label), Modifier.weight(0.42f), color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodyMedium)
    Text(text, Modifier.weight(0.58f), style = MaterialTheme.typography.bodyMedium)
}

/** A list of the server with a search field, where [hint] is given, and [filters] above it. */
@Composable
internal fun OfficeList(
    list: Paged<Record>, search: MutableState<String>?, hint: Int, empty: Int, glyph: Glyph, bottom: Dp, refresh: () -> Unit,
    filters: (@Composable () -> Unit)? = null, row: @Composable (Record) -> Unit,
) = Refreshable(list.pulled, { list.pulled = true; refresh() }, 0.dp) {
    LazyVerticalGrid(RowColumns, Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = bottom)) {
        if (search != null) full("search") {
            Box(Modifier.padding(start = 12.dp, top = 12.dp, bottom = 4.dp)) { SearchPill(search.value, { search.value = it.take(100) }, stringResource(hint)) }
        }
        if (filters != null) full("filters") { filters() }
        paged(list, Record::id, { EmptyInventory(glyph, stringResource(empty)) }, row)
    }
}

private fun LazyGridScope.full(key: String, content: @Composable () -> Unit) = item(key = key, span = FullRow) { content() }

@Composable
internal fun FilterRow(choices: List<Pair<String, Int>>, chosen: String, choose: (String) -> Unit) =
    LazyRow(contentPadding = PaddingValues(horizontal = 16.dp, vertical = 4.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        items(choices, key = { it.first }) { (key, label) -> FilterChip(chosen == key, { choose(key) }, { Text(stringResource(label)) }) }
    }

@Composable
private fun rememberOfficeList(office: Office, vararg path: String, search: String = "", query: Map<String, String> = emptyMap()): Paged<Record> =
    rememberPaged(office, search, query, reload = office.changes, key = Record::id, wait = if (search.isBlank()) 0 else 250) { page ->
        office.api.recordPage(*path, page = page, count = "total", query = (query + ("q" to search.trim())).filterValues(String::isNotEmpty))
    }

@Composable
private fun TenantList(office: Office, bottom: Dp, open: (String) -> Unit) {
    val search = rememberSaveable { mutableStateOf("") }
    val list = rememberOfficeList(office, "admin", "tenants", search = search.value, query = mapOf("sort" to "name"))
    OfficeList(list, search, R.string.search_tenants, R.string.tenants_empty, Glyph.Briefcase, bottom, list::again) { tenant ->
        ListItem(
            headlineContent = { NameAndState(tenant.text("name"), tenantState(tenant.text("status"))) },
            supportingContent = {
                Text(listOf(tenant.text("domain").ifBlank { tenant.text("slug") },
                    pluralStringResource(R.plurals.user_count, tenant.int("user_count"), tenant.int("user_count")),
                    pluralStringResource(R.plurals.inventory_count, tenant.int("group_count"), tenant.int("group_count"))).joinToString(" · "))
            },
            leadingContent = { GlyphTile(Glyph.Briefcase) },
            modifier = Modifier.clickable { open(tenant.id) },
        )
    }
}

/** The text for a tenant that is not in use, or null for one that is. */
internal fun tenantState(status: String): Int? = when (status) {
    "suspended" -> R.string.tenant_suspended
    "inactive" -> R.string.tenant_inactive
    else -> null
}

/** The inventories of one [tenant], or of all of them when it is empty. */
@Composable
internal fun InventoryList(office: Office, tenant: String, bottom: Dp, open: (String) -> Unit) {
    val search = rememberSaveable { mutableStateOf("") }
    var status by rememberSaveable { mutableStateOf("") }
    val list = rememberOfficeList(office, "admin", "groups", search = search.value,
        query = mapOf("sort" to "name", "status" to status, "tenantID" to tenant))
    OfficeList(list, search, R.string.search_inventories, R.string.inventories_empty, Glyph.Box, bottom, list::again, {
        FilterRow(listOf("" to R.string.filter_all, "active" to R.string.filter_active, "pending_deletion" to R.string.being_deleted), status) { status = it }
    }) { group ->
        ListItem(
            headlineContent = { NameAndState(group.text("name"), R.string.being_deleted.takeIf { group.text("status") != "active" }) },
            supportingContent = {
                Text(listOfNotNull(group.values.optJSONObject("tenant")?.text("name").takeIf { tenant.isEmpty() },
                    pluralStringResource(R.plurals.member_count, group.int("member_count"), group.int("member_count")),
                    group.text("currency")).joinToString(" · "))
            },
            leadingContent = { GlyphTile(Glyph.Box) },
            modifier = Modifier.clickable { open(group.id) },
        )
    }
}

@Composable
internal fun UserList(office: Office, tenant: String, bottom: Dp, open: (String) -> Unit) {
    val search = rememberSaveable { mutableStateOf("") }
    var active by rememberSaveable { mutableStateOf("") }
    val list = rememberOfficeList(office, "admin", "tenants", tenant, "users", search = search.value,
        query = mapOf("sort" to "name", "is_active" to active))
    OfficeList(list, search, R.string.search_users, R.string.users_empty, Glyph.Group, bottom, list::again, {
        FilterRow(listOf("" to R.string.filter_all, "true" to R.string.filter_active, "false" to R.string.filter_inactive), active) { active = it }
    }) { user ->
        val name = user.text("name").ifBlank { user.text("email") }
        val seen = user.text("last_login_at")
        ListItem(
            headlineContent = { NameAndState(name, userState(user)) },
            supportingContent = {
                Column {
                    Text(user.text("email"))
                    Text(if (seen.isBlank()) stringResource(R.string.never_signed_in) else stringResource(R.string.signed_in_on, momentText(seen)))
                }
            },
            leadingContent = { Avatar(name, 40.dp, "", own = false) },
            modifier = Modifier.clickable { open(user.id) },
        )
    }
}

/** The state stands next to the name, so that the lines below keep the whole width. */
@Composable
private fun NameAndState(name: String, state: Int?) = Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
    Text(name, Modifier.weight(1f, fill = false))
    if (state != null) TrackingBadge(state, warning = true)
}

/** The text for a user who cannot sign in, or null for one who can. */
internal fun userState(user: Record): Int? = when {
    user.flag("awaits_email_confirmation") -> R.string.user_unconfirmed
    !user.flag("is_active") -> R.string.user_blocked
    else -> null
}

private val jobTypes = linkedMapOf(
    "export" to R.string.job_export, "import" to R.string.job_import, "restore" to R.string.job_restore, "thumbnail" to R.string.job_thumbnail,
    "intake" to R.string.job_intake, "currency-migration" to R.string.job_currency, "personal-data-export" to R.string.job_personal_data,
)

@Composable
private fun jobType(key: String) = jobTypes[key]?.let { stringResource(it) } ?: key

@Composable
private fun JobList(office: Office, bottom: Dp, open: (String, String) -> Unit) {
    var type by rememberSaveable { mutableStateOf("") }
    var tenant by rememberSaveable { mutableStateOf("") }
    var tenantName by rememberSaveable { mutableStateOf("") }
    var picking by rememberSaveable { mutableStateOf("") }
    var clearing by rememberSaveable { mutableStateOf(false) }
    var chosen by remember { mutableStateOf<Record?>(null) }
    val list = rememberOfficeList(office, "admin", "failed-jobs", query = mapOf("type" to type, "tenantID" to tenant))
    val typeText = if (type.isEmpty()) stringResource(R.string.all_kinds) else jobType(type)
    val tenantText = tenantName.ifEmpty { stringResource(R.string.all_tenants) }
    OfficeList(list, null, 0, R.string.failed_jobs_empty, Glyph.CheckCircle, bottom, list::again, {
        LazyRow(Modifier.padding(top = 8.dp), contentPadding = PaddingValues(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            item { PickChip(typeText, type.isNotEmpty()) { picking = "type" } }
            item { PickChip(tenantText, tenant.isNotEmpty()) { picking = "tenant" } }
            if (office.full) item {
                AssistChip({ clearing = true }, { Text(stringResource(R.string.discard_older)) }, leadingIcon = { GlyphIcon(Glyph.Delete, Modifier.size(18.dp)) })
            }
        }
    }) { job ->
        ListItem(
            headlineContent = { Text(job.text("title").ifBlank { jobType(job.text("job_type")) }) },
            supportingContent = {
                Column {
                    Text(listOf(jobType(job.text("job_type")), job.text("tenant_name"), job.text("group_name")).filter(String::isNotBlank).joinToString(" · "))
                    Text(momentText(job.text("failed_at")))
                    Text(job.text("error"), maxLines = 2, overflow = TextOverflow.Ellipsis, color = MaterialTheme.colorScheme.error)
                }
            },
            leadingContent = { GlyphTile(Glyph.Warning) },
            modifier = Modifier.clickable { chosen = job },
        )
    }
    when (picking) {
        "type" -> ChoiceSheet(stringResource(R.string.job_kind), listOf(Choice("", stringResource(R.string.all_kinds))) +
            jobTypes.map { (key, label) -> Choice(key, stringResource(label)) }, type, { picking = "" }) { type = it; picking = "" }
        "tenant" -> TenantSheet(office, tenant, { picking = "" }) { id, name -> tenant = id; tenantName = name; picking = "" }
    }
    chosen?.let { JobSheet(office, it, { chosen = null }, open) }
    if (clearing) DiscardOlder(office, type, tenant, "$typeText · $tenantText") { clearing = false }
}

/** One tenant, or all of them. A server can have more tenants than one page holds, so the sheet has a search. */
@Composable
private fun TenantSheet(office: Office, chosen: String, close: () -> Unit, choose: (String, String) -> Unit) {
    var search by rememberSaveable { mutableStateOf("") }
    val list = rememberOfficeList(office, "admin", "tenants", search = search, query = mapOf("sort" to "name"))
    val clear = ListItemDefaults.colors(containerColor = Color.Transparent)
    AppSheet(close, stringResource(R.string.tenant)) {
        Box(Modifier.padding(start = 24.dp, end = 12.dp, bottom = 8.dp)) { SearchPill(search, { search = it.take(100) }, stringResource(R.string.search_tenants)) }
        LazyColumn(Modifier.weight(1f, fill = false).heightIn(min = 320.dp)) {
            if (search.isBlank()) item {
                ListItem(headlineContent = { Text(stringResource(R.string.all_tenants)) }, leadingContent = { RadioButton(chosen.isEmpty(), null) },
                    modifier = Modifier.clickable { choose("", "") }.padding(horizontal = 8.dp), colors = clear)
            }
            paged(list, Record::id, { EmptyInventory(Glyph.Briefcase, stringResource(R.string.tenants_empty)) }) { row ->
                ListItem(headlineContent = { Text(row.text("name")) }, supportingContent = { Text(row.text("slug")) },
                    leadingContent = { RadioButton(chosen == row.id, null) },
                    modifier = Modifier.clickable { choose(row.id, row.text("name")) }.padding(horizontal = 8.dp), colors = clear)
            }
        }
    }
}

@Composable
private fun PickChip(label: String, chosen: Boolean, click: () -> Unit) =
    FilterChip(chosen, click, { Text(label) }, trailingIcon = { GlyphIcon(Glyph.Down, Modifier.size(18.dp)) })

@Composable
private fun JobSheet(office: Office, job: Record, close: () -> Unit, open: (String, String) -> Unit) {
    val mutation = rememberMutation()
    var discarding by remember { mutableStateOf(false) }
    fun act(step: String, done: Int) {
        var text = done
        mutation.run({ close(); office.changed(text) }) {
            try {
                // parity-ops: POST /admin/failed-jobs/{jobType}/{jobID}/retry, POST /admin/failed-jobs/{jobType}/{jobID}/discard
                office.api.call("admin", "failed-jobs", job.text("job_type"), job.id, step, method = "POST")
            } catch (error: AppError) {
                // Somebody else was faster, or the task went through on its own.
                if (error.failure != Failure.Missing) throw error
                text = R.string.job_gone
            }
        }
    }
    if (discarding) {
        ConfirmInventoryAction(R.string.discard_job, stringResource(R.string.discard_job_text), mutation.busy, mutation.failure, { discarding = false }) {
            act("discard", R.string.job_discarded)
        }
        return
    }
    AppSheet({ if (!mutation.busy) close() }, job.text("title").ifBlank { jobType(job.text("job_type")) }) {
        SheetForm(mutation.failure, actions = {
            if (office.full) OutlinedButton({ mutation.reset(); discarding = true }, enabled = !mutation.busy,
                colors = ButtonDefaults.outlinedButtonColors(contentColor = MaterialTheme.colorScheme.error)) { Text(stringResource(R.string.discard_job)) }
            if (job.flag("retryable")) Button({ act("retry", R.string.job_queued) }, Modifier.weight(1f), enabled = !mutation.busy) {
                Text(stringResource(R.string.retry))
            }
        }) {
            Column {
                Fact(R.string.job_kind, jobType(job.text("job_type")), 0.dp)
                Fact(R.string.tenant, job.text("tenant_name"), 0.dp)
                if (job.text("group_name").isNotBlank()) Fact(R.string.inventory, job.text("group_name"), 0.dp)
                Fact(R.string.job_failed_at, momentText(job.text("failed_at")), 0.dp)
                if (job.int("attempts") > 0) Fact(R.string.job_attempts, job.int("attempts").toString(), 0.dp)
            }
            SelectionContainer {
                Surface(Modifier.fillMaxWidth(), shape = MaterialTheme.shapes.medium, color = MaterialTheme.colorScheme.surfaceContainerHigh) {
                    Text(job.text("error").ifBlank { stringResource(R.string.job_no_reason) }, Modifier.padding(14.dp), style = MaterialTheme.typography.bodyMedium)
                }
            }
            if (!job.flag("retryable")) Text(stringResource(R.string.job_not_retryable), color = MaterialTheme.colorScheme.onSurfaceVariant)
            TextButton({ close(); open("tenant", job.text("tenant_id")) }, contentPadding = PaddingValues(end = 12.dp)) {
                GlyphIcon(Glyph.Briefcase, Modifier.size(20.dp))
                Spacer(Modifier.width(10.dp))
                Text(stringResource(R.string.open_tenant))
            }
        }
    }
}

/** Takes all tasks that failed before a day off the list. The server counts them first. */
@Composable
private fun DiscardOlder(office: Office, type: String, tenant: String, scope: String, close: () -> Unit) {
    val mutation = rememberMutation()
    var day by rememberSaveable { mutableStateOf(LocalDate.now(ZoneOffset.UTC).minusDays(30).toString()) }
    var count by remember { mutableStateOf<Int?>(null) }
    var failure by remember { mutableStateOf<Failure?>(null) }
    val future = runCatching { LocalDate.parse(day).isAfter(LocalDate.now(ZoneOffset.UTC)) }.getOrDefault(true)
    suspend fun ask(dry: Boolean): Int = office.api.call("admin", "failed-jobs", "bulk-discard", method = "POST", query =
        mapOf("failed_before" to day, "type" to type, "tenantID" to tenant, "dry_run" to if (dry) "true" else "").filterValues(String::isNotEmpty))
        .getJSONObject("meta").getInt("discarded")
    LaunchedEffect(day) {
        count = null
        failure = null
        if (!future) attempt({ failure = it }) { count = ask(dry = true) }
    }
    AppSheet({ if (!mutation.busy) close() }, stringResource(R.string.discard_older_title)) {
        SheetForm(mutation.failure ?: failure, actions = {
            Button({ mutation.run({ close(); office.changed(R.string.jobs_discarded) }) { ask(dry = false) } }, Modifier.weight(1f),
                enabled = !mutation.busy && (count ?: 0) > 0,
                colors = ButtonDefaults.buttonColors(MaterialTheme.colorScheme.error, MaterialTheme.colorScheme.onError)) {
                Text(stringResource(R.string.discard_job))
            }
        }) {
            Text(stringResource(R.string.discard_older_text), color = MaterialTheme.colorScheme.onSurfaceVariant)
            Fact(R.string.applies_to, scope, 0.dp)
            DateField(day, R.string.failed_before, !mutation.busy, required = true) { day = it; mutation.reset() }
            Text(when {
                future -> stringResource(R.string.day_in_future)
                count == null -> if (failure == null) stringResource(R.string.counting) else ""
                else -> pluralStringResource(R.plurals.failed_job_count, count!!, count!!)
            }, Modifier.semantics { liveRegion = LiveRegionMode.Polite }, style = MaterialTheme.typography.titleMedium)
        }
    }
}

/** The strip above the app while an operator uses it as somebody else. */
@Composable
internal fun ActingBanner(current: Active, acting: Acting) {
    val scope = rememberCoroutineScope()
    val uploads = LocalContext.current.uploads
    var ending by remember { mutableStateOf(false) }
    var warning by remember { mutableStateOf(false) }
    val unsent = uploads.of(current.mediaKey())
    fun end() {
        if (ending) return
        ending = true
        scope.launch { acting.stop() }
    }
    val left by produceState(current.until - System.currentTimeMillis(), current) {
        while (value > 0) {
            delay(value % 1000 + 1)
            value = current.until - System.currentTimeMillis()
        }
        end()
    }
    val name = current.account?.run { name.ifBlank { email } }.orEmpty()
    val colors = MaterialTheme.colorScheme
    Surface(Modifier.fillMaxWidth(), color = colors.tertiaryContainer, contentColor = colors.onTertiaryContainer) {
        Row(Modifier.windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Top + WindowInsetsSides.Horizontal))
            .padding(start = 16.dp, end = 4.dp).heightIn(min = 48.dp), verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            GlyphIcon(Glyph.Shield, Modifier.size(20.dp))
            Text(stringResource(R.string.acting_as, name), Modifier.weight(1f), maxLines = 3, overflow = TextOverflow.Ellipsis,
                style = MaterialTheme.typography.labelLarge)
            val minutes = (left.coerceAtLeast(0) / 1000).let { "%d:%02d".format(it / 60, it % 60) }
            val description = stringResource(R.string.acting_left, minutes)
            Text(minutes, Modifier.semantics { contentDescription = description }, style = MaterialTheme.typography.labelLarge)
            TextButton({ if (unsent.isEmpty()) end() else warning = true }, enabled = !ending, colors = ButtonDefaults.textButtonColors(contentColor = colors.onTertiaryContainer)) {
                Text(stringResource(R.string.acting_end))
            }
        }
    }
    if (warning) ConfirmInventoryAction(R.string.acting_end, pluralStringResource(R.plurals.unsent_files_deleted, unsent.size, unsent.size), ending, null,
        { warning = false }) { uploads.discard(unsent); end() }
}
