package uk.vojt.denis.inventario

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.core.net.toUri
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

/** The kinds of records an item carries besides its own fields. */
internal enum class CareKind(
    val path: String, val type: String, val glyph: Glyph, val short: Int, val add: Int, val edit: Int, val remove: Int,
) {
    Loan("loans", "commodity_loans", Glyph.Lent, R.string.lend, R.string.lend_item, R.string.edit_loan, R.string.delete_loan),
    Service("services", "commodity_services", Glyph.Service, R.string.to_service, R.string.send_to_service,
        R.string.edit_service, R.string.delete_service),
    Reminder("reminders", "commodity_reminders", Glyph.Bell, R.string.remind, R.string.add_reminder,
        R.string.edit_reminder, R.string.delete_reminder),
    Maintenance("maintenance", "maintenance_schedules", Glyph.Maintenance, R.string.web_maintenance, R.string.add_maintenance,
        R.string.edit_maintenance, R.string.delete_maintenance),
    Supply("supplies", "commodity_supply_links", Glyph.Cart, R.string.supplies, R.string.add_supply,
        R.string.edit_supply, R.string.delete_supply);

    val single get() = this == Loan || this == Service || this == Maintenance
}

internal data class CareRecord(val kind: CareKind, val record: Record) {
    val open get() = record.text("returned_at").isBlank()
    val date get() = record.text(when (kind) {
        CareKind.Loan -> "due_back_at"
        CareKind.Service -> "expected_return_at"
        CareKind.Reminder -> "next_occurrence"
        CareKind.Maintenance -> "next_due_at"
        CareKind.Supply -> ""
    }).ifBlank { if (kind == CareKind.Reminder) record.text("due_on") else "" }
    val title get() = record.text(when (kind) {
        CareKind.Loan -> "borrower_name"
        CareKind.Service -> "provider_name"
        CareKind.Supply -> "label"
        else -> "title"
    })
    val late get() = open && kind != CareKind.Supply && overdue(date) && (kind != CareKind.Maintenance || record.flag("enabled"))
}

/** All records of an item. A kind the server does not know stays empty; a failed request fails the whole list. */
internal suspend fun InventoryApi.care(group: String, item: String): List<CareRecord> = coroutineScope {
    CareKind.entries.map { kind ->
        async {
            try {
                // parity-ops: GET /g/{groupSlug}/commodities/{commodityID}/loans, GET /g/{groupSlug}/commodities/{commodityID}/services,
                //             GET /g/{groupSlug}/commodities/{commodityID}/reminders,
                //             GET /g/{groupSlug}/commodities/{commodityID}/maintenance, GET /g/{groupSlug}/commodities/{commodityID}/supplies
                records("g", group, "commodities", item, kind.path).map { CareRecord(kind, it) }
            } catch (error: AppError) {
                if (error.failure == Failure.Missing && kind == CareKind.Reminder) emptyList() else throw error
            }
        }
    }.awaitAll().flatten()
}

private fun carePath(group: String, item: String, kind: CareKind, existing: Boolean): Array<String> = when {
    existing && kind == CareKind.Maintenance -> arrayOf("g", group, "maintenance")
    existing && kind == CareKind.Reminder -> arrayOf("g", group, "reminders")
    else -> arrayOf("g", group, "commodities", item, kind.path)
}

/** A blank value clears the field: dates and amounts take null, texts take an empty string. */
private fun careFields(kind: CareKind, values: Map<String, String>, create: Boolean) = obj().apply {
    val dates = setOf("lent_at", "due_back_at", "sent_at", "expected_return_at", "next_due_at", "due_on")
    values.forEach { (key, value) ->
        when {
            key in dates -> if (value.isNotBlank()) put(key, value) else if (!create) put(key, org.json.JSONObject.NULL)
            key == "interval_days" || key == "repeat_interval" -> put(key, value.toIntOrNull() ?: 1)
            key == "enabled" -> put(key, value == "true")
            key == "remind_days_before" -> put(key, org.json.JSONArray(value.lines().mapNotNull(String::toIntOrNull).sortedDescending()))
            key == "cost_amount" -> put(key, value.asAmount().toBigDecimalOrNull() ?: org.json.JSONObject.NULL)
            else -> put(key, value)
        }
    }
    if (kind == CareKind.Service && isNull("cost_amount")) {
        remove("cost_currency")
        if (create) remove("cost_amount")
    }
}

