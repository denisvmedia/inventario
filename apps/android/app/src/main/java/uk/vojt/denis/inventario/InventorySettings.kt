package uk.vojt.denis.inventario

import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import org.json.JSONArray
import org.json.JSONObject

/** The parts that an inventory can hide. */
internal val groupSections = listOf("warranties" to R.string.report_warranty, "maintenance" to R.string.web_maintenance,
    "loans" to R.string.section_loans, "upcoming" to R.string.web_upcoming)

/** Name, currency, visible sections and recognition of one inventory, and the ways out of it. [unsent] files wait for their way to it. */
@Composable
internal fun InventorySettingsScreen(
    group: Group, api: InventoryApi, message: SnackbarHostState, unsent: Int, back: () -> Unit, open: (String) -> Unit, changed: () -> Unit,
    gone: () -> Unit,
) {
    val resources = LocalResources.current
    val scope = rememberCoroutineScope()
    val mutation = rememberMutation()
    var step by rememberSaveable { mutableStateOf("") }
    // The server gets the list of all hidden sections, so the next change begins with its last answer.
    var hidden by remember(group.hidden) { mutableStateOf(group.hidden) }
    val (me, meFailure, reloadMe) = rememberLoaded(group.isOwner) { if (group.isOwner) Record.of(api.call("auth", "me")) else null }
    // Another member can have changed something, also the role of this one.
    LaunchedEffect(Unit) { changed() }
    fun close() { step = ""; mutation.reset() }
    fun tell(text: Int) { scope.launch { message.showSnackbar(resources.getString(text)) } }
    AppScreen({ ScreenTitle(stringResource(R.string.inventory_settings)) }, back = back) { padding ->
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(padding)) {
            val admin = group.canManagePlaces
            SettingsRow(Glyph.Edit, group.title, group.description.ifBlank { stringResource(R.string.no_description) },
                if (admin) { { step = "name" } } else null)
            SettingsRow(Glyph.Exchange, stringResource(R.string.currency), if (group.migrating) stringResource(R.string.currency_changing) else group.currency,
                if (admin) { { open("currency") } } else null)
            SettingsRow(Glyph.Storage, stringResource(R.string.storage), stringResource(R.string.storage_hint)) { open("storage") }
            if (group.canWrite) SettingsRow(Glyph.Inbox, stringResource(R.string.delivery), stringResource(R.string.delivery_hint)) { open("delivery") }
            if (admin) {
                SettingsRow(Glyph.Sparkle, stringResource(R.string.recognition), stringResource(R.string.recognition_hint)) { open("recognition") }
                SettingsRow(Glyph.Layers, stringResource(R.string.collection_set), stringResource(R.string.collection_set_hint)) { open("collection") }
                SettingsRow(Glyph.Warning, stringResource(R.string.failed_jobs), stringResource(R.string.failed_jobs_hint)) { open("failed-jobs") }
                SectionLabel(stringResource(R.string.sections))
                groupSections.forEach { (key, label) ->
                    val shown = key !in hidden
                    ListItem(
                        headlineContent = { Text(stringResource(label)) },
                        trailingContent = { Switch(shown, null, enabled = !mutation.busy) },
                        modifier = Modifier.toggleable(shown, !mutation.busy, Role.Switch) { show ->
                            mutation.run(changed) { hidden = api.hideSections(group, if (show) hidden - key else hidden + key) }
                        },
                    )
                }
                Text(stringResource(R.string.sections_hint), Modifier.padding(horizontal = 16.dp),
                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                if (step.isEmpty()) Box(Modifier.padding(16.dp)) { ErrorText(mutation.failure) }
            }
            HorizontalDivider(Modifier.padding(vertical = 8.dp))
            SheetAction(Glyph.Logout, stringResource(R.string.leave_inventory), danger = true, edge = 16.dp) { step = "leave" }
            if (group.isOwner) SheetAction(Glyph.Delete, stringResource(R.string.delete_inventory), danger = true, edge = 16.dp) { step = "delete" }
        }
    }
    when (step) {
        "name" -> FormSheet(stringResource(R.string.inventory_settings), listOf(
            FormLine("name", R.string.inventory_name, required = true, limit = 100),
            FormLine("description", R.string.description, Input.Notes, limit = 200),
            FormLine("icon", R.string.icon, Input.Icon, choices = groupIcons.map { Choice(it, it) }),
        ), mapOf("name" to group.name, "description" to group.description, "icon" to group.icon), mutation, ::close) { values ->
            mutation.run({ close(); changed(); tell(R.string.changes_saved) }) { api.saveRecord("groups", group.id, JSONObject(values), "groups") }
        }
        "leave" -> ConfirmInventoryAction(R.string.leave_inventory,
            stringResource(R.string.leave_inventory_confirmation, group.name) + unsentText(unsent), mutation.busy, mutation.failure, ::close) {
            mutation.run(gone) { api.leave(group) }
        }
        "delete" -> if (group.isOwner) {
            val intro = stringResource(R.string.delete_inventory_confirmation, group.name) + unsentText(unsent)
            if (me?.hasPassword == true) DeleteInventorySheet(group, intro, mutation, ::close) { password ->
                mutation.run(gone) {
                    try { api.deleteInventory(group, password) } catch (error: AppError) {
                        // Somebody has renamed the inventory, so the sheet needs the new name.
                        if (error.failure == Failure.InvalidFields) changed()
                        throw error
                    }
                }
            } else AppSheet(::close, stringResource(R.string.delete_inventory), busy = false) {
                SheetForm(null, actions = {
                    if (me != null) Button({ step = "password" }, Modifier.weight(1f)) { Text(stringResource(R.string.change_password)) }
                }) {
                    Text(intro, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    FailureRow(meFailure, reloadMe)
                    if (me != null) Notice(Glyph.Lock, stringResource(R.string.delete_needs_password), modifier = Modifier)
                    else if (meFailure == null) LinearProgressIndicator(Modifier.fillMaxWidth())
                }
            }
        }
        "password" -> if (me != null) PasswordSheet(api, me, null, mutation, reloadMe, ::close) {
            close()
            reloadMe()
            tell(R.string.password_changed)
        }
    }
}

/** Asks for the name of the inventory and for the password before the inventory is deleted for everybody. */
@Composable
private fun DeleteInventorySheet(group: Group, intro: String, mutation: Mutation, close: () -> Unit, delete: (String) -> Unit) = FormSheet(
    stringResource(R.string.delete_inventory), listOf(
        FormLine("name", R.string.inventory_name, required = true, hint = R.string.confirm_name_hint, details = listOf(group.name),
            sample = group.name, refused = setOf(Failure.InvalidFields),
            check = { if (group.hasName(it)) null else R.string.confirm_name_hint }),
        FormLine("password", R.string.password, Input.Password, required = true, refused = setOf(Failure.WrongPassword)),
    ), emptyMap(), mutation, close, R.string.delete, intro, danger = true,
) { values -> delete(values["password"].orEmpty()) }

/** What a keyboard writes for the characters that another one has. */
private val plainCharacters = mapOf("‘" to "'", "’" to "'", "‚" to "'", "“" to "\"", "”" to "\"", "„" to "\"", "«" to "\"", "»" to "\"",
    "–" to "-", "—" to "--", "…" to "...", "\u00a0" to " ")
private fun String.typed() = plainCharacters.entries.fold(trim()) { text, (from, to) -> text.replace(from, to) }

/** Whether [text] is the name, typed again. A name from an iPhone has other quotes and dashes, so these differences do not count. */
internal fun Group.hasName(text: String) = text.typed() == name.typed()

/** Hides the [sections] for all members, shows the others, and gives those that are hidden now. */
internal suspend fun InventoryApi.hideSections(group: Group, sections: List<String>): List<String> =
    call("groups", group.id, "hidden-sections", method = "PUT",
        body = obj("data" to resource("groups", obj("hidden_sections" to sections.toJson())))).resource().attributes().strings("hidden_sections")

internal suspend fun InventoryApi.leave(group: Group) = unlessGone { call("groups", group.id, "leave", method = "POST") }

/** Deletes the inventory for all its members. */
internal suspend fun InventoryApi.deleteInventory(group: Group, password: String) = unlessGone {
    try {
        remove("groups", group.id, body = obj("confirm_word" to group.name, "password" to password))
    } catch (error: AppError) {
        if (error.failure != Failure.InvalidFields) throw error
        // The server does not say which of the two is wrong. It is the password, unless somebody has renamed the inventory.
        var present: Group? = null
        attempt({}) { present = groups().firstOrNull { it.id == group.id } }
        throw if ((present ?: group).name == group.name) AppError(Failure.WrongPassword, error.status) else error
    }
}

/** Creates an inventory of the account, or opens one from an invitation link. */
@Composable
internal fun NewInventorySheet(api: InventoryApi, currency: String, close: () -> Unit, created: (String) -> Unit) {
    val mutation = rememberMutation()
    FormSheet(stringResource(R.string.new_inventory), listOf(
        FormLine("name", R.string.inventory_name, required = true, limit = 100),
        FormLine("group_currency", R.string.currency, Input.Currency, required = true, hint = R.string.currency_hint),
        FormLine("description", R.string.description, Input.Notes, limit = 200),
        FormLine("icon", R.string.icon, Input.Icon, choices = groupIcons.map { Choice(it, it) }),
        FormLine("collection_set", R.string.collection_set, Input.Switch, hint = R.string.collection_set_hint),
    ), mapOf("group_currency" to currency), mutation, close, R.string.create) { values ->
        var slug = ""
        mutation.run({ created(slug) }) {
            val fields = JSONObject(values).put("collection_set", values["collection_set"] == "true")
            slug = api.saveRecord("groups", null, fields, "groups").resource().attributes().text("slug")
        }
    }
}

/** An address that has the form of an invitation link of this server. */
internal val Endpoint.invitationSample get() = "$origin/invite/" + "a".repeat(20)

/** The token of an invitation link of this server, or of a bare token. */
internal fun Endpoint.invitation(value: String): String? {
    val token = Regex("[A-Za-z0-9_-]{20,}")
    val text = value.trim()
    if (token.matches(text)) return text
    val parts = text.toHttpUrlOrNull()?.takeIf(::shares)?.pathSegments.orEmpty().filter(String::isNotEmpty)
    return parts.lastOrNull()?.takeIf { parts.dropLast(1).lastOrNull() == "invite" && token.matches(it) }
}

@Composable
internal fun JoinSheet(api: InventoryApi, given: String, close: () -> Unit, joined: () -> Unit) {
    val mutation = rememberMutation()
    var link by rememberSaveable { mutableStateOf(given) }
    var invite by remember { mutableStateOf<JSONObject?>(null) }
    val endpoint = api.connection.endpoint
    val token = endpoint.invitation(link)
    var refusal by remember { mutableStateOf<Failure?>(null) }
    // The answer belongs to the token. Another token cancels the request, and a space around the link does not.
    LaunchedEffect(token) {
        invite = null
        refusal = null
        mutation.reset()
        if (token != null) {
            delay(200)
            attempt({ refusal = it }) { invite = api.call("invites", token).resource().attributes() }
        }
    }
    val found = invite
    val field = remember { MutableInteractionSource() }
    var asked by remember { mutableStateOf<Asked?>(null) }
    val failure = mutation.failure ?: refusal
    val unknown = failure == Failure.Missing
    val problem = shownProblem(R.string.invite_link_error.takeIf { link.isNotBlank() && (token == null || unknown) }, field, asked) {
        token == null && link.canBecome(endpoint.invitationSample) { endpoint.invitation(it) != null }
    }
    AppSheet(close, stringResource(R.string.join_inventory), mutation.busy) {
        SheetForm(failure.takeUnless { unknown }, actions = {
            Button({
                if (token == null) asked = Asked("link")
                else mutation.run(joined) { api.call("invites", token, "accept", method = "POST") }
            }, Modifier.weight(1f), enabled = !mutation.busy && link.isNotBlank() &&
                (token == null || found != null && !found.optBoolean("expired") && !found.optBoolean("used"))) {
                Text(stringResource(R.string.join))
            }
        }) {
            OutlinedTextField(link, { link = it.take(500) }, Modifier.fillMaxWidth().focusWhenAsked("link", asked), singleLine = true,
                label = { Text(stringResource(R.string.invite_link)) }, shape = MaterialTheme.shapes.medium,
                isError = problem != null, supportingText = problem?.let { { Text(stringResource(it)) } }, interactionSource = field)
            if (found != null) {
                val spent = found.optBoolean("expired") || found.optBoolean("used")
                Notice(if (spent) Glyph.Error else Glyph.Group,
                    if (spent) stringResource(R.string.invite_spent) else stringResource(R.string.invite_to, found.text("group_name")))
            }
        }
    }
}

@Composable
internal fun StorageScreen(group: Group, api: InventoryApi, back: () -> Unit) {
    val (usage, failure, reload) = rememberLoaded { api.call("g", group.slug, "storage-usage") }
    AppScreen({ ScreenTitle(stringResource(R.string.storage)) }, back = back) { padding ->
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(padding)) {
            FailureRow(failure, reload)
            if (usage == null && failure == null) SkeletonRows(4)
            if (usage != null) {
                val used = usage.optLong("used_bytes")
                val quota = usage.optLong("quota_bytes")
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text(sizeText(used), style = MaterialTheme.typography.displaySmall)
                    if (quota > 0) {
                        LinearProgressIndicator({ (used / quota.toFloat()).coerceIn(0f, 1f) }, Modifier.fillMaxWidth().height(8.dp), drawStopIndicator = {})
                        Text(stringResource(R.string.storage_of, sizeText(quota)), color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
                val parts = usage.optJSONObject("breakdown") ?: JSONObject()
                listOf(Triple("images", R.string.photos, Glyph.Photo), Triple("documents", R.string.documents, Glyph.Document),
                    Triple("other", R.string.other_files, Glyph.Attach), Triple("exports", R.string.web_backups, Glyph.Backup),
                    Triple("trash", R.string.trash, Glyph.Delete)).forEach { (key, label, glyph) ->
                    ListItem(headlineContent = { Text(stringResource(label)) }, leadingContent = { GlyphTile(glyph) },
                        trailingContent = { Text(sizeText(parts.optLong(key)), style = MaterialTheme.typography.bodyLarge) })
                }
            }
        }
    }
}

private class Notification(val key: String, val field: String, val label: Int, val hint: Int, val lead: Lead? = null)

/** How many days before an event the server writes: at most [most] numbers, and none over [longest] (`go/models/settings.go`). */
internal enum class Lead(val key: String, val field: String, val most: Int, val longest: Int) {
    Warranties("notificationsWarrantyLeadTimes", "notifications.warranty_lead_times", 5, 365),
    Maintenance("notificationsMaintenanceLeadTimes", "notifications.maintenance_lead_times", 5, 365),
    Loans("notificationsLoanLeadTime", "notifications.loan_lead_time", 1, 60);

    /** The numbers in a text, each only once. A blank text has none, and then the server decides. Null when the server does not take them. */
    fun days(text: String): List<Int>? {
        val days = text.split(Regex("[,;\\s]+")).filter(String::isNotEmpty).map { it.toIntOrNull()?.takeIf { day -> day in 1..longest } }.distinct()
        return days.filterNotNull().takeIf { null !in days && days.size <= most }
    }
}

/** Without [days] the server decides again. It takes a value back only for a bare null. */
internal suspend fun InventoryApi.saveLead(group: Group, lead: Lead, days: List<Int>): JSONObject =
    call("g", group.slug, "settings", lead.field, method = "PATCH", body = if (days.isEmpty()) JSONObject.NULL
    else obj("value" to if (lead.most == 1) days.single() else JSONArray(days)))

private val notifications = listOf(
    Notification("notificationsWarrantyExpiry", "notifications.warranty_expiry", R.string.notify_warranty, R.string.notify_warranty_hint,
        Lead.Warranties),
    Notification("notificationsMaintenanceReminder", "notifications.maintenance_reminder", R.string.notify_maintenance, R.string.notify_maintenance_hint,
        Lead.Maintenance),
    Notification("notificationsLoanReminder", "notifications.loan_reminder", R.string.notify_loans, R.string.notify_loans_hint,
        Lead.Loans),
    Notification("notificationsItemReminder", "notifications.item_reminder", R.string.notify_reminders, R.string.notify_reminders_hint),
    Notification("notificationsWeeklyDigest", "notifications.weekly_digest", R.string.notify_digest, R.string.notify_digest_hint),
)

/**
 * What the server writes about by email. Every switch is saved at once. The server keeps the settings for the account, although it wants to
 * be asked in an inventory, so with [several] of them the page says that they apply to all.
 */
@Composable
internal fun NotificationsScreen(group: Group, several: Boolean, api: InventoryApi, back: () -> Unit) {
    val mutation = rememberMutation()
    val (loaded, failure, reload) = rememberLoaded { api.call("g", group.slug, "settings") }
    var settings by remember { mutableStateOf<JSONObject?>(null) }
    LaunchedEffect(loaded) { if (loaded != null) settings = loaded }
    var lead by remember { mutableStateOf<Notification?>(null) }
    fun save(field: String, on: Boolean) = mutation.run({}) {
        settings = api.call("g", group.slug, "settings", field, method = "PATCH", body = obj("value" to on))
    }
    val current = settings
    val email = current?.optBoolean("notificationsChannelEmail", true) ?: true
    AppScreen({ ScreenTitle(stringResource(R.string.notifications)) }, back = back) { padding ->
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(padding)) {
            FailureRow(failure ?: mutation.failure.takeIf { lead == null }, { mutation.reset(); reload() })
            if (current == null && failure == null) SkeletonRows(6)
            if (current != null) {
                ToggleRow(Glyph.Mail, R.string.notify_email, R.string.notify_email_hint, email, !mutation.busy) { save("notifications.channel.email", it) }
                if (several) Text(stringResource(R.string.notify_all_inventories), Modifier.padding(start = 16.dp, end = 16.dp, bottom = 12.dp),
                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                HorizontalDivider()
                notifications.forEach { entry ->
                    val on = current.optBoolean(entry.key)
                    ToggleRow(null, entry.label, entry.hint, on, email && !mutation.busy) { save(entry.field, it) }
                    if (on && entry.lead != null) TextButton({ lead = entry }, Modifier.padding(horizontal = 8.dp), enabled = email) {
                        val days = current.leadTimes(entry.lead.key)
                        Text(if (days.isEmpty()) stringResource(R.string.lead_default) else stringResource(R.string.lead_days, days.joinToString(", ")))
                    }
                }
            }
        }
    }
    lead?.let { entry ->
        val rule = entry.lead!!
        val one = rule.most == 1
        val hint = if (one) R.string.days_before_hint else R.string.days_before_list_hint
        fun close() { lead = null; mutation.reset() }
        FormSheet(stringResource(R.string.remind_before), listOf(FormLine("days", R.string.days_before, hint = hint, limit = 40,
            details = if (one) listOf(rule.longest) else listOf(rule.most, rule.longest), check = { if (rule.days(it) == null) hint else null })),
            mapOf("days" to current!!.leadTimes(rule.key).joinToString(", ")), mutation, ::close) { values ->
            mutation.run(::close) { settings = api.saveLead(group, rule, rule.days(values["days"].orEmpty()).orEmpty()) }
        }
    }
}

private fun JSONObject.leadTimes(key: String): List<Int> =
    optJSONArray(key)?.let { list -> List(list.length(), list::optInt) } ?: listOfNotNull(optInt(key).takeIf { it > 0 })

@Composable
internal fun ToggleRow(glyph: Glyph?, label: Int, hint: Int, on: Boolean, enabled: Boolean = true, change: (Boolean) -> Unit) = ListItem(
    headlineContent = { Text(stringResource(label)) }, supportingContent = { Text(stringResource(hint)) },
    leadingContent = glyph?.let { { GlyphIcon(it) } }, trailingContent = { Switch(on, null, enabled = enabled) },
    modifier = Modifier.toggleable(on, enabled, Role.Switch, onValueChange = change),
)

/** Changes the currency of all prices. The server shows the totals first and then converts in the background. */
@Composable
internal fun CurrencyScreen(group: Group, api: InventoryApi, back: () -> Unit, changed: () -> Unit) {
    val mutation = rememberMutation()
    val list = rememberLoaded { api.records("g", group.slug, "currency-migrations") }
    val (history, failure, reload) = list
    var values by remember { mutableStateOf(mapOf("to" to "", "rate" to "")) }
    var preview by remember { mutableStateOf<JSONObject?>(null) }
    val running = history?.firstOrNull { it.text("status") in setOf("pending", "running") }
    list.Watch(running != null, changed)
    var asked by remember { mutableStateOf<Asked?>(null) }
    val rate = values["rate"].orEmpty().asAmount().toBigDecimalOrNull()
    val lines = listOf(FormLine("to", R.string.new_currency, Input.Currency, required = true),
        FormLine("rate", R.string.exchange_rate, Input.Money, required = true))
    fun fields() = obj("from_currency" to group.currency, "to_currency" to values["to"], "exchange_rate" to rate)
    AppScreen({ ScreenTitle(stringResource(R.string.change_currency)) }, back = back) { padding ->
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(padding).padding(horizontal = 16.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)) {
            Text(stringResource(R.string.change_currency_intro, group.currency), color = MaterialTheme.colorScheme.onSurfaceVariant)
            FailureRow(failure, reload)
            val ready = preview
            when {
                failure == Failure.CurrencyFixed -> {}
                running != null -> {
                    Text(stringResource(R.string.currency_changing))
                    LinearProgressIndicator(Modifier.fillMaxWidth())
                }
                ready != null -> {
                    Surface(Modifier.fillMaxWidth(), shape = MaterialTheme.shapes.large, color = MaterialTheme.colorScheme.surfaceContainer) {
                        Column(Modifier.padding(20.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            Text(itemCount(ready.optInt("commodity_count")), color = MaterialTheme.colorScheme.onSurfaceVariant)
                            Text("${money(ready.text("total_current_before"), group.currency)} → " +
                                money(ready.text("total_current_after"), ready.text("to_currency")), style = MaterialTheme.typography.titleLarge)
                        }
                    }
                    Text(stringResource(R.string.change_currency_warning))
                    ErrorText(mutation.failure)
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        OutlinedButton({ preview = null; mutation.reset() }, Modifier.weight(1f), enabled = !mutation.busy) { Text(stringResource(R.string.back)) }
                        Button({
                            mutation.run({ preview = null; reload() }) {
                                try {
                                    api.act("currency-migrations", fields().put("preview_token", ready.text("preview_token")),
                                        "g", group.slug, "currency-migrations")
                                } catch (error: AppError) {
                                    // The server does not take this result anymore, or somebody else was faster.
                                    if (error.failure in setOf(Failure.CurrencyPreview, Failure.CurrencyChanging)) { preview = null; reload() }
                                    throw error
                                }
                            }
                        }, Modifier.weight(1f), enabled = !mutation.busy) { Text(stringResource(R.string.convert)) }
                    }
                }
                else -> {
                    FormLines(lines, values, !mutation.busy, asked) { values = it; mutation.reset() }
                    if (rate != null && values["to"].orEmpty().length == 3) Text("1 ${group.currency} = ${rate.toPlainString()} ${values["to"]}")
                    ErrorText(mutation.failure)
                    Button({
                        val wrong = wrongLine(lines, values)
                        if (wrong != null) asked = Asked(wrong.key) else mutation.run({}) {
                            preview = api.act("currency-migrations", fields(), "g", group.slug, "currency-migrations", "preview").resource().attributes()
                        }
                    }, Modifier.fillMaxWidth(), enabled = !mutation.busy && formIsFilled(lines, values) && rate?.signum() != 0 &&
                        values["to"] != group.currency) { Text(stringResource(R.string.show_result)) }
                }
            }
            history.orEmpty().filter { it != running }.forEach { past ->
                ListItem(
                    headlineContent = { Text("${past.text("from_currency")} → ${past.text("to_currency")}") },
                    supportingContent = {
                        Text(listOf(momentText(past.text("created_at")), stringResource(jobState(past.text("status")))).joinToString(" · "))
                    },
                    leadingContent = { GlyphTile(Glyph.Exchange) },
                )
            }
        }
    }
}

private val aiKinds = linkedMapOf("anthropic" to "Anthropic (Claude)", "openai" to "OpenAI")
internal fun recognitionModes(custom: Int) = listOf(Triple("inherit", R.string.ai_inherit, R.string.ai_inherit_hint),
    Triple("custom", R.string.ai_custom, custom), Triple("off", R.string.ai_off, R.string.ai_off_hint))
internal val recognitionEfforts = listOf("" to R.string.effort_default, "minimal" to R.string.effort_minimal, "low" to R.string.effort_low,
    "medium" to R.string.effort_medium, "high" to R.string.effort_high, "xhigh" to R.string.effort_xhigh, "max" to R.string.effort_max)

@Composable
internal fun RecognitionScreen(group: Group, api: InventoryApi, message: SnackbarHostState, back: () -> Unit) {
    val mutation = rememberMutation()
    val (documents, _, reloadDocuments) = rememberLoaded { api.call("groups", group.id, "ai-vision", "delivered-documents").resource() }
    AppScreen({ ScreenTitle(stringResource(R.string.recognition)) }, back = back) { padding ->
        Providers(api, arrayOf("groups", group.id, "ai-vision"), message, padding) {
            if (documents?.optBoolean("available") == true) {
                HorizontalDivider()
                ToggleRow(Glyph.Documents, R.string.ai_documents, R.string.ai_documents_hint, documents.optBoolean("enabled"), !mutation.busy) { on ->
                    mutation.run(reloadDocuments) {
                        api.call("groups", group.id, "ai-vision", "delivered-documents", method = "PUT", body = obj("enabled" to on))
                    }
                }
                Box(Modifier.padding(horizontal = 16.dp)) { ErrorText(mutation.failure) }
            }
        }
    }
}

/** Strings supplied only by the admin app when editing a tenant's recognition policy. */
internal data class TenantProviderLabels(
    val own: Int,
    val customHint: Int,
    val unavailable: Int,
    val allowInventories: Int,
    val allowInventoriesHint: Int,
)

/**
 * Which provider reads the photos of one inventory, or of all inventories of a [tenant]. A stored key never comes back from
 * the server. [extra] stands at the end of the list.
 */
@Composable
internal fun Providers(
    api: InventoryApi, path: Array<String>, message: SnackbarHostState, padding: PaddingValues, tenant: TenantProviderLabels? = null,
    editable: Boolean = true, extra: @Composable () -> Unit = {},
) {
    val resources = LocalResources.current
    val scope = rememberCoroutineScope()
    val mutation = rememberMutation()
    val (loaded, failure, reload) = rememberLoaded { api.call(*path).resource() }
    var settings by remember { mutableStateOf<JSONObject?>(null) }
    LaunchedEffect(loaded) { if (loaded != null) settings = loaded }
    // The id of the provider in the form, or an empty text for a new one. Their order can change while the form is open.
    var editing by rememberSaveable { mutableStateOf<String?>(null) }
    val current = settings
    val providers = current?.optJSONArray("providers")?.objects().orEmpty()
    fun input(row: JSONObject) = obj("id" to row.text("id"), "kind" to row.text("kind"), "model" to row.text("model"),
        "base_url" to row.text("base_url"), "effort" to row.text("effort"), "api_key" to row.text("api_key"))
    suspend fun put(mode: String, rows: List<JSONObject>, groups: Boolean = current!!.optBoolean("groups_allowed")) {
        val body = obj("revision" to current!!.optInt("revision"), "mode" to mode, "providers" to JSONArray(rows.map(::input)))
        settings = api.call(*path, method = "PUT", body = if (tenant != null) body.put("groups_allowed", groups) else body).resource()
    }
    fun save(mode: String, rows: List<JSONObject>, done: () -> Unit = {}) = mutation.run(done) { put(mode, rows) }
    // Somebody else was faster. The list shows what they saved, and the reason stays below it.
    LaunchedEffect(mutation.failure) { if (mutation.failure in setOf(Failure.Conflict, Failure.SettingsChanged)) reload() }
    Box {
        LazyColumn(Modifier.fillMaxSize(), contentPadding = padding) {
            item {
                FailureRow(failure, reload)
                if (current == null && failure == null) SkeletonRows(4)
            }
            if (current != null) {
                val source = when (current.text("source")) {
                    "group" -> R.string.ai_source_group
                    "group_off", "off" -> R.string.ai_source_off
                    "none" -> R.string.ai_source_none
                    "tenant" -> tenant?.own ?: R.string.ai_source_tenant
                    else -> R.string.ai_source_server
                }
                val allowed = current.optBoolean(if (tenant != null) "tenant_providers_allowed" else "allowed")
                val custom = tenant?.customHint ?: R.string.ai_custom_hint
                val mode = current.text("mode")
                item {
                    Notice(Glyph.Sparkle, stringResource(source))
                    if (!allowed) Text(stringResource(tenant?.unavailable ?: R.string.ai_not_allowed), Modifier.padding(16.dp), color = MaterialTheme.colorScheme.onSurfaceVariant)
                    if (editing == null) Box(Modifier.padding(horizontal = 16.dp)) { ErrorText(mutation.failure) }
                }
                if (allowed) {
                    items(recognitionModes(custom)) { (key, label, hint) ->
                        ListItem(
                            headlineContent = { Text(stringResource(label)) }, supportingContent = { Text(stringResource(hint)) },
                            leadingContent = { RadioButton(mode == key, null, enabled = editable) },
                            modifier = Modifier.clickable(enabled = editable && !mutation.busy) {
                                if (key == "custom" && providers.isEmpty()) editing = "" else if (key != mode) save(key, providers)
                            },
                        )
                    }
                    if (providers.isNotEmpty()) item { SectionLabel(stringResource(R.string.ai_providers)) }
                    itemsIndexed(providers, key = { _, row -> row.text("id") }) { index, row ->
                        ListItem(
                            headlineContent = { Text(aiKinds[row.text("kind")] ?: row.text("kind")) },
                            supportingContent = { Text(listOf(row.text("model"), stringResource(R.string.ai_key_hint, row.text("api_key_hint"))).joinToString(" · ")) },
                            leadingContent = { GlyphTile(Glyph.Sparkle) },
                            trailingContent = if (editable && index > 0) {
                                {
                                    IconButton({
                                        save(mode, providers.toMutableList().apply { add(index - 1, removeAt(index)) })
                                    }, enabled = !mutation.busy) { GlyphIcon(Glyph.Upload, description = stringResource(R.string.ai_try_first)) }
                                }
                            } else null,
                            modifier = Modifier.clickable(enabled = editable) { editing = row.text("id") },
                        )
                    }
                    if (editable && providers.size in 1..4) item { SheetAction(Glyph.Add, stringResource(R.string.ai_add), edge = 16.dp) { editing = "" } }
                }
                if (tenant != null && allowed) item {
                    HorizontalDivider()
                    ToggleRow(Glyph.Box, tenant.allowInventories, tenant.allowInventoriesHint, current.optBoolean("groups_allowed"),
                        editable && !mutation.busy) { on -> mutation.run({}) { put(mode, providers, on) } }
                }
                item { extra() }
            }
        }
    }
    val row = providers.firstOrNull { it.text("id") == editing }
    if (current != null && (editing == "" || row != null)) {
        fun close() { editing = null; mutation.reset() }
        fun merged(values: Map<String, String>) = JSONObject(values).put("id", row?.text("id").orEmpty())
        FormSheet(stringResource(if (row == null) R.string.ai_add else R.string.ai_provider), listOf(
            FormLine("kind", R.string.ai_provider, Input.Choice, required = true, glyph = Glyph.Sparkle, choices = aiKinds.map { Choice(it.key, it.value) }),
            FormLine("model", R.string.model, required = true, limit = 100),
            FormLine("api_key", R.string.ai_key, Input.Password, required = row == null, hint = if (row == null) R.string.ai_key_new else R.string.ai_key_keep),
            FormLine("base_url", R.string.ai_endpoint, Input.Url, hint = R.string.ai_endpoint_hint, limit = 2048),
            FormLine("effort", R.string.ai_effort, Input.Choice, choices = recognitionEfforts.map { (key, label) -> Choice(key, stringResource(label)) }),
        ), mapOf("kind" to (row?.text("kind") ?: "anthropic"), "model" to (row?.text("model") ?: ""), "base_url" to row?.text("base_url").orEmpty(),
            "effort" to row?.text("effort").orEmpty()), mutation, ::close, R.string.ai_check_and_save,
            remove = row?.let { { val rest = providers - it; save(if (rest.isEmpty()) "inherit" else current.text("mode"), rest, ::close) } }) { values ->
            val next = merged(values)
            mutation.run(::close) {
                val test = api.call(*path, "test", method = "POST", body = obj("provider" to next)).resource()
                if (!test.optBoolean("ok")) {
                    scope.launch { message.showSnackbar(resources.getString(if (test.text("error") == "auth") R.string.ai_test_key else R.string.ai_test_failed)) }
                    throw AppError(Failure.ScanUnavailable)
                }
                put("custom", if (row == null) providers + next else providers.map { if (it === row) next else it })
            }
        }
    }
}

/** The entries of the collection set under [key] that nothing uses. */
private fun JSONObject.unused(key: String) = optJSONArray(key)?.objects().orEmpty().filter { it.optBoolean("removable") }

/**
 * Deletes the types and fields that [set] shows as unused, and nothing else. Gives the names of those that stay, because somebody has begun to
 * use them in the meantime.
 */
internal suspend fun InventoryApi.removeUnused(group: Group, set: JSONObject): List<String> {
    fun ids(key: String, id: String) = set.unused(key).map { it.text(id) }.toJson()
    val fields = obj("item_type_ids" to ids("item_types", "item_type_id"), "custom_field_ids" to ids("custom_fields", "custom_field_id"))
    val done = call("groups", group.id, "collection-set", method = "DELETE", body = obj("data" to resource("item_sets", fields))).optJSONObject("meta")
    return done?.strings("kept_item_types").orEmpty() + done?.strings("kept_custom_fields").orEmpty()
}

/** Ready-made types and fields for collections such as coins, books or wine. */
@Composable
internal fun CollectionScreen(group: Group, api: InventoryApi, message: SnackbarHostState, back: () -> Unit, changed: () -> Unit) {
    val resources = LocalResources.current
    val scope = rememberCoroutineScope()
    val mutation = rememberMutation()
    var asking by rememberSaveable { mutableStateOf(false) }
    val (set, failure, reload) = rememberLoaded { api.call("groups", group.id, "collection-set").resource().attributes() }
    val types = set?.optJSONArray("item_types")?.objects().orEmpty()
    val fields = set?.optJSONArray("custom_fields")?.objects().orEmpty()
    AppScreen({ ScreenTitle(stringResource(R.string.collection_set)) }, back = back) { padding ->
        LazyColumn(Modifier.fillMaxSize(), contentPadding = padding) {
            item {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Text(stringResource(R.string.collection_set_intro), color = MaterialTheme.colorScheme.onSurfaceVariant)
                    if (!asking) ErrorText(mutation.failure)
                    if (set != null) {
                        if (!set.optBoolean("complete")) Button({
                            mutation.run({ reload(); changed() }) { api.call("groups", group.id, "collection-set", method = "POST") }
                        }, Modifier.fillMaxWidth(), enabled = !mutation.busy) { Text(stringResource(R.string.collection_add)) }
                        if (set.unused("item_types").isNotEmpty()) OutlinedButton({ mutation.reset(); asking = true }, Modifier.fillMaxWidth(),
                            enabled = !mutation.busy) { Text(stringResource(R.string.collection_remove)) }
                    }
                }
                FailureRow(failure, reload)
                if (set == null && failure == null) SkeletonRows(6)
            }
            if (types.isNotEmpty()) item { SectionLabel(stringResource(R.string.web_item_types)) }
            items(types, key = { "type-${it.text("key")}" }) {
                SetEntry(it, typeIcons[it.text("icon")] ?: Glyph.Box, R.string.collection_taken_type)
            }
            if (fields.isNotEmpty()) item { SectionLabel(stringResource(R.string.web_custom_fields)) }
            items(fields, key = { "field-${it.text("key")}" }) { SetEntry(it, Glyph.Fields, R.string.collection_taken_field) }
        }
    }
    if (asking && set != null) ConfirmInventoryAction(R.string.collection_remove, R.string.delete, stringResource(
        R.string.collection_remove_confirmation, (set.unused("item_types") + set.unused("custom_fields")).joinToString(", ") { it.text("name") },
    ), mutation.busy, mutation.failure, { asking = false; mutation.reset() }) {
        var kept = emptyList<String>()
        mutation.run({
            asking = false
            reload()
            changed()
            scope.launch {
                message.showSnackbar(if (kept.isEmpty()) resources.getString(R.string.deleted)
                else resources.getString(R.string.collection_kept, kept.joinToString(", ")))
            }
        }) { kept = api.removeUnused(group, set) }
    }
}

