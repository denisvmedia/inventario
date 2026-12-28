package uk.vojt.denis.inventario

import org.json.JSONException
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

/** Runs the rules that both mobile apps follow against the cases in apps/parity/vectors, one test for each file. */
class ParityVectorsTest {
    /** Runs the other tests of this class again, so that the answer does not depend on which of them ran before. */
    @Test fun everyFileAndCaseHasARunner() {
        ParityVectors.read.clear()
        ParityVectors.runners(javaClass).filter { it.name != "everyFileAndCaseHasARunner" }.forEach { runCatching { it.invoke(ParityVectorsTest()) } }
        assertEquals("", ParityVectors.mistakes().joinToString("\n"))
    }

    @Test fun endpoint() = cases("endpoint.json").check {
        fun parsed() = runCatching { Endpoint.parse(text("address"), flag("allowLocalHttp")) }.getOrNull()
        when (rule) {
            "api" -> parsed()?.display
            "label" -> parsed()?.label
            "web" -> Endpoint.parse(text("address")).site(*texts("path").toTypedArray()).toString()
            else -> unknown()
        }
    }

    @Test fun labels() = cases("labels.json").check {
        Endpoint.parse(text("server")).label(text("payload"))?.let { mapOf("inventory" to it.group, (if (it.area) "area" else "item") to it.id) }
    }

    @Test fun downloadUrls() = cases("download-urls.json").check { Endpoint.parse(text("server")).download(text("link"))?.toString() }

    @Test fun invitations() = cases("invitations.json").check { Endpoint.parse(text("server")).invitation(text("value")) }

    @Test fun catalogQuery() = cases("catalog-query.json").check {
        when (rule) {
            "parameters" -> query("query").parameters()
            "read" -> CatalogQuery.parse(text("text")).members()
            "round trip" -> CatalogQuery.parse(query("query").text()).members()
            "filters" -> query("query").filters
            "archive" -> query("query").archive?.members()
            "subject" -> query("query").isSubject
            "page" -> query("query").spot
            "narrows" -> query("query").narrows(query("start"))
            "cleared" -> query("query").withoutFilters(query("start")).members()
            "within" -> query("query").within(query("start")).members()
            "fits" -> query("query").fits(query("start"))
            "tagged" -> query("query").tagged(texts("tags")).members()
            "lacking" -> query("query").lacking(texts("missing").toSet()).members()
            else -> unknown()
        }
    }

    @Test fun failures() = cases("failures.json").check(every = mapOf("failure" to Failure.entries.map { it.name })) {
        when (rule) {
            "refusal" -> refusal(number("status").toInt(), value("answer").toString()).name
            "text" -> textKey(Failure.valueOf(text("failure")).message())
            else -> unknown()
        }
    }

    @Test fun passwords() = cases("passwords.json").check { newPasswordProblem(text("text").repeat(number("times").toInt()))?.name }

    @Test fun enums() = cases("enums.json").check {
        when (text("list")) {
            "item statuses" -> ItemStatus.entries.map(ItemStatus::code)
            "roles" -> roles.keys
            "item orders" -> sortings.map { it.first }
            "gaps" -> CatalogQuery.gaps
            "warranty states" -> WarrantyState.entries.map(WarrantyState::code)
            "file kinds" -> fileCategories.map { it.first }
            "care kinds" -> CareKind.entries.map(CareKind::path)
            "repeat units" -> repeatUnits.map { it.first }
            "reminder days" -> remindDays
            "tag colors" -> tagColors.keys
            "custom field kinds" -> fieldTypes.keys
            "inbox reasons" -> inboxReasons.map { it.first }
            "activities" -> TrackingKind.entries.map(TrackingKind::path)
            "activity filters" -> text("of").let { kind -> TrackingKind.entries.single { it.path == kind } }.filters.map { it.first }
            "sections" -> groupSections.map { it.first }
            "token scopes" -> tokenScopes.map { it.first }
            "restore ways" -> restoreWays.map { it.first }
            "recognition modes" -> recognitionModes(0).map { it.first }
            "recognition efforts" -> recognitionEfforts.map { it.first }
            "label sheets" -> LabelSheet.entries.map { listOf(it.name.lowercase(), it.columns, it.rows) }
            "feedback kinds" -> feedbackKinds.map { it.first }
            "page sizes" -> mapOf("scrolled" to LIST_PAGE, "records" to RECORD_PAGE, "whole" to LONG_PAGE)
            "limits" -> mapOf("changedRecords" to BULK_PART, "scannedFiles" to SCAN_PHOTO_COUNT, "scannedBytes" to SCAN_FILE_LIMIT)
            else -> unknown()
        }
    }

