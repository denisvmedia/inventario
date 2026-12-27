package uk.vojt.denis.inventario

import org.json.JSONArray
import org.json.JSONObject

/** A record as the server sent it. Screens read the fields they show by name. */
internal class Record(val id: String, val values: JSONObject) {
    private val content by lazy { values.toString() }

    fun text(key: String) = values.text(key)
    fun int(key: String) = values.optInt(key)
    fun flag(key: String) = values.optBoolean(key)
    fun list(key: String): List<String> = values.strings(key)

    override fun equals(other: Any?) = other is Record && other.id == id && other.content == content
    override fun hashCode() = content.hashCode()

    companion object {
        /** Lists come with the fields under "attributes" or directly in the row. */
        fun of(row: JSONObject): Record {
            val values = JSONObject((row.optJSONObject("attributes") ?: row).toString())
            row.optJSONObject("meta")?.let { values.put("meta", it) }
            return Record(row.text("id").ifBlank { values.text("id") }, values)
        }
    }
}

internal fun JSONObject.strings(key: String): List<String> =
    optJSONArray(key)?.let { list -> List(list.length(), list::optString) }.orEmpty()

internal fun Iterable<String>.toJson() = JSONArray(toList())

internal suspend fun InventoryApi.records(vararg path: String, query: Map<String, String> = emptyMap()): List<Record> =
    call(*path, query = query).rows().map(Record::of)

internal suspend fun InventoryApi.record(vararg path: String): Record = Record.of(call(*path).resource())

internal suspend fun InventoryApi.recordPage(
    vararg path: String, page: Int, count: String, query: Map<String, String> = emptyMap(),
): Page<Record> {
    val body = call(*path, query = query + mapOf("page" to page.toString(), "per_page" to "$RECORD_PAGE"))
    val rows = body.rows().map(Record::of)
    val total = body.optJSONObject("meta")?.let { meta -> meta.optInt("total", meta.optInt(count, rows.size)) } ?: rows.size
    return Page(rows, page * RECORD_PAGE < total, total)
}

/** Creates the record, or changes it when [id] is given. The path is the one of the list. */
internal suspend fun InventoryApi.saveRecord(type: String, id: String?, fields: JSONObject, vararg path: String): JSONObject {
    val body = obj("data" to resource(type, fields, id))
    return if (id == null) call(*path, method = "POST", body = body) else call(*path, id, method = "PATCH", body = body)
}

internal suspend fun InventoryApi.act(type: String, fields: JSONObject, vararg path: String): JSONObject =
    call(*path, method = "POST", body = obj("data" to resource(type, fields)))

internal suspend fun InventoryApi.remove(vararg path: String, query: Map<String, String> = emptyMap(), body: JSONObject? = null) {
    call(*path, method = "DELETE", query = query, body = body)
}

/** Ends or removes something. Somebody else can have done it already, and then there is nothing left to do. */
internal suspend fun unlessGone(work: suspend () -> Unit) {
    try { work() } catch (error: AppError) { if (error.failure != Failure.Missing) throw error }
}

/** What a change of several records at once did. */
internal data class BulkResult(val changed: List<String>, val failed: List<Pair<String, String>>)

internal suspend fun InventoryApi.bulk(type: String, ids: Collection<String>, fields: JSONObject, vararg path: String): BulkResult {
    val changed = mutableListOf<String>()
    val failed = mutableListOf<Pair<String, String>>()
    ids.chunked(BULK_PART).forEach { part ->
        val answer = act(type, JSONObject(fields.toString()).put("ids", part.toJson()), *path).resource().attributes()
        changed += answer.strings("succeeded")
        failed += answer.optJSONArray("failed")?.objects().orEmpty().map { it.text("name").ifBlank { it.text("id") } to it.text("code") }
    }
    return BulkResult(changed, failed)
}
