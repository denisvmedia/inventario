package uk.vojt.denis.inventario

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp

/** Creates a tenant, or changes the names and the address of [tenant]. */
@Composable
internal fun TenantForm(office: Office, tenant: Record?, close: () -> Unit) {
    val mutation = rememberMutation()
    FormSheet(stringResource(if (tenant == null) R.string.new_tenant else R.string.edit), listOf(
        FormLine("name", R.string.seller_name, required = true, limit = 100),
        FormLine("slug", R.string.tenant_slug, Input.Code, required = tenant != null, limit = 50,
            hint = if (tenant == null) R.string.tenant_slug_optional else R.string.tenant_slug_hint),
        FormLine("domain", R.string.tenant_domain, Input.Code, limit = 255, hint = R.string.tenant_domain_hint),
    ), listOf("name", "slug", "domain").associateWith { tenant?.text(it).orEmpty() }, mutation, { mutation.reset(); close() },
        intro = if (tenant == null) stringResource(R.string.new_tenant_text) else null) { values ->
        mutation.run({ close(); office.changed(R.string.changes_saved) }) {
            if (tenant == null) office.api.call("admin", "tenants", method = "POST", body = obj(*values.filterValues(String::isNotEmpty).toList().toTypedArray()))
            else office.api.call("admin", "tenants", tenant.id, method = "PATCH", body = obj(*values.toList().toTypedArray()))
        }
    }
}

/** Asks why, because the server keeps the reason in its audit log. */
@Composable
private fun ReasonSheet(title: Int, text: String, danger: Boolean, close: () -> Unit, done: () -> Unit, act: suspend (String) -> Unit) {
    val mutation = rememberMutation()
    FormSheet(stringResource(title), listOf(FormLine("reason", R.string.reason, Input.Notes, required = true, limit = 500, hint = R.string.reason_hint)),
        emptyMap(), mutation, { mutation.reset(); close() }, title, text, danger = danger) { values ->
        mutation.run({ close(); done() }) { act(values.getValue("reason")) }
    }
}

@Composable
private fun PageMenu(actions: List<Triple<Glyph, Int, () -> Unit>>) {
    var shown by remember { mutableStateOf(false) }
    IconButton({ shown = true }) { GlyphIcon(Glyph.More, description = stringResource(R.string.more_actions)) }
    DropdownMenu(shown, { shown = false }) {
        actions.forEach { (glyph, label, act) ->
            DropdownMenuItem({ Text(stringResource(label)) }, leadingIcon = { GlyphIcon(glyph) }, onClick = { shown = false; act() })
        }
    }
}

@Composable
private fun Facts(text: String) = Text(text, Modifier.padding(start = 16.dp, end = 16.dp, bottom = 8.dp),
    style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)

