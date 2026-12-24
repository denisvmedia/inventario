package uk.vojt.denis.inventario

import org.json.JSONArray
import org.json.JSONObject

internal fun obj(vararg pairs: Pair<String, Any?>): JSONObject = JSONObject().apply {
    pairs.forEach { (key, value) -> put(key, value ?: JSONObject.NULL) }
}

internal fun JSONObject.text(key: String) = if (isNull(key)) "" else optString(key)
internal fun JSONArray.objects() = List(length(), ::getJSONObject)
// The server encodes an empty list of loans or service records as null.
internal fun JSONObject.rows() = if (has("data") && isNull("data")) emptyList() else getJSONArray("data").objects()
internal fun JSONObject.resource() = getJSONObject("data")
internal fun JSONObject.attributes() = getJSONObject("attributes")
internal fun resource(type: String, attributes: JSONObject, id: String? = null) =
    obj("type" to type, "attributes" to attributes).apply { if (id != null) put("id", id) }

/** [role] is what an operator of the server may do. Other accounts have none here. */
internal data class Account(val id: String, val name: String, val email: String, val role: String = "")
internal data class Group(
    val id: String, val slug: String, val name: String, val currency: String, val role: String, val description: String = "",
    val hidden: List<String> = emptyList(), val migrating: Boolean = false, val icon: String = "",
) {
    val title get() = listOf(icon, name).filter(String::isNotBlank).joinToString(" ")
    val canWrite get() = role in setOf("user", "admin", "owner")
    val canManagePlaces get() = role == "admin" || role == "owner"
    /** Deletes the inventory and makes other owners. */
    val isOwner get() = role == "owner"

    /** Whether the row of a member with the role [theirs] opens for a change. A member's [own] row does not. */
    fun canChangeMember(theirs: String, own: Boolean) = canManagePlaces && !own && (theirs != "owner" || isOwner)
}
internal data class Place(val id: String, val name: String, val address: String, val icon: String = "", val description: String = "")
internal data class Area(val id: String, val locationId: String, val name: String, val icon: String = "")
internal data class ItemType(val slug: String, val name: String, val icon: String = "", val id: String = "")
internal enum class CoverSize(val targetPixels: Int) { Row(180), Tile(360), Detail(680) }
internal data class ItemCover(val fileId: String, val small: String, val medium: String, val large: String) {
    fun preview(size: CoverSize): String = when (size) {
        CoverSize.Row -> small.ifBlank { medium }.ifBlank { large }
        CoverSize.Tile -> medium.ifBlank { large }.ifBlank { small }
        CoverSize.Detail -> large.ifBlank { medium }.ifBlank { small }
    }
}
internal data class Item(
    val id: String, val name: String, val brand: String, val model: String, val serial: String, val comments: String,
    val areaId: String?, val type: String, val status: String, val count: Int, val asset: String, val revision: Long?,
    val cover: ItemCover? = null,
    val statusDate: String = "", val statusNote: String = "", val salePrice: String = "", val draft: Boolean = false,
    val currentPrice: String = "", val purchasePrice: String = "", val purchaseCurrency: String = "",
    val warrantyExpiresAt: String = "", val purchaseDate: String = "", val tags: List<String> = emptyList(),
    val warrantyNotes: String = "", val sellerId: String = "", val shortName: String = "",
    val extraSerials: List<String> = emptyList(), val partNumbers: List<String> = emptyList(), val urls: List<String> = emptyList(),
    val customFields: JSONObject = JSONObject(), val convertedPrice: String = "",
) {
    /** What the item cost in the currency of its inventory, `null` when that is unknown. Unknown is not zero. */
    fun cost(currency: String) = (if (purchaseCurrency.equals(currency, ignoreCase = true)) purchasePrice else convertedPrice).toBigDecimalOrNull()

    /** Its current value, else what it cost: the rule of the server's totals (`models.Commodity.Value`). */
    fun worth(currency: String) = currentPrice.toBigDecimalOrNull() ?: cost(currency)
}
internal data class Page<T>(
    val entries: List<T>, val hasMore: Boolean, val total: Int? = null, val selectionDigest: String? = null,
)
internal data class AttachmentLink(val id: String, val entityType: String, val entityId: String, val bucket: String, val name: String = "")
internal data class AttachmentUrls(val original: String, val preview: String, val large: String = "") {
    fun address(thumbnail: Boolean, wide: Boolean = false): String = when {
        !thumbnail -> original
        wide -> large.ifBlank { preview }
        else -> preview
    }
}
internal data class Attachment(
    val id: String, val title: String, val mime: String, val category: String,
    val links: List<AttachmentLink> = emptyList(),
    val urls: AttachmentUrls? = null,
) {
    val isPhoto get() = mime.startsWith("image/")
    /** A photo of the thing itself. A photo of a receipt or a manual is a document. */
    val isPicture get() = isPhoto && category != "documents"
    val isPdf get() = mime == "application/pdf"
    val isText get() = mime.startsWith("text/") || mime == "application/json"
    /** The server attaches no backup to an item and keeps none in Trash. */
    val isBackup get() = links.any { it.entityType == "export" }
    /** The items, areas and locations it is attached to. */
    val owners get() = links.filter { it.entityType in setOf("commodity", "area", "location") && it.name.isNotBlank() }
}
internal data class Reference(val id: String, val title: String, val url: String)
internal data class Draft(val id: String, val revision: Long, val values: JSONObject = JSONObject())
internal data class InboxEntry(val id: String, val kind: String, val title: String, val type: String)

