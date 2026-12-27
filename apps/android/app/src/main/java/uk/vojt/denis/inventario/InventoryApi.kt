package uk.vojt.denis.inventario

import java.io.File
import java.security.MessageDigest
import java.time.Instant
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject

/** Rows in one request: of a list that grows as it is scrolled, of the records of a settings screen, and of a list that is read to its end. */
internal const val LIST_PAGE = 30
internal const val RECORD_PAGE = 50
internal const val LONG_PAGE = 100
/** Records in one request that changes several of them. */
internal const val BULK_PART = 100

internal class InventoryApi(val connection: Connection) {
    suspend fun call(
        vararg path: String, method: String = "GET", body: Any? = null, query: Map<String, String> = emptyMap(),
        repeatedQuery: List<Pair<String, String>> = emptyList(),
    ): JSONObject = connection.api(*path, method = method, body = body, query = query, repeatedQuery = repeatedQuery)

    suspend fun groups(): List<Group> = buildList {
        var page = 1
        do {
            val body = connection.api("groups", query = mapOf("page" to page.toString(), "per_page" to "$LONG_PAGE"))
            addAll(body.rows().map(Wire::group))
            val totalPages = body.optJSONObject("meta")?.optInt("total_pages", page) ?: page
        } while (page++ < totalPages)
    }

    suspend fun items(
        group: String, search: String = "", area: String = "", unassigned: Boolean = false, page: Int = 1,
        type: String = "", status: String = "", sort: String = "",
        includeInactive: Boolean = true,
        warrantyStatus: String = "",
        onlyLent: Boolean = false,
    ): Page<Item> {
        return itemPage(group, buildList {
            if (search.isNotBlank()) add("q" to search.trim())
            if (area.isNotBlank()) add("area_id" to area)
            if (unassigned) add("unassigned" to "true")
            if (type.isNotBlank()) add("type" to type)
            if (status.isNotBlank()) add("status" to status)
            if (sort.isNotBlank()) add("sort" to sort)
            if (!includeInactive) add("include_inactive" to "false")
            if (warrantyStatus.isNotBlank()) add("warranty_status" to warrantyStatus)
            if (onlyLent) add("lent_out" to "true")
        }, page)
    }

    suspend fun itemPage(group: String, conditions: List<Pair<String, String>>, page: Int, size: Int = LIST_PAGE): Page<Item> {
        val body = connection.api("g", group, "commodities", repeatedQuery = conditions +
            listOf("page" to page.toString(), "per_page" to size.toString()))
        val meta = body.optJSONObject("meta")
        val covers = meta?.optJSONObject("covers")
        val items = body.rows().map { row -> Wire.item(row, covers?.optJSONObject(row.getString("id"))) }
        return Page(items, page < (meta?.optInt("total_pages") ?: 0),
            meta?.optInt("commodities", -1)?.takeIf { it >= 0 },
            meta?.optString("selection_digest")?.takeIf(String::isNotBlank))
    }

    suspend fun locations(group: String): List<Place> =
        pages(group, "locations", "locations").map(Wire::place)

    suspend fun areas(group: String): List<Area> =
        pages(group, "areas", "areas").map(Wire::area)

    // The server replaces the whole record, so every field goes with each change.
    suspend fun savePlace(group: String, id: String?, name: String, address: String, icon: String, description: String) {
        saveStorage("locations", group, id, obj("name" to name.trim(), "address" to address.trim(), "icon" to icon,
            "description" to description.trim()))
    }

    suspend fun saveArea(group: String, id: String?, name: String, placeId: String, icon: String) {
        saveStorage("areas", group, id, obj("name" to name.trim(), "location_id" to placeId, "icon" to icon))
    }

    private suspend fun saveStorage(kind: String, group: String, id: String?, fields: JSONObject) {
        val body = obj("data" to resource(kind, fields, id))
        if (id == null) connection.api("g", group, kind, method = "POST", body = body)
        else connection.api("g", group, kind, id, method = "PUT", body = body)
    }

    suspend fun removeStorage(group: String, area: Boolean, id: String) {
        connection.api("g", group, if (area) "areas" else "locations", id,
            method = "DELETE", query = mapOf("strategy" to "unlink"))
    }

    suspend fun failedJobs(group: String): List<Record> =
        pages(group, "failed-jobs", "total").map(Record::of)