@Composable
internal fun TenantPage(office: Office, id: String, back: () -> Unit, open: (String, String) -> Unit) {
    val (tenant, failure, reload) = rememberLoaded(id, office.changes) { office.api.record("admin", "tenants", id) }
    val pager = rememberPagerState { 3 }
    var step by rememberSaveable { mutableStateOf("") }
    val active = tenant?.text("status") == "active"
    val name = tenant?.text("name").orEmpty()
    AppScreen({ ScreenTitle(name) }, back = back, hidesOnScroll = false, fill = true, actions = {
        if (tenant != null && office.full) {
            IconButton({ step = "edit" }) { GlyphIcon(Glyph.Edit, description = stringResource(R.string.edit)) }
            PageMenu(listOf(
                if (active) Triple(Glyph.Lock, R.string.suspend_tenant) { step = "suspend" } else Triple(Glyph.Unlock, R.string.reactivate_tenant) { step = "reactivate" },
                Triple(Glyph.Delete, R.string.delete_tenant) { step = "delete" },
            ))
        }
    }) { padding ->
        if (tenant == null) Column(Modifier.padding(padding)) {
            FailureRow(failure, reload)
            if (failure == null) SkeletonRows()
        } else OfficeTabs(pager, listOf(R.string.users, R.string.inventories, R.string.recognition), padding, {
            Facts(listOf(tenant.text("slug"), tenant.text("domain"), stringResource(R.string.created_on, trackingDate(tenant.text("created_at"))))
                .filter(String::isNotBlank).joinToString(" · "))
            tenantState(tenant.text("status"))?.let { state ->
                Notice(Glyph.Lock, stringResource(state) + ". " + stringResource(R.string.tenant_stopped_text),
                    if (office.full) stringResource(R.string.reactivate) else null) { step = "reactivate" }
            }
            FailureRow(failure, reload)
        }) { page, bottom ->
            when (page) {
                0 -> UserList(office, id, bottom) { open("user", it) }
                1 -> InventoryList(office, id, bottom) { open("inventory", it) }
                else -> Providers(office.api, arrayOf("admin", "tenants", id, "ai-vision"), office.message,
                    PaddingValues(bottom = bottom), tenant = TenantProviderLabels(
                        own = R.string.ai_source_own,
                        customHint = R.string.ai_custom_tenant_hint,
                        unavailable = R.string.ai_not_allowed_tenants,
                        allowInventories = R.string.ai_groups_allowed,
                        allowInventoriesHint = R.string.ai_groups_allowed_hint,
                    ), editable = office.full)
            }
        }
    }
    fun close() { step = "" }
    when (step) {
        "edit" -> TenantForm(office, tenant, ::close)
        "suspend", "reactivate" -> {
            val on = step == "reactivate"
            ReasonSheet(if (on) R.string.reactivate_tenant else R.string.suspend_tenant,
                stringResource(if (on) R.string.reactivate_tenant_text else R.string.suspend_tenant_text), !on, ::close,
                { office.changed(if (on) R.string.tenant_reactivated else R.string.tenant_now_suspended) }) { reason ->
                office.api.call("admin", "tenants", id, if (on) "reactivate" else "suspend", method = "POST", body = obj("reason" to reason))
            }
        }
        "delete" -> {
            val mutation = rememberMutation()
            FormSheet(stringResource(R.string.delete_tenant), listOf(FormLine("slug", R.string.tenant_slug, Input.Code, required = true, limit = 50)),
                emptyMap(), mutation, ::close, R.string.delete, stringResource(R.string.delete_tenant_text, name, tenant?.text("slug").orEmpty()), danger = true) { values ->
                mutation.run({ close(); office.changed(R.string.tenant_being_deleted); back() }) {
                    if (values["slug"] != tenant?.text("slug")) throw AppError(Failure.WrongSlug)
                    office.api.remove("admin", "tenants", id, query = mapOf("confirm_slug" to values.getValue("slug")))
                }
            }
        }
    }
}

@Composable
internal fun OfficeInventoryPage(office: Office, id: String, back: () -> Unit, open: (String, String) -> Unit) {
    val (group, failure, reload) = rememberLoaded(id, office.changes) { office.api.record("admin", "groups", id) }
    val (members, memberFailure, reloadMembers) = rememberLoaded(id, office.changes) { office.api.records("admin", "groups", id, "members") }
    var chosen by remember { mutableStateOf<Record?>(null) }
    var step by rememberSaveable { mutableStateOf("") }
    val mutation = rememberMutation()
    val editable = group?.text("status") == "active"
    val name = group?.text("name").orEmpty()
    fun close() { chosen = null; step = ""; mutation.reset() }
    fun finish(text: Int) { close(); office.changed(text) }
    AppScreen({ ScreenTitle(name) }, back = back,
        actions = { if (editable) PageMenu(listOf(Triple(Glyph.Delete, R.string.delete_inventory) { step = "delete" })) },
        fab = {
            if (editable) ExtendedFloatingActionButton(onClick = { step = "add" }, text = { Text(stringResource(R.string.add_member)) },
                icon = { GlyphIcon(Glyph.PersonAdd, description = stringResource(R.string.add_member)) })
        },
    ) { padding ->
        LazyColumn(Modifier.fillMaxSize(), contentPadding = padding.withButton()) {
            item {
                FailureRow(failure ?: memberFailure, { reload(); reloadMembers() })
                if (group == null && failure == null) SkeletonRows(4)
            }
            if (group != null) item {
                Facts(listOf(group.text("currency"), stringResource(R.string.created_on, trackingDate(group.text("created_at")))).joinToString(" · "))
                if (!editable) Notice(Glyph.Hourglass, stringResource(R.string.inventory_being_deleted))
                val tenant = group.values.optJSONObject("tenant")
                if (tenant != null) SettingsRow(Glyph.Briefcase, tenant.text("name"), stringResource(R.string.tenant)) { open("tenant", tenant.text("id")) }
                SectionLabel(stringResource(R.string.members))
            }
            items(members.orEmpty(), key = Record::id) { member ->
                val user = member.values.optJSONObject("user")
                val person = user?.text("name").orEmpty().ifBlank { user?.text("email").orEmpty() }
                ListItem(
                    headlineContent = { Text(person) }, supportingContent = { Text(user?.text("email").orEmpty()) },
                    leadingContent = { Avatar(person, 40.dp, "", own = false) },
                    trailingContent = { Text(roleName(member.text("role")), style = MaterialTheme.typography.labelLarge) },
                    modifier = Modifier.clickable { step = ""; chosen = member },
                )
            }
        }
    }
    val member = chosen
    val email = member?.values?.optJSONObject("user")?.text("email").orEmpty()
    when {
        step == "add" -> AddMember(office, id, group?.text("tenant_id").orEmpty(), members.orEmpty().map { it.text("member_user_id") }.toSet(), ::close) {
            finish(R.string.member_added)
        }
        step == "delete" -> ConfirmInventoryAction(R.string.delete_inventory, stringResource(R.string.office_delete_inventory_text, name),
            mutation.busy, mutation.failure, ::close) { mutation.run({ finish(R.string.inventory_being_deleted) }) { office.api.remove("admin", "groups", id) } }
        member != null && step == "role" -> ChoiceSheet(stringResource(R.string.role), roleChoices(roles.keys), member.text("role"), { step = "" }) { role ->
            step = ""
            mutation.run({ finish(R.string.changes_saved) }) {
                office.api.call("admin", "groups", id, "members", member.text("member_user_id"), method = "PATCH", body = obj("role" to role))
            }
        }
        member != null && step == "remove" -> ConfirmInventoryAction(R.string.remove_member, stringResource(R.string.remove_member_confirmation, email),
            mutation.busy, mutation.failure, ::close) {
            mutation.run({ finish(R.string.member_removed) }) { office.api.remove("admin", "groups", id, "members", member.text("member_user_id")) }
        }
        member != null -> AppSheet(::close, member.values.optJSONObject("user")?.text("name")?.ifBlank { email }, mutation.busy) {
            Box(Modifier.padding(horizontal = 24.dp)) { ErrorText(mutation.failure) }
            SheetAction(Glyph.Info, stringResource(R.string.open_user), email) { val user = member.text("member_user_id"); close(); open("user", user) }
            if (editable) {
                SheetAction(Glyph.Key, stringResource(R.string.change_role), roleName(member.text("role")), enabled = !mutation.busy) { mutation.reset(); step = "role" }
                SheetAction(Glyph.Delete, stringResource(R.string.remove_member), danger = true, enabled = !mutation.busy) { mutation.reset(); step = "remove" }
            }
        }
    }
}