internal val repeatUnits = listOf("none" to R.string.repeat_never, "day" to R.string.repeat_days, "week" to R.string.repeat_weeks,
    "month" to R.string.repeat_months, "year" to R.string.repeat_years)
/** How many days before its date a reminder can tell about itself. */
internal val remindDays = listOf(0, 1, 3, 7, 14, 30)

@Composable
private fun careLines(kind: CareKind, create: Boolean): List<FormLine> = when (kind) {
    CareKind.Loan -> listOfNotNull(
        FormLine("borrower_name", R.string.borrower, required = true),
        FormLine("due_back_at", R.string.due_back, Input.Date),
        FormLine("lent_at", R.string.lent_on, Input.Date, required = true).takeIf { create },
        FormLine("borrower_contact", R.string.contact, limit = 200),
        FormLine("borrower_note", R.string.notes, Input.Notes, limit = 1000),
    )
    CareKind.Service -> listOfNotNull(
        FormLine("provider_name", R.string.service_provider, required = true),
        FormLine("reason", R.string.service_reason, Input.Notes, limit = 1000),
        FormLine("sent_at", R.string.sent_on, Input.Date, required = true).takeIf { create },
        FormLine("expected_return_at", R.string.expected_back, Input.Date),
        FormLine("provider_contact", R.string.contact, limit = 200),
        FormLine("cost_amount", R.string.cost, Input.Money),
        FormLine("cost_currency", R.string.currency, Input.Currency) { it["cost_amount"].orEmpty().isNotBlank() },
    )
    CareKind.Reminder -> listOf(
        FormLine("title", R.string.reminder_title, required = true),
        FormLine("due_on", R.string.reminder_date, Input.Date, required = true),
        FormLine("repeat_unit", R.string.repeat, Input.Choice, required = true, glyph = Glyph.Repeat, choices = repeatUnits.map { (key, label) ->
            Choice(key, stringResource(label)) }),
        FormLine("repeat_interval", R.string.repeat_every, Input.Number, required = true) { it["repeat_unit"] != "none" },
        FormLine("remind_days_before", R.string.remind_before, Input.Options, choices = remindDays.map {
            Choice(it.toString(), if (it == 0) stringResource(R.string.same_day) else pluralStringResource(R.plurals.days, it, it))
        }),
    )
    CareKind.Maintenance -> listOf(
        FormLine("title", R.string.maintenance_title, required = true),
        FormLine("interval_days", R.string.maintenance_interval, Input.Number, required = true, hint = R.string.maintenance_interval_hint),
        FormLine("next_due_at", R.string.next_due, Input.Date, required = true),
        FormLine("notes", R.string.notes, Input.Notes, limit = 1000),
        FormLine("enabled", R.string.maintenance_active, Input.Switch, hint = R.string.maintenance_active_hint),
    )
    CareKind.Supply -> listOf(
        FormLine("label", R.string.supply_name, required = true),
        FormLine("url", R.string.supply_url, Input.Url, required = true, limit = 2048),
        FormLine("notes", R.string.notes, Input.Notes, limit = 1000),
    )
}

private fun careValues(kind: CareKind, record: Record?, currency: String): Map<String, String> {
    val today = LocalDate.now()
    if (record == null) return when (kind) {
        CareKind.Loan -> mapOf("lent_at" to today.toString())
        CareKind.Service -> mapOf("sent_at" to today.toString(), "cost_currency" to currency)
        CareKind.Reminder -> mapOf("repeat_unit" to "none", "repeat_interval" to "1", "remind_days_before" to "7\n1")
        CareKind.Maintenance -> mapOf("interval_days" to "180", "next_due_at" to today.plusDays(180).toString(), "enabled" to "true")
        CareKind.Supply -> emptyMap()
    }
    val keys = when (kind) {
        CareKind.Loan -> listOf("borrower_name", "due_back_at", "borrower_contact", "borrower_note")
        CareKind.Service -> listOf("provider_name", "reason", "expected_return_at", "provider_contact", "cost_amount", "cost_currency")
        CareKind.Reminder -> listOf("title", "due_on", "repeat_unit", "repeat_interval")
        CareKind.Maintenance -> listOf("title", "interval_days", "next_due_at", "notes", "enabled")
        CareKind.Supply -> listOf("label", "url", "notes")
    }
    return keys.associateWith(record::text).toMutableMap().apply {
        if (kind == CareKind.Reminder) put("remind_days_before", record.list("remind_days_before").joinToString("\n"))
        if (kind == CareKind.Service && get("cost_currency").isNullOrBlank()) put("cost_currency", currency)
    }
}