    private suspend fun pages(group: String, path: String, countKey: String): List<JSONObject> = buildList {
        var page = 1
        do {
            val body = connection.api("g", group, path, query = mapOf("page" to page.toString(), "per_page" to "$LONG_PAGE"))
            val rows = body.rows()
            addAll(rows)
            val total = body.optJSONObject("meta")?.optInt(countKey, size) ?: size
            page++
        } while (rows.isNotEmpty() && size < total)
    }

    suspend fun itemTypes(group: String): List<ItemType> =
        connection.api("g", group, "item-types").rows().map(Wire::itemType)

    suspend fun itemActivity(group: String, ids: List<String>): Map<String, ItemActivity> = coroutineScope {
        if (ids.isEmpty()) return@coroutineScope emptyMap()
        val query = ids.map { "commodity_id" to it }
        val loans = async { connection.api("g", group, "loans", "counts", repeatedQuery = query).resource() }
        val services = async { connection.api("g", group, "services", "counts", repeatedQuery = query).resource() }
        val loanCounts = loans.await()
        val serviceCounts = services.await()
        ids.associateWith { ItemActivity(loanCounts.optInt(it) > 0, serviceCounts.optInt(it) > 0) }
    }

    suspend fun tracking(group: String, kind: TrackingKind, filter: String, page: Int): Page<TrackingEntry> {
        if (kind == TrackingKind.Warranties) {
            val result = items(group, page = page, sort = "warranty_expires_at", includeInactive = false, warrantyStatus = filter)
            return Page(result.entries.map { item ->
                val state = WarrantyState.entries.firstOrNull { it.code == filter } ?: WarrantyState.Active
                TrackingEntry(item.id, item.id, item.name, "", item.warrantyExpiresAt,
                    state.label, kind.glyph, state.warning, item.cover)
            }, result.hasMore, result.total)
        }
        val query = if (kind == TrackingKind.Upcoming) mapOf("days" to filter, "include" to "covers")
        else mapOf("page" to page.toString(), "per_page" to "$LIST_PAGE", "state" to filter, "include" to "covers")
        // parity-ops: GET /g/{groupSlug}/upcoming, GET /g/{groupSlug}/loans, GET /g/{groupSlug}/services, GET /g/{groupSlug}/maintenance
        val body = connection.api("g", group, kind.path, query = query)
        val rows = body.rows().map { row ->
            val item = row.optJSONObject("commodity")
            if (kind == TrackingKind.Upcoming) {
                val category = when (row.text("kind")) {
                    "warranty" -> R.string.warranty to Glyph.Shield
                    "loan" -> R.string.lent_out to Glyph.Lent
                    "maintenance" -> R.string.web_maintenance to Glyph.Maintenance
                    else -> R.string.reminder to Glyph.Bell
                }
                TrackingEntry("${row.text("kind")}:${row.text("source_id")}", item?.text("id").orEmpty(), item?.text("name").orEmpty(),
                    row.text("title"), row.text("date"), category.first, category.second,
                    row.optInt("days_left") < 0, Wire.itemCover(item?.optJSONObject("cover")))
            } else readTrackingEntry(kind, row)
        }
        val total = body.optJSONObject("meta")?.optInt("total", rows.size) ?: rows.size
        return Page(rows, kind != TrackingKind.Upcoming && page * LIST_PAGE < total, total)
    }

    private fun readTrackingEntry(kind: TrackingKind, row: JSONObject): TrackingEntry {
        val item = row.optJSONObject("commodity")
        val entry = CareRecord(requireNotNull(kind.care), Record.of(row))
        val returned = entry.record.text("returned_at")
        val label = when {
            kind == TrackingKind.Maintenance -> if (entry.record.flag("enabled")) R.string.web_maintenance else R.string.paused
            returned.isNotBlank() && kind == TrackingKind.Loans -> R.string.tracking_returned
            returned.isNotBlank() -> R.string.tracking_completed
            kind == TrackingKind.Loans -> R.string.lent_out
            else -> R.string.in_service
        }
        return TrackingEntry(entry.record.id, item?.text("id") ?: entry.record.text("commodity_id"), item?.text("name").orEmpty(),
            entry.title, returned.ifBlank { entry.date }, label, kind.glyph, entry.late, Wire.itemCover(item?.optJSONObject("cover")), entry)
    }