    @Test fun rights() = cases("roles.json").check {
        fun group() = Group("1", "home", "Home", "CZK", text("role"))
        when (rule) {
            "rights" -> group().let { mapOf("changeItems" to it.canWrite, "managePlaces" to it.canManagePlaces, "deleteInventory" to it.isOwner) }
            "gives" -> rolesToGive(group().isOwner)
            "invites" -> rolesToInvite
            "member" -> group().canChangeMember(text("member"), flag("own"))
            else -> unknown()
        }
    }

    @Test fun warranty() = cases("warranty.json").check {
        val today = LocalDate.parse(text("today"))
        when (rule) {
            "state" -> warrantyState(item(obj("warranty_expires_at" to text("expires"), "status" to text("status"), "draft" to flag("draft"))), today)?.code
            "overdue" -> overdue(text("date"), today)
            else -> unknown()
        }
    }

    @Test fun amounts() = cases("amounts.json").check {
        when (rule) {
            "" -> text("text").run { if (isAmount()) asAmount() else null }
            "draft" -> text("text").run { mapOf("fits" to isAmount(draft = true), "saved" to asNumber(draft = true)) }
            else -> unknown()
        }
    }

    @Test fun formRules() = cases("form-rules.json").check {
        when (rule) {
            "problem" -> FormLine("line", 0, inputOf(text("kind"))).problem(text("value"))?.let(::textKey)
            "can become valid" -> FormLine("line", 0, inputOf(text("kind"))).canBecomeValid(text("value"))
            "ready" -> {
                val lines = parts("lines").map { line ->
                    val condition = if (line.has("shownWhen")) line.raw("shownWhen") else JSONObject()
                    FormLine(line.text("key"), 0, inputOf(line.text("kind", "text")), line.flag("required", false)) { values ->
                        condition.keyNames().all { values[it] == condition.getString(it) }
                    }
                }
                val values = raw("values").let { values -> values.keyNames().associateWith(values::getString) }
                formIsFilled(lines, values) && wrongLine(lines, values) == null
            }
            else -> unknown()
        }
    }

    @Test fun customFields() = cases("custom-fields.json").check {
        when (rule) {
            "valid" -> customValid(rawRows("fields").map(Record::of), raw("values"))
            "problem" -> Record.of(raw("field")).problem(raw("values"))?.let(::textKey)
            "limits" -> limitsOf(text("type"))
            "can become valid" -> Record.of(obj("id" to "field", "type" to text("type"))).canBecomeValid(text("typed"))
            "draft" -> customValues(rawRows("fields").map(Record::of), raw("values"), text("currency"))
            "sent" -> customValue(text("type"), text("typed"), text("currency", ""))
            "options" -> {
                val removed = texts("remove", emptyList())
                var rows = pairs("before").filterNot { it.first in removed }
                for (id in texts("up", emptyList())) rows = moveChoice(rows, id, -1)
                val written = texts("written")
                val edited = rows.mapIndexed { index, (id, _) -> id to written[index] }
                editedChoices(edited, written.drop(rows.size).joinToString("\n"))
            }
            "defaults" -> withDefaults(rawRows("fields").map(Record::of), text("type"), raw("values"))
            else -> unknown()
        }
    }

    @Test fun wire() = cases("wire.json").check {
        when (rule) {
            "rows" -> try { raw("answer").rows().map { it.getString("id") } } catch (_: JSONException) { null }
            "products" -> Wire.scannedProducts(raw("answer")).map { mapOf("name" to it.name, "values" to it.values) }
            "worth" -> item(raw("item")).worth(text("currency"))?.toPlainString()
            "web links" -> Wire.webAddresses(raw("values"))
            "file" -> Wire.file(raw("file")).let { mapOf("title" to it.title, "backup" to it.isBackup) }
            "item type" -> Wire.itemType(raw("row")).let { mapOf("slug" to it.slug, "name" to it.name) }
            "cut" -> text("text").takeRunes(number("limit").toInt())
            "kept fields" -> Wire.writableItemFields
            "edit" -> Wire.editAttributes(raw("item"), form())
            "new" -> Wire.newAttributes(form(), text("currency"), text("type"), raw("draft"))
            "draft" -> Wire.draftValues(form(), text("type"), raw("draft"))
            else -> unknown()
        }
    }