/** What to do with the records of an item: null, a new record of a kind, or an open one. */
internal data class CareStep(val kind: CareKind, val record: Record? = null, val finishing: Boolean = false)

/** The form for a new or an open record, and the date it was closed on. */
@Composable
internal fun CareSheet(
    step: CareStep, group: Group, api: InventoryApi, item: String, pieces: Int, close: () -> Unit, changed: (Int) -> Unit,
) {
    val mutation = rememberMutation()
    val kind = step.kind
    val record = step.record
    if (record == null && pieces > 1 && kind.single) {
        // The server keeps these records for one piece only.
        AlertDialog(close, { TextButton(close) { Text(stringResource(android.R.string.ok)) } },
            icon = { GlyphIcon(kind.glyph) }, title = { Text(pluralStringResource(R.plurals.pieces_title, pieces, pieces)) },
            text = { Text(stringResource(R.string.pieces_explanation)) })
        return
    }
    var removing by rememberSaveable { mutableStateOf(false) }
    if (removing && record != null) {
        ConfirmInventoryAction(kind.remove, stringResource(R.string.delete_record_confirmation, CareRecord(kind, record).title),
            mutation.busy, mutation.failure, { mutation.reset(); removing = false }) {
            // parity-ops: DELETE /g/{groupSlug}/commodities/{commodityID}/loans/{loanID},
            //             DELETE /g/{groupSlug}/commodities/{commodityID}/services/{serviceID},
            //             DELETE /g/{groupSlug}/commodities/{commodityID}/supplies/{supplyID},
            //             DELETE /g/{groupSlug}/reminders/{reminderID}, DELETE /g/{groupSlug}/maintenance/{scheduleID}
            mutation.run({ changed(R.string.deleted) }) { api.remove(*carePath(group.slug, item, kind, true), record.id) }
        }
        return
    }
    if (step.finishing && record != null) {
        val (title, key) = when (kind) {
            CareKind.Maintenance -> R.string.mark_done to "done_at"
            CareKind.Loan -> R.string.mark_returned to "returned_at"
            else -> R.string.mark_back to "returned_at"
        }
        val lines = listOf(FormLine(key, R.string.status_date, Input.Date, required = true)) +
            if (kind == CareKind.Service) careLines(kind, false).filter { it.key.startsWith("cost") } else emptyList()
        val initial = mapOf(key to LocalDate.now().toString()) +
            if (kind == CareKind.Service) careValues(kind, record, group.currency).filterKeys { it.startsWith("cost") }
                // Zero stands for a cost nobody has entered yet.
                .mapValues { (field, value) -> if (field == "cost_amount" && value.toBigDecimalOrNull()?.signum() == 0) "" else value } else emptyMap()
        FormSheet(stringResource(title), lines, initial, mutation, close, title) { values ->
            mutation.run({ changed(title) }) {
                val fields = careFields(kind, values - key, create = true).put(key, values[key])
                if (kind == CareKind.Maintenance) api.act(kind.type, fields, "g", group.slug, "maintenance", record.id, "done")
                // parity-ops: POST /g/{groupSlug}/commodities/{commodityID}/loans/{loanID}/return,
                //             POST /g/{groupSlug}/commodities/{commodityID}/services/{serviceID}/return
                else api.act(kind.type, fields, "g", group.slug, "commodities", item, kind.path, record.id, "return")
            }
        }
        return
    }
    FormSheet(stringResource(if (record == null) kind.add else kind.edit), careLines(kind, record == null),
        careValues(kind, record, group.currency), mutation, close, remove = if (record == null) null else { { mutation.reset(); removing = true } },
    ) { values ->
        mutation.run({ changed(R.string.changes_saved) }) {
            // parity-ops: POST /g/{groupSlug}/commodities/{commodityID}/loans, PATCH /g/{groupSlug}/commodities/{commodityID}/loans/{loanID},
            //             POST /g/{groupSlug}/commodities/{commodityID}/services, PATCH /g/{groupSlug}/commodities/{commodityID}/services/{serviceID},
            //             POST /g/{groupSlug}/commodities/{commodityID}/supplies, PATCH /g/{groupSlug}/commodities/{commodityID}/supplies/{supplyID},
            //             POST /g/{groupSlug}/commodities/{commodityID}/reminders, PATCH /g/{groupSlug}/reminders/{reminderID},
            //             POST /g/{groupSlug}/commodities/{commodityID}/maintenance, PATCH /g/{groupSlug}/maintenance/{scheduleID}
            api.saveRecord(kind.type, record?.id, careFields(kind, values, record == null),
                *carePath(group.slug, item, kind, record != null))
        }
    }
}