    // Counts the items in use, which are the ones a list of the place shows.
    private fun placeValues(values: JSONObject, key: String) = values.optJSONArray(key)?.objects().orEmpty().map {
        PlaceValue(it.text("id"), it.text("name"), it.text("value").toBigDecimalOrNull() ?: java.math.BigDecimal.ZERO,
            it.optInt("valued_count") + it.optInt("unvalued_count"))
    }.filter { it.items > 0 }.sortedByDescending(PlaceValue::value)

    /** What is in every location and area, by its id. */
    suspend fun placeTotals(group: String): Map<String, PlaceValue> {
        val values = connection.api("g", group, "commodities", "values").resource().attributes()
        return (placeValues(values, "location_totals") + placeValues(values, "area_totals")).associateBy(PlaceValue::id)
    }

    suspend fun report(group: String): InventoryReport {
        val counts = connection.api("g", group, "commodities", "counts").resource()
        val values = connection.api("g", group, "commodities", "values").resource().attributes()
        val types = counts.getJSONObject("types")
        val names = itemTypes(group).associateBy(ItemType::slug)
        val buckets = types.keys().asSequence().map { key ->
            ReportType(names[key] ?: ItemType(key, ""), types.getInt(key))
        }.sortedByDescending(ReportType::count).toList()
        val warranties = counts.optJSONObject("warranty_statuses")
        return InventoryReport(buckets, values.text("global_total"), values.optInt("valued_count"),
            values.optInt("unvalued_count"), warranties?.optInt("active") ?: 0,
            warranties?.optInt("expiring") ?: 0, warranties?.optInt("expired") ?: 0,
            placeValues(values, "location_totals"), placeValues(values, "area_totals"))
    }

    suspend fun item(group: String, id: String): Item {
        val body = connection.api("g", group, "commodities", id)
        return Wire.item(body.resource(), body.optJSONObject("meta")?.optJSONObject("cover"))
    }

    suspend fun files(group: String, item: String, page: Int, of: String = "commodity"): Page<Attachment> {
        val body = connection.api("g", group, "files",
            query = mapOf("linked_entity_type" to of, "linked_entity_id" to item,
                "page" to page.toString(), "limit" to "$LIST_PAGE"))
        val entries = Wire.files(body)
        val total = body.optJSONObject("meta")?.optInt("total", 0) ?: 0
        return Page(entries, page * LIST_PAGE < total)
    }

    /** The id of the copy of [file] that an upload first [tried] at that time has left on the server, or null. */
    suspend fun unusedCopy(group: String, file: File, tried: Instant, taken: Set<String>): String? {
        val sum = withContext(Dispatchers.IO) {
            val digest = MessageDigest.getInstance("SHA-256")
            file.forEachBlock { bytes, size -> digest.update(bytes, 0, size) }
            digest.digest().joinToString("") { "%02x".format(it) }
        }
        return arrivedCopy(connection.api("g", group, "files", query = mapOf("page" to "1", "limit" to "$LONG_PAGE")).rows(), sum, tried, taken)
    }

    suspend fun groupFiles(
        group: String, search: String, category: String, page: Int, picker: Boolean = false, tags: Set<String> = emptySet(),
    ): Page<Attachment> {
        val query = mutableMapOf("page" to page.toString(), "limit" to "$LIST_PAGE")
        if (search.isNotBlank()) query["search"] = search.trim()
        if (category.isNotBlank()) query["category"] = category
        if (tags.isNotEmpty()) query["tags"] = tags.sorted().joinToString(",")
        if (picker) query["picker"] = "true"
        val body = connection.api("g", group, "files", query = query)
        val entries = Wire.files(body)
        val total = body.optJSONObject("meta")?.optInt("total", 0) ?: 0
        return Page(entries, page * LIST_PAGE < total, total)
    }

    /** Whether the server took the [category] too: up to version 0.10.0 it keeps the one the file has. */
    suspend fun editFile(group: String, id: String, title: String, description: String, tags: List<String>, category: String): Boolean =
        Record.of(connection.api("g", group, "files", id, method = "PUT", body = obj("data" to resource("files",
            obj("title" to title.trim(), "description" to description.trim(), "tags" to tags.toJson(), "category" to category), id))))
            .text("category").let { it.isEmpty() || it == category }