    @Test fun oauthReturn() = cases("oauth-return.json").check {
        val server = Endpoint.parse(text("server", otherwise = "https://inventario.example.test"))
        when (val found = parseMobileReturn(text("address").replace("{app}", BuildConfig.APPLICATION_ID), textOrNull("state"), server)) {
            is MobileReturn.Grant -> mapOf("grant" to found.value)
            is MobileReturn.Error -> mapOf("failure" to found.failure.name)
            null -> null
        }
    }

    @Test fun lock() = cases("lock.json").check {
        when (rule) {
            "digits" -> mapOf("shortest" to AppLock.SHORTEST, "longest" to AppLock.LONGEST)
            "delays" -> AppLock.DELAYS
            "easy" -> AppLock.isEasy(text("pin"))
            "wait" -> AppLock.pause(number("misses").toInt())
            "locks" -> {
                var now = 0L
                val store = object : LockStore {
                    override fun read(): LockState? = null
                    override fun write(value: LockState?) = Unit
                }
                AppLock(store, { it }, { now }).run {
                    choose("2580")
                    change(minutes = number("minutes").toInt())
                    leave()
                    now += number("awayMilliseconds")
                    comeBack()
                    locked
                }
            }
            else -> unknown()
        }
    }

    @Test fun uploadMatch() = cases("upload-match.json").check {
        arrivedCopy(rawRows("files"), text("sha256"), Instant.parse(text("tried")), texts("taken").toSet())
    }

    @Test fun fileNames() = cases("file-names.json").check { Attachment(text("id"), text("title"), "", "").fileName(textOrNull("extension")) }

    @Test fun stagedNames() = cases("staged-names.json").check { stagedName(text("name"), flag("asPhoto"), text("photo"), text("document")) }

    @Test fun deviceNames() = cases("device-names.json").check { deviceName(text("agent")) }

    @Test fun csv() = cases("csv.json").check {
        when (rule) {
            "columns" -> csvColumns.joinToString(",")
            "row" -> csvRow(item(raw("item")), text("place"), text("currency"))
            "cell" -> csvCell(text("text"))
            else -> unknown()
        }
    }

    @Test fun dates() = cases("dates.json").check { dayOf(text("value"), ZoneId.of(text("zone"))).toString() }

    private val textKeys = R.string::class.java.fields.associate { it.getInt(null) to it.name }
    private fun textKey(id: Int) = textKeys.getValue(id)
    private fun inputOf(kind: String) = Input.entries.single { it.name.equals(kind, ignoreCase = true) }

    private fun item(attributes: JSONObject) =
        Wire.item(obj("id" to "i", "attributes" to JSONObject(attributes.toString()).apply { if (!has("name")) put("name", "Item") }))

    private fun VectorCase.form(): ItemFields = part("form").let { form ->
        ItemFields(form.text("name"), form.text("brand", ""), form.text("model", ""), form.text("serial", ""), form.text("comments", ""),
            form.text("area", "").ifBlank { null },
            count = if (form.has("count")) form.number("count").toInt() else null,
            purchase = if (!form.has("purchase")) null else form.part("purchase").let {
                PurchaseFields(it.text("price"), it.text("currency"), it.text("value"), it.text("date"), it.text("warranty"), it.flag("keepConversion", false))
            },
            more = if (!form.has("more")) null else form.part("more").let {
                MoreFields(it.text("shortName"), it.texts("tags"), it.text("seller"), it.text("warrantyNotes"), it.texts("serials"),
                    it.texts("partNumbers"), it.texts("urls"), it.raw("custom"))
            })
    }

    private fun CatalogQuery.allMembers() = mapOf("search" to search, "area" to area, "unassigned" to unassigned, "type" to type, "status" to status,
        "sort" to sort, "warranty" to warranty, "lent" to lent, "place" to place, "seller" to seller, "tags" to tags, "missing" to missing.sorted(),
        "active" to active, "archived" to archived, "other" to other)
    private val usual = CatalogQuery().allMembers()
    private fun CatalogQuery.members() = allMembers().filter { (key, value) -> value != usual[key] }

    private fun VectorCase.query(key: String): CatalogQuery {
        if (value(key) !is JSONObject) return CatalogQuery.parse(text(key))
        val given = part(key)
        return CatalogQuery(given.text("search", ""), given.text("area", ""), given.flag("unassigned", false), given.text("type", ""), given.text("status", ""),
            given.text("sort", ""), given.text("warranty", ""), given.flag("lent", false), given.text("place", ""), given.text("seller", ""),
            given.texts("tags", emptyList()), given.texts("missing", emptyList()).toSet(), given.flag("active", true), given.flag("archived", false),
            if (given.has("other")) given.pairs("other") else emptyList())
    }
}