/** Only a user of the same tenant can be a member, so the choice is among those. */
@Composable
private fun AddMember(office: Office, group: String, tenant: String, present: Set<String>, close: () -> Unit, done: () -> Unit) {
    var search by rememberSaveable { mutableStateOf("") }
    var user by remember { mutableStateOf<Record?>(null) }
    val mutation = rememberMutation()
    val list = rememberPaged(office, tenant, search, reload = 0, key = Record::id, wait = if (search.isBlank()) 0 else 250) { page ->
        office.api.recordPage("admin", "tenants", tenant, "users", page = page, count = "total",
            query = mapOf("sort" to "name", "q" to search.trim()).filterValues(String::isNotEmpty)).let { found ->
            found.copy(entries = found.entries.filter { it.id !in present })
        }
    }
    val chosen = user
    if (chosen != null) ChoiceSheet(chosen.text("name").ifBlank { chosen.text("email") }, roleChoices(roles.keys), null, { user = null }) { role ->
        user = null
        mutation.run(done) { office.api.call("admin", "groups", group, "members", method = "POST", body = obj("userID" to chosen.id, "role" to role)) }
    }
    else AppSheet(close, stringResource(R.string.add_member), mutation.busy) {
        Box(Modifier.padding(start = 24.dp, end = 12.dp, bottom = 8.dp)) { SearchPill(search, { search = it.take(100) }, stringResource(R.string.search_users)) }
        if (mutation.busy) LinearProgressIndicator(Modifier.fillMaxWidth().padding(horizontal = 24.dp))
        Box(Modifier.padding(horizontal = 24.dp)) { ErrorText(mutation.failure) }
        LazyColumn(Modifier.weight(1f, fill = false).heightIn(min = 320.dp)) {
            paged(list, Record::id, { EmptyInventory(Glyph.Group, stringResource(R.string.nobody_to_add)) }) { row ->
                val name = row.text("name").ifBlank { row.text("email") }
                ListItem(
                    headlineContent = { Text(name) }, supportingContent = { Text(row.text("email")) },
                    leadingContent = { Avatar(name, 40.dp, "", own = false) },
                    modifier = Modifier.clickable(enabled = !mutation.busy) { mutation.reset(); user = row }.padding(horizontal = 8.dp),
                    colors = ListItemDefaults.colors(containerColor = androidx.compose.ui.graphics.Color.Transparent),
                )
            }
        }
    }
}