/** The records an item can get, one tap from its page. */
@Composable
internal fun CareActions(kinds: List<CareKind>, choose: (CareKind) -> Unit) {
    LazyRow(contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        items(kinds) { kind ->
            FilledTonalButton({ choose(kind) }, contentPadding = PaddingValues(start = 14.dp, end = 18.dp)) {
                GlyphIcon(kind.glyph, Modifier.size(18.dp))
                Spacer(Modifier.width(8.dp))
                Text(stringResource(kind.short))
            }
        }
    }
}

@Composable
private fun CareRecord.heading(): String = when (kind) {
    CareKind.Loan -> stringResource(R.string.lent_to, title)
    CareKind.Service -> stringResource(R.string.in_service_at, title)
    else -> title
}

/** One open record. The button does what is needed most often: it closes the record. */
@Composable
internal fun CareRow(entry: CareRecord, canWrite: Boolean, open: () -> Unit, finish: () -> Unit) {
    val colors = MaterialTheme.colorScheme
    val detail = when (entry.kind) {
        CareKind.Supply -> entry.record.text("url").toUri().host
        CareKind.Maintenance -> entry.record.int("interval_days").let { days ->
            listOfNotNull(if (!entry.record.flag("enabled")) stringResource(R.string.paused) else trackingDate(entry.date),
                pluralStringResource(R.plurals.every_days, days, days)).joinToString(" · ")
        }
        else -> entry.date.takeIf(String::isNotBlank)?.let { trackingDate(it) }
    }
    ListItem(
        headlineContent = { Text(entry.heading(), maxLines = 2, overflow = TextOverflow.Ellipsis) },
        supportingContent = detail?.let { text ->
            { Text(if (entry.late) stringResource(R.string.tracking_overdue_date, text) else text,
                color = if (entry.late) colors.error else colors.onSurfaceVariant) }
        },
        leadingContent = { GlyphTile(entry.kind.glyph) },
        trailingContent = when {
            !canWrite -> null
            entry.kind == CareKind.Loan || entry.kind == CareKind.Service -> {
                { TextButton(finish) { Text(stringResource(if (entry.kind == CareKind.Loan) R.string.returned_action else R.string.back_action)) } }
            }
            entry.kind == CareKind.Maintenance -> { { TextButton(finish) { Text(stringResource(R.string.done_action)) } } }
            entry.kind == CareKind.Supply -> {
                { IconButton(finish) { GlyphIcon(Glyph.Edit, description = stringResource(R.string.edit_supply)) } }
            }
            else -> null
        },
        modifier = Modifier.clickable(enabled = canWrite || entry.kind == CareKind.Supply, onClick = open),
    )
}