/**
 * A type or a field of the collection set. Another entry of the set can have been renamed to its name. Adding the set cannot create it then, and
 * [taken] says so.
 */
@Composable
private fun SetEntry(entry: JSONObject, glyph: Glyph, taken: Int) = ListItem(
    headlineContent = { Text(entry.text("name")) }, leadingContent = { GlyphTile(glyph) },
    supportingContent = if (entry.text("state") == "taken") { { Text(stringResource(taken)) } } else null,
    trailingContent = if (entry.text("state") in setOf("added", "own")) {
        { GlyphIcon(Glyph.Check, description = stringResource(R.string.collection_present)) }
    } else null,
)

/** Puts the work back into the queue of the server. */
internal suspend fun InventoryApi.retryJob(group: Group, job: Record) =
    unlessGone { call("g", group.slug, "failed-jobs", job.text("job_type"), job.id, "retry", method = "POST") }

/** Work the server could not finish, with a way to start it again. */
@Composable
internal fun FailedJobsScreen(group: Group, api: InventoryApi, back: () -> Unit) {
    val mutation = rememberMutation()
    val (rows, failure, reload) = rememberLoaded { api.failedJobs(group.slug) }
    AppScreen({ ScreenTitle(stringResource(R.string.failed_jobs)) }, back = back) { padding ->
        LazyColumn(Modifier.fillMaxSize(), contentPadding = padding) {
            item {
                FailureRow(failure ?: mutation.failure, { mutation.reset(); reload() })
                when {
                    rows == null && failure == null -> SkeletonRows(4)
                    rows?.isEmpty() == true -> EmptyInventory(Glyph.CheckCircle, stringResource(R.string.failed_jobs_empty))
                }
            }
            items(rows.orEmpty(), key = Record::id) { job ->
                ListItem(
                    headlineContent = { Text(job.text("title")) },
                    supportingContent = {
                        Column {
                            Text(momentText(job.text("failed_at")))
                            Text(job.text("error"), maxLines = 3)
                        }
                    },
                    leadingContent = { GlyphTile(Glyph.Warning) },
                    trailingContent = if (!job.flag("retryable")) null else {
                        {
                            TextButton({ mutation.run(reload) { api.retryJob(group, job) } }, enabled = !mutation.busy) { Text(stringResource(R.string.retry)) }
                        }
                    },
                )
            }
        }
    }
}