    /** Changes nothing but the category. A server up to version 0.10.0 refuses that, and the file stays where its type puts it. */
    suspend fun fileUnder(group: String, id: String, category: String) {
        try {
            connection.api("g", group, "files", id, method = "PUT", body = obj("data" to resource("files", obj("category" to category), id)))
        } catch (error: AppError) {
            if (error.failure != Failure.InvalidFields) throw error
        }
    }

    suspend fun unlinkFile(group: String, fileId: String, linkId: String) {
        connection.api("g", group, "files", fileId, "links", linkId, method = "DELETE")
    }

    suspend fun trashFile(group: String, fileId: String) {
        connection.api("g", group, "files", fileId, method = "DELETE")
    }

    suspend fun references(group: String, item: String) =
        connection.api("g", group, "document-references", query = mapOf("commodity_id" to item)).rows().map(Wire::reference)

    suspend fun linkDocument(group: String, item: String, title: String, url: String) {
        connection.api("g", group, "commodities", item, "document-references", method = "POST",
            body = obj("data" to resource("document_references", obj("url" to url.trim(), "title" to title.trim()))))
    }

    suspend fun unlinkDocument(group: String, item: String, reference: String) {
        connection.api("g", group, "commodities", item, "document-references", reference, method = "DELETE")
    }

    suspend fun setCover(group: String, item: String, fileId: String?) {
        connection.api("g", group, "commodities", item, "cover", method = "PATCH",
            body = obj("data" to resource("commodity_cover", obj("file_id" to fileId))))
    }

    suspend fun moveToTrash(group: String, item: String) {
        connection.api("g", group, "commodities", item, method = "DELETE")
    }

    suspend fun changeStatus(
        group: String, item: Item, status: ItemStatus, date: String?, note: String, salePrice: String?,
    ) {
        val current = connection.api("g", group, "commodities", item.id).resource().attributes()
        if (item.revision != null && current.optLong("revision") != item.revision) throw AppError(Failure.Conflict)
        val fields = ItemFields(item.name, item.brand, item.model, item.serial, item.comments, item.areaId)
        val attributes = Wire.editAttributes(current, fields)
        attributes.put("status", status.code)
        attributes.put("status_date", date ?: JSONObject.NULL)
        attributes.put("status_note", note)
        attributes.put("sale_price", salePrice ?: JSONObject.NULL)
        item.revision?.let { attributes.put("revision", it) }
        connection.api("g", group, "commodities", item.id, method = "PUT",
            body = obj("data" to resource("commodities", attributes, item.id)))
    }

    suspend fun update(group: String, id: String, baseRevision: Long?, fields: ItemFields): Item {
        val current = connection.api("g", group, "commodities", id).resource().attributes()
        if (baseRevision != null && current.optLong("revision") != baseRevision) throw AppError(Failure.Conflict)
        val attrs = Wire.editAttributes(current, fields)
        if (baseRevision != null) attrs.put("revision", baseRevision)
        return Wire.item(connection.api("g", group, "commodities", id, method = "PUT",
            body = obj("data" to resource("commodities", attrs, id))).resource())
    }

    suspend fun createDraft(
        group: String, key: String, fields: ItemFields, type: String, extra: JSONObject = JSONObject(),
    ): Draft = Wire.draft(
        connection.api("g", group, "drafts", method = "POST",
            body = obj("data" to resource("commodity_drafts", obj("client_key" to key,
                "values" to Wire.draftValues(fields, type, extra))))),
    )

    suspend fun scan(group: String, photos: List<StagedFile>): List<ScannedProduct> =
        Wire.scannedProducts(connection.scan(group, photos))

    suspend fun inbox(group: String, reason: String, page: Int): Page<InboxEntry> {
        val query = mutableMapOf("page" to page.toString(), "per_page" to "$LIST_PAGE")
        if (reason.isNotBlank()) query["reason"] = reason
        val response = connection.api("g", group, "inbox", query = query)
        val total = response.optJSONObject("meta")?.optInt("entries") ?: 0
        return Page(response.rows().map(Wire::inboxEntry), page * LIST_PAGE < total, total)
    }

    suspend fun draft(group: String, id: String): Draft = Wire.draft(connection.api("g", group, "drafts", id))

