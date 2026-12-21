package uk.vojt.denis.inventario

import org.json.JSONObject
import org.json.JSONArray
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope

internal class InventoryApi(private val connection: Connection) {
    suspend fun groups(): List<Group> = buildList {
        var page = 1
        do {
            val body = connection.api("groups", query = mapOf("page" to page.toString(), "per_page" to "100"))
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
        val query = mutableMapOf("page" to page.toString(), "per_page" to "30")
        if (search.isNotBlank()) query["q"] = search.trim()
        if (area.isNotBlank()) query["area_id"] = area
        if (unassigned) query["unassigned"] = "true"
        if (type.isNotBlank()) query["type"] = type
        if (status.isNotBlank()) query["status"] = status
        if (sort.isNotBlank()) query["sort"] = sort
        if (!includeInactive) query["include_inactive"] = "false"
        if (warrantyStatus.isNotBlank()) query["warranty_status"] = warrantyStatus
        if (onlyLent) query["lent_out"] = "true"
        val body = connection.api("g", group, "commodities", query = query)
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

    suspend fun savePlace(group: String, id: String?, name: String, address: String) {
        saveStorage("locations", group, id, obj("name" to name.trim(), "address" to address.trim()))
    }

    suspend fun saveArea(group: String, id: String?, name: String, placeId: String) {
        saveStorage("areas", group, id, obj("name" to name.trim(), "location_id" to placeId))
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

    private suspend fun pages(group: String, path: String, countKey: String): List<JSONObject> = buildList {
        var page = 1
        do {
            val body = connection.api("g", group, path, query = mapOf("page" to page.toString(), "per_page" to "100"))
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
        else mapOf("page" to page.toString(), "per_page" to "30", "state" to filter, "include" to "covers")
        val body = connection.api("g", group, kind.path, query = query)
        val rows = body.rows().map { row ->
            val item = row.optJSONObject("commodity")
            if (kind == TrackingKind.Upcoming) {
                val category = when (row.text("kind")) {
                    "warranty" -> R.string.report_warranty to Glyph.Shield
                    "loan" -> R.string.lent_out to Glyph.Link
                    "maintenance" -> R.string.web_maintenance to Glyph.Equipment
                    else -> R.string.reminder to Glyph.Tag
                }
                TrackingEntry("${row.text("kind")}:${row.text("source_id")}", item?.text("id").orEmpty(), item?.text("name").orEmpty(),
                    row.text("title"), row.text("date"), category.first, category.second,
                    row.optInt("days_left") < 0, Wire.itemCover(item?.optJSONObject("cover")))
            } else readTrackingEntry(kind, row)
        }
        val total = body.optJSONObject("meta")?.optInt("total", rows.size) ?: rows.size
        return Page(rows, kind != TrackingKind.Upcoming && page * 30 < total, total)
    }

    suspend fun itemTracking(group: String, id: String): List<TrackingEntry> = coroutineScope {
        val loans = async { connection.api("g", group, "commodities", id, "loans").rows() }
        val services = async { connection.api("g", group, "commodities", id, "services").rows() }
        loans.await().filter { it.text("returned_at").isBlank() }.map { readTrackingEntry(TrackingKind.Loans, it) } +
            services.await().filter { it.text("returned_at").isBlank() }.map { readTrackingEntry(TrackingKind.Service, it) }
    }

    private fun readTrackingEntry(kind: TrackingKind, row: JSONObject): TrackingEntry {
        val item = row.optJSONObject("commodity")
        val loan = kind == TrackingKind.Loans
        val date = row.text(if (loan) "due_back_at" else "expected_return_at")
        val returned = row.text("returned_at")
        val label = when {
            returned.isNotBlank() && loan -> R.string.tracking_returned
            returned.isNotBlank() -> R.string.tracking_completed
            loan -> R.string.lent_out
            else -> R.string.in_service
        }
        return TrackingEntry(row.getString("id"), item?.text("id") ?: row.text("commodity_id"), item?.text("name").orEmpty(),
            row.text(if (loan) "borrower_name" else "provider_name"),
            returned.ifBlank { date }, label, kind.glyph, returned.isBlank() && overdue(date),
            Wire.itemCover(item?.optJSONObject("cover")))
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
            warranties?.optInt("expiring") ?: 0, warranties?.optInt("expired") ?: 0)
    }

    suspend fun item(group: String, id: String): Item {
        val body = connection.api("g", group, "commodities", id)
        return Wire.item(body.resource(), body.optJSONObject("meta")?.optJSONObject("cover"))
    }

    suspend fun files(group: String, item: String, page: Int): Page<Attachment> {
        val body = connection.api("g", group, "files",
            query = mapOf("linked_entity_type" to "commodity", "linked_entity_id" to item,
                "page" to page.toString(), "limit" to "30"))
        val entries = Wire.files(body)
        val total = body.optJSONObject("meta")?.optInt("total", 0) ?: 0
        return Page(entries, page * 30 < total)
    }

    suspend fun groupFiles(group: String, search: String, type: String, page: Int, picker: Boolean = false): Page<Attachment> {
        val query = mutableMapOf("page" to page.toString(), "limit" to "30")
        if (search.isNotBlank()) query["search"] = search.trim()
        if (type.isNotBlank()) query["type"] = type
        if (picker) query["picker"] = "true"
        val body = connection.api("g", group, "files", query = query)
        val entries = Wire.files(body)
        val total = body.optJSONObject("meta")?.optInt("total", 0) ?: 0
        return Page(entries, page * 30 < total, total)
    }

    suspend fun renameFile(group: String, id: String, title: String) {
        val attributes = connection.api("g", group, "files", id).attributes()
        connection.api("g", group, "files", id, method = "PUT",
            body = obj("data" to resource("files", obj(
                "title" to title.trim(), "description" to attributes.text("description"),
                "tags" to (attributes.optJSONArray("tags") ?: org.json.JSONArray()),
            ), id)))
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

    suspend fun trash(group: String, page: Int): Page<Item> {
        val result = connection.api("g", group, "trash", "commodities",
            query = mapOf("page" to page.toString(), "per_page" to "30"))
        val meta = result.optJSONObject("meta")
        return Page(result.rows().map { Wire.item(it) }, page < (meta?.optInt("total_pages") ?: 0))
    }

    suspend fun restore(group: String, item: String) {
        connection.api("g", group, "trash", "commodities", item, "restore", method = "POST")
    }

    suspend fun trashedFiles(group: String, page: Int): Page<Attachment> {
        val result = connection.api("g", group, "trash", "files",
            query = mapOf("page" to page.toString(), "per_page" to "30"))
        return Page(Wire.files(result), page < (result.optJSONObject("meta")?.optInt("total_pages") ?: 0))
    }

    suspend fun restoreFile(group: String, file: String) {
        connection.api("g", group, "trash", "files", file, "restore", method = "POST")
    }

    suspend fun update(group: String, id: String, baseRevision: Long?, fields: ItemFields): Item {
        val current = connection.api("g", group, "commodities", id).resource().attributes()
        if (baseRevision != null && current.optLong("revision") != baseRevision) throw AppError(Failure.Conflict)
        val attrs = Wire.editAttributes(current, fields)
        if (baseRevision != null) attrs.put("revision", baseRevision)
        return Wire.item(connection.api("g", group, "commodities", id, method = "PUT",
            body = obj("data" to resource("commodities", attrs, id))).resource())
    }

    suspend fun createDraft(group: String, key: String, fields: ItemFields, type: String): Draft = Wire.draft(
        connection.api("g", group, "drafts", method = "POST",
            body = obj("data" to resource("commodity_drafts", obj("client_key" to key,
                "values" to Wire.draftValues(fields, type))))),
    )

    suspend fun inbox(group: String, reason: String, page: Int): Page<InboxEntry> {
        val query = mutableMapOf("page" to page.toString(), "per_page" to "30")
        if (reason.isNotBlank()) query["reason"] = reason
        val response = connection.api("g", group, "inbox", query = query)
        val total = response.optJSONObject("meta")?.optInt("entries") ?: 0
        return Page(response.rows().map(Wire::inboxEntry), page * 30 < total, total)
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

    suspend fun startBatch(group: String, fileId: String, key: String): String {
        val source = obj("file_ids" to JSONArray(listOf(fileId)))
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

    suspend fun attach(group: String, file: String, item: String, image: Boolean, draft: Boolean = false) {
        connection.api("g", group, "files", file, "links", method = "POST",
            body = obj("data" to resource("file-links", obj("entity_type" to if (draft) "draft" else "commodity", "entity_id" to item,
                "meta" to if (image) "images" else "documents"))))
    }

    suspend fun deleteAccount(password: String) {
        connection.api("auth", "me", method = "DELETE", body = obj("password" to password))
    }
}