@Composable
internal fun OfficeUserPage(office: Office, id: String, acting: Acting, back: () -> Unit, open: (String, String) -> Unit) {
    val (user, failure, reload) = rememberLoaded(id, office.changes) { office.api.record("admin", "users", id) }
    var step by rememberSaveable { mutableStateOf("") }
    val mutation = rememberMutation()
    fun close() { step = ""; mutation.reset() }
    val name = user?.run { text("name").ifBlank { text("email") } }.orEmpty()
    AppScreen({ ScreenTitle(name) }, back = back) { padding ->
        LazyColumn(Modifier.fillMaxSize(), contentPadding = padding) {
            item {
                FailureRow(failure, reload)
                if (user == null && failure == null) SkeletonRows(5)
            }
            if (user != null) {
                val state = userState(user)
                val waiting = user.flag("awaits_email_confirmation")
                val operator = user.flag("is_system_admin")
                item {
                    Row(Modifier.padding(16.dp), horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
                        Avatar(name, 64.dp, "", own = false)
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                            Text(name, style = MaterialTheme.typography.titleLarge)
                            Text(user.text("email"), color = MaterialTheme.colorScheme.onSurfaceVariant)
                            if (state != null) TrackingBadge(state, warning = true)
                        }
                    }
                    Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        if (office.full && state == null && !operator) Button({ step = "act" }, Modifier.weight(1f)) { Text(stringResource(R.string.act_as)) }
                        if (waiting) Button({ step = "activate" }, Modifier.weight(1f)) { Text(stringResource(R.string.activate)) }
                        if (state == null || waiting) OutlinedButton({ step = "block" }, Modifier.weight(1f),
                            colors = ButtonDefaults.outlinedButtonColors(contentColor = MaterialTheme.colorScheme.error)) { Text(stringResource(R.string.block)) }
                        else Button({ step = "unblock" }, Modifier.weight(1f)) { Text(stringResource(R.string.unblock)) }
                    }
                    Spacer(Modifier.height(8.dp))
                    val seen = user.text("last_login_at")
                    val sessions = user.int("active_session_count")
                    Fact(R.string.last_sign_in, if (seen.isBlank()) stringResource(R.string.never) else momentText(seen))
                    Fact(R.string.open_sessions, pluralStringResource(R.plurals.session_count, sessions, sessions))
                    Fact(R.string.registered, trackingDate(user.text("created_at")))
                    SettingsRow(Glyph.Briefcase, stringResource(R.string.open_tenant)) { open("tenant", user.text("tenant_id")) }
                    SectionLabel(stringResource(R.string.inventories))
                }
                val groups = user.values.optJSONArray("group_memberships")?.objects().orEmpty()
                if (groups.isEmpty()) item { Facts(stringResource(R.string.no_memberships)) }
                items(groups, key = { it.text("group_id") }) { group ->
                    ListItem(
                        headlineContent = { Text(group.text("group_name")) },
                        supportingContent = { Text(stringResource(R.string.member_since, trackingDate(group.text("joined_at")))) },
                        leadingContent = { GlyphTile(Glyph.Box) },
                        trailingContent = { Text(roleName(group.text("role")), style = MaterialTheme.typography.labelLarge) },
                        modifier = Modifier.clickable { open("inventory", group.text("group_id")) },
                    )
                }
            }
        }
    }
    when (step) {
        "act" -> ConfirmInventoryAction(R.string.act_as, stringResource(R.string.act_as_text, name), mutation.busy, mutation.failure, ::close) {
            mutation.run(::close) { acting.start(id) }
        }
        "block" -> ReasonSheet(R.string.block, stringResource(if (user?.flag("awaits_email_confirmation") == true) R.string.block_waiting_text else R.string.block_text, name),
            true, ::close, { office.changed(R.string.user_now_blocked) }) { reason ->
            office.api.call("admin", "users", id, "block", method = "POST", body = obj("reason" to reason))
        }
        "unblock", "activate" -> {
            val activating = step == "activate"
            ReasonSheet(if (activating) R.string.activate else R.string.unblock,
                stringResource(if (activating) R.string.activate_text else R.string.unblock_text, name), false, ::close,
                { office.changed(R.string.user_can_sign_in) }) { reason ->
                office.api.call("admin", "users", id, "unblock", method = "POST", body = obj("reason" to reason))
            }
        }
    }
}