    suspend fun updateDraft(group: String, draft: Draft, fields: ItemFields, type: String): Draft = Wire.draft(
        connection.api("g", group, "drafts", draft.id, method = "PUT",
            body = obj("data" to resource("commodity_drafts", obj("revision" to draft.revision,
                "values" to Wire.draftValues(fields, type, draft.values)), draft.id))),
    )

    suspend fun discardDraft(group: String, id: String) {
        connection.api("g", group, "drafts", id, method = "DELETE")
    }

    suspend fun markReviewed(group: String, item: String) {
        connection.api("g", group, "commodities", item, "draft", method = "PATCH",
            body = obj("data" to resource("commodity_draft_mark", obj("draft" to false))))
    }

    suspend fun batch(group: String, id: String): Batch =
        readBatch(connection.api("g", group, "intake", "sessions", id))

    suspend fun startBatch(group: String, files: List<String>, key: String): String {
        val source = obj("file_ids" to JSONArray(files))
        return connection.api("g", group, "intake", "sessions", method = "POST",
            body = obj("data" to resource("intake_sessions", obj("client_key" to key,
                "sources" to JSONArray(listOf(source)))))).resource().getString("id")
    }

    suspend fun selectBatchItem(group: String, id: String, item: String, selected: Boolean) {
        connection.api("g", group, "intake", "sessions", id, "candidates", item, method = "PATCH",
            body = obj("data" to resource("intake_candidates", obj("selected" to selected))))
    }

    suspend fun createBatchDrafts(group: String, id: String): Batch =
        readBatch(connection.api("g", group, "intake", "sessions", id, "drafts", method = "POST"))

    private fun readBatch(body: JSONObject): Batch {
        val attributes = body.resource().attributes()
        val candidates = attributes.optJSONArray("candidates")?.objects().orEmpty().map { row ->
            val name = row.optJSONObject("fields")?.optJSONObject("name")?.text("value").orEmpty()
            BatchCandidate(row.getString("id"), name, row.optBoolean("selected"), row.text("draft_id"))
        }
        val sourceErrors = attributes.optJSONArray("sources")?.objects().orEmpty()
            .filter { it.text("status") == "failed" }
            .map { source ->
                val titles = source.optJSONArray("files")?.objects().orEmpty().mapNotNull { file ->
                    file.text("title").ifBlank { file.text("path") }.takeIf(String::isNotBlank)
                }
                BatchSourceError(source.text("error_code"), titles)
            }
        return Batch(attributes.getString("state"), candidates, body.optJSONObject("meta")?.optInt("failed") ?: 0,
            sourceErrors)
    }

    suspend fun promote(group: Group, draft: Draft, key: String, fields: ItemFields, type: String): Item =
        Wire.item(connection.api("g", group.slug, "drafts", draft.id, "promote", method = "POST",
            body = obj("data" to resource("commodities", Wire.newAttributes(fields, group.currency, type, draft.values)),
                "meta" to obj("revision" to draft.revision, "promotion_key" to key))).resource())

    /** Attaches a file to an entity of the kind [to]: an item, a draft, an area or a location. */
    suspend fun attach(group: String, file: String, entity: String, picture: Boolean, to: String = "commodity") {
        val documents = if (to == "area" || to == "location") "files" else "documents"
        connection.api("g", group, "files", file, "links", method = "POST",
            body = obj("data" to resource("file-links", obj("entity_type" to to, "entity_id" to entity,
                "meta" to if (picture) "images" else documents))))
    }

    suspend fun connectedAccounts(): ConnectedAccounts {
        val options = connection.signInOptions()
        val labels = options.providers.associate { it.name to it.label } + mapOf("google" to "Google", "github" to "GitHub")
        val linked = call("auth", "oauth", "identities").optJSONArray("identities")?.objects().orEmpty().map {
            val name = it.getString("provider")
            SignInProvider(name, labels[name] ?: name) to it.optString("email")
        }
        return ConnectedAccounts(linked, options.providers.filter { free -> linked.none { it.first.name == free.name } }, options.canLink)
    }

    /** The server deletes the account at once. [password] is null for an account that has none. */
    suspend fun deleteAccount(password: String?) {
        connection.api("auth", "me", method = "DELETE", body = if (password == null) JSONObject() else obj("password" to password))
    }
}