/** Prices are plain decimal strings; a blank value clears the field on the server. */
internal data class PurchaseFields(
    val price: String, val currency: String, val value: String, val date: String, val warranty: String,
    val keepConversion: Boolean = false,
)

/** One product the photo recognition found, as field name to suggested value. */
internal data class ScannedProduct(val values: JSONObject) {
    val name get() = values.text("name")
}

/** Fields the full form writes. Lists replace the stored ones; a custom field that is null is cleared. */
internal data class MoreFields(
    val shortName: String, val tags: List<String>, val seller: String, val warrantyNotes: String, val serials: List<String>,
    val partNumbers: List<String>, val urls: List<String>, val custom: JSONObject,
)

internal data class ItemFields(
    val name: String, val brand: String, val model: String, val serial: String, val comments: String, val areaId: String?,
    val type: String? = null, val count: Int? = null, val purchase: PurchaseFields? = null, val more: MoreFields? = null,
) {
    fun applyTo(target: JSONObject): JSONObject = target.apply {
        put("name", name.trim())
        if (text("short_name").isBlank()) put("short_name", name.trim().takeRunes(40))
        put("brand", brand.trim())
        put("model", model.trim())
        put("serial_number", serial.trim())
        put("comments", comments.trim())
        put("area_id", areaId ?: JSONObject.NULL)
        type?.let { put("type", it) }
        count?.let { put("count", it) }
        purchase?.let {
            fun optional(key: String, value: String) = put(key, value.trim().ifBlank { null } ?: JSONObject.NULL)
            optional("original_price", it.price)
            if (it.currency.isNotBlank()) put("original_price_currency", it.currency.trim())
            if (!it.keepConversion) put("converted_original_price", JSONObject.NULL)
            optional("current_price", it.value)
            optional("purchase_date", it.date)
            // The server tracks a warranty only for a single unit.
            optional("warranty_expires_at", if ((count ?: 1) > 1) "" else it.warranty)
        }
        more?.let {
            put("short_name", it.shortName.ifBlank { name.trim().takeRunes(40) })
            put("tags", it.tags.toJson())
            put("seller_id", it.seller.ifBlank { null } ?: JSONObject.NULL)
            put("warranty_notes", it.warrantyNotes)
            put("extra_serial_numbers", it.serials.toJson())
            put("part_numbers", it.partNumbers.toJson())
            put("urls", it.urls.toJson())
            put("custom_fields", it.custom)
        }
    }
}

internal fun String.takeRunes(limit: Int): String =
    substring(0, offsetByCodePoints(0, minOf(limit, codePointCount(0, length))))

internal object Wire {
    fun account(data: JSONObject) = Account(
        data.getString("id"), data.text("name"), data.text("email"), data.text("role"),
    )

    fun group(row: JSONObject) = row.attributes().let {
        Group(row.getString("id"), it.getString("slug"), it.getString("name"),
            it.text("group_currency"), it.text("current_user_role"), it.text("description"), it.strings("hidden_sections"),
            it.text("currency_migration_id").isNotBlank(), it.text("icon"))
    }

    /** The form of the server's answer, to keep an inventory between two starts. */
    fun stored(group: Group): String = JSONObject().put("id", group.id).put("attributes", JSONObject()
        .put("slug", group.slug).put("name", group.name).put("group_currency", group.currency)
        .put("current_user_role", group.role).put("icon", group.icon).put("description", group.description)
        .put("hidden_sections", JSONArray(group.hidden)).put("currency_migration_id", if (group.migrating) "running" else "")).toString()

    fun place(row: JSONObject) = row.attributes().let {
        Place(row.getString("id"), it.getString("name"), it.text("address"), it.text("icon"), it.text("description"))
    }

    fun area(row: JSONObject) = row.attributes().let {
        Area(row.getString("id"), it.getString("location_id"), it.getString("name"), it.text("icon"))
    }

    fun itemType(row: JSONObject): ItemType = row.attributes().let {
        ItemType(it.getString("slug"), it.text("name"), it.text("icon"), row.text("id"))
    }