/** What happened to an item, newest first, with closed loans and repairs. */
@Composable
internal fun HistoryScreen(
    group: Group, api: InventoryApi, item: String, areas: List<Area>, places: List<Place>, reload: Int, back: () -> Unit,
) {
    var refresh by remember { mutableIntStateOf(0) }
    val events = rememberPaged(api, item, reload = reload + refresh, key = Record::id) { page ->
        api.recordPage("g", group.slug, "commodities", item, "events", page = page, count = "events")
    }
    AppScreen({ ScreenTitle(stringResource(R.string.history)) }, back = back) { padding ->
        Refreshable(events.pulled, { events.pulled = true; refresh++ }, padding.calculateTopPadding()) {
            LazyColumn(Modifier.fillMaxSize(), contentPadding = padding) {
                paged(events, Record::id, { EmptyInventory(Glyph.History, stringResource(R.string.history_empty)) }) { event ->
                    HistoryRow(event, group, areas, places)
                }
            }
        }
    }
}

private val eventLooks = mapOf(
    "created" to (Glyph.Add to R.string.event_created), "updated" to (Glyph.Edit to R.string.event_updated),
    "status_changed" to (Glyph.Swap to R.string.event_status), "moved" to (Glyph.Place to R.string.event_moved),
    "price_changed" to (Glyph.Coins to R.string.event_price), "cover_changed" to (Glyph.Photo to R.string.event_cover),
    "lent_out" to (Glyph.Lent to R.string.event_lent), "returned" to (Glyph.Check to R.string.event_returned),
    "loan_updated" to (Glyph.Lent to R.string.event_loan_updated), "loan_reminder_sent" to (Glyph.Bell to R.string.event_loan_reminder),
    "sent_for_service" to (Glyph.Service to R.string.event_service), "back_from_service" to (Glyph.Check to R.string.event_service_back),
    "service_updated" to (Glyph.Service to R.string.event_service_updated), "deleted" to (Glyph.Delete to R.string.event_deleted),
    "restored" to (Glyph.Restore to R.string.event_restored), "group_moved" to (Glyph.Move to R.string.event_group_moved),
)

@Composable
private fun HistoryRow(event: Record, group: Group, areas: List<Area>, places: List<Place>) {
    val (glyph, label) = eventLooks[event.text("kind")] ?: (Glyph.Info to R.string.event_updated)
    val before = event.values.optJSONObject("before")
    val after = event.values.optJSONObject("after")
    val detail = when (event.text("kind")) {
        "status_changed" -> listOf(before, after).mapNotNull { side -> ItemStatus.entries.firstOrNull { it.code == side?.text("status") } }
            .map { stringResource(it.label) }.joinToString(" → ")
        "moved" -> listOf(before, after).map { side ->
            areas.firstOrNull { it.id == side?.text("area_id") }?.let { areaName(it, places) } ?: stringResource(R.string.unassigned)
        }.joinToString(" → ")
        "price_changed" -> listOf(before, after).mapNotNull { it?.text("current_price")?.takeIf(String::isNotBlank) }
            .map { money(it, group.currency) }.joinToString(" → ")
        "lent_out", "returned", "loan_updated" -> (after ?: before)?.text("borrower_name").orEmpty()
        "sent_for_service", "back_from_service", "service_updated" -> (after ?: before)?.text("provider_name").orEmpty()
        else -> event.text("note")
    }
    val actor = event.values.optJSONObject("meta")?.optJSONObject("actor")?.let { it.text("name").ifBlank { it.text("email") } }.orEmpty()
    ListItem(
        headlineContent = { Text(stringResource(label)) },
        supportingContent = {
            Column {
                if (detail.isNotBlank()) Text(detail, color = MaterialTheme.colorScheme.onSurface)
                Text(listOf(momentText(event.text("occurred_at")), actor).filter(String::isNotBlank).joinToString(" · "))
            }
        },
        leadingContent = { GlyphTile(glyph) },
    )
}

/** Date and time of a server timestamp in the zone and the format of the phone. */
@Composable
internal fun momentText(value: String): String {
    val locale = androidx.compose.ui.platform.LocalConfiguration.current.locales[0]
    return runCatching {
        java.time.format.DateTimeFormatter.ofLocalizedDateTime(java.time.format.FormatStyle.MEDIUM, java.time.format.FormatStyle.SHORT)
            .withLocale(locale).format(Instant.parse(value).atZone(ZoneId.systemDefault()))
    }.getOrDefault(value.take(10))
}
