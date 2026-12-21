package com.github.denisvmedia.inventario

import org.json.JSONObject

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
    ): Page<Item> {
        val query = mutableMapOf("page" to page.toString(), "per_page" to "30")
        if (search.isNotBlank()) query["q"] = search.trim()
        if (area.isNotBlank()) query["area_id"] = area
        if (unassigned) query["unassigned"] = "true"
        val body = connection.api("g", group, "commodities", query = query)
        val meta = body.optJSONObject("meta")
        val covers = meta?.optJSONObject("covers")
        val items = body.rows().map { row -> Wire.item(row, covers?.optJSONObject(row.getString("id"))) }
        return Page(items, page < (meta?.optInt("total_pages") ?: 0),
            meta?.optInt("commodities", -1)?.takeIf { it >= 0 })
    }

    suspend fun locations(group: String): List<Place> =
        pages(group, "locations", "locations").map(Wire::place)

    suspend fun areas(group: String): List<Area> =
        pages(group, "areas", "areas").map(Wire::area)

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

    suspend fun item(group: String, id: String): Item {
        val body = connection.api("g", group, "commodities", id)
        return Wire.item(body.resource(), body.optJSONObject("meta")?.optJSONObject("cover"))
    }

    suspend fun files(group: String, item: String, page: Int): Page<Attachment> {
        val body = connection.api("g", group, "files",
            query = mapOf("linked_entity_type" to "commodity", "linked_entity_id" to item,
                "page" to page.toString(), "limit" to "30"))
        val entries = body.rows().map(Wire::file)
        val total = body.optJSONObject("meta")?.optInt("total", 0) ?: 0
        return Page(entries, page * 30 < total)
    }

    suspend fun references(group: String, item: String) =
        connection.api("g", group, "document-references", query = mapOf("commodity_id" to item)).rows().map(Wire::reference)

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

    suspend fun promote(group: Group, draft: Draft, key: String, fields: ItemFields, type: String): Item =
        Wire.item(connection.api("g", group.slug, "drafts", draft.id, "promote", method = "POST",
            body = obj("data" to resource("commodities", Wire.newAttributes(fields, group.currency, type)),
                "meta" to obj("revision" to draft.revision, "promotion_key" to key))).resource())

    suspend fun attach(group: String, file: String, item: String, image: Boolean) {
        connection.api("g", group, "files", file, "links", method = "POST",
            body = obj("data" to resource("file-links", obj("entity_type" to "commodity", "entity_id" to item,
                "meta" to if (image) "images" else "documents"))))
    }

    suspend fun deleteAccount(password: String) {
        connection.api("auth", "me", method = "DELETE", body = obj("password" to password))
    }
}