    fun item(row: JSONObject, cover: JSONObject? = null) = row.attributes().let {
        Item(row.getString("id"), it.getString("name"), it.text("brand"), it.text("model"),
            it.text("serial_number"), it.text("comments"), it.text("area_id").ifBlank { null },
            it.text("type"), it.text("status"), it.optInt("count", 1),
            it.optInt("asset_number").takeIf { n -> n > 0 }?.let { n -> "A-${n.toString().padStart(4, '0')}" }.orEmpty(),
            it.optLong("revision").takeIf { revision -> revision > 0 }, itemCover(cover),
            it.text("status_date"), it.text("status_note"), it.text("sale_price"), it.optBoolean("draft"),
            it.text("current_price"), it.text("original_price"), it.text("original_price_currency"),
            it.text("warranty_expires_at"), it.text("purchase_date"),
            it.strings("tags").filter(String::isNotBlank), it.text("warranty_notes"), it.text("seller_id"), it.text("short_name"),
            it.strings("extra_serial_numbers"), it.strings("part_numbers"), webAddresses(it), it.optJSONObject("custom_fields") ?: JSONObject(),
            it.text("converted_original_price"))
    }

    /** The server keeps the addresses as text, one per line, and accepts them as a list. */
    fun webAddresses(values: JSONObject): List<String> =
        (if (values.optJSONArray("urls") != null) values.strings("urls") else values.text("urls").lines()).filter(String::isNotBlank)

    fun scannedProducts(body: JSONObject): List<ScannedProduct> {
        val attributes = body.resource().attributes()
        val several = attributes.optJSONArray("items")?.objects().orEmpty().mapNotNull { it.optJSONObject("fields") }
        return several.ifEmpty { listOfNotNull(attributes.optJSONObject("fields")) }.map { fields ->
            ScannedProduct(JSONObject().apply {
                fields.keys().forEach { key ->
                    val value = fields.optJSONObject(key)?.opt("value")
                    if (value != null && value != JSONObject.NULL) put(key, value)
                }
            })
        }.filter { it.values.length() > 0 }
    }

    fun itemCover(data: JSONObject?): ItemCover? {
        val file = data?.text("file_id")?.takeIf(String::isNotBlank) ?: return null
        val sizes = data.optJSONObject("thumbnails") ?: return null
        return ItemCover(file, sizes.text("small"), sizes.text("medium"), sizes.text("large"))
            .takeIf { it.preview(CoverSize.Row).isNotBlank() }
    }

    fun file(row: JSONObject, urls: JSONObject? = null) = (row.optJSONObject("attributes") ?: row).let {
        val links = it.optJSONArray("links")?.objects().orEmpty().map { link ->
            AttachmentLink(link.getString("id"), link.text("entity_type"), link.text("entity_id"), link.text("meta"), link.text("entity_name"))
        }
        Attachment(row.getString("id"), it.text("title").ifBlank { it.text("path") }, it.text("mime_type"),
            it.text("category"), links, urls?.let(::attachmentUrls))
    }

    fun files(body: JSONObject): List<Attachment> {
        val links = body.optJSONObject("meta")?.optJSONObject("signed_urls")
        return body.rows().map { file(it, links?.optJSONObject(it.getString("id"))) }
    }

    fun attachmentUrls(data: JSONObject): AttachmentUrls {
        val sizes = data.optJSONObject("thumbnails")
        return AttachmentUrls(data.text("url"),
            sizes?.let { it.text("medium").ifBlank { it.text("small") } }.orEmpty(), sizes?.text("large").orEmpty())
    }

    fun reference(row: JSONObject) = row.attributes().let {
        Reference(row.getString("id"), it.text("title"), it.getString("url"))
    }

    fun draft(body: JSONObject) = body.resource().let {
        val attributes = it.attributes()
        Draft(it.getString("id"), attributes.getLong("revision"), attributes.optJSONObject("values") ?: JSONObject())
    }

    fun inboxEntry(row: JSONObject) =
        InboxEntry(row.getString("id"), row.getString("kind"), row.text("title"), row.text("item_type"))

    val writableItemFields = setOf(
        "short_name", "type", "status", "count", "purchase_date", "original_price", "original_price_currency",
        "converted_original_price", "current_price", "sale_price", "status_date", "status_note", "warranty_expires_at",
        "warranty_notes", "seller_id", "tags", "urls", "extra_serial_numbers", "part_numbers", "custom_fields", "draft",
        "cover_file_id",
    )

    fun editAttributes(current: JSONObject, fields: ItemFields): JSONObject = fields.applyTo(JSONObject().apply {
        writableItemFields.filter(current::has).forEach { put(it, current.get(it)) }
    })

    fun draftValues(fields: ItemFields, type: String, existing: JSONObject = JSONObject()): JSONObject =
        fields.applyTo(JSONObject(existing.toString()).put("type", type)).apply {
        optJSONObject("custom_fields")?.let { own -> own.keys().asSequence().toList().filter(own::isNull).forEach(own::remove) }
        keys().asSequence().toList().filter(::isNull).forEach(::remove)
    }

    fun newAttributes(fields: ItemFields, currency: String, type: String, draftValues: JSONObject = JSONObject()): JSONObject =
        fields.applyTo(obj("type" to type, "status" to "in_use", "count" to 1, "original_price_currency" to currency).apply {
            // The web form saves an empty text for each field that was left empty.
            writableItemFields.filter { it != "draft" && draftValues.text(it).isNotBlank() }.forEach { put(it, draftValues.get(it)) }
        })
}
