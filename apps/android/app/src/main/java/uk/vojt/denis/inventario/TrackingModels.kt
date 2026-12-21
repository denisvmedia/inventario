package uk.vojt.denis.inventario

import java.time.LocalDate
import java.time.ZoneOffset

internal enum class TrackingKind(val path: String, val webPath: String, val label: Int, val glyph: Glyph) {
    Loans("loans", "lent", R.string.lent_out, Glyph.Link),
    Service("services", "in-service", R.string.in_service, Glyph.Equipment),
    Warranties("warranties", "warranties", R.string.report_warranty, Glyph.Shield),
    Upcoming("upcoming", "upcoming", R.string.upcoming, Glyph.Tag),
}

internal enum class WarrantyState(val code: String, val label: Int, val warning: Boolean) {
    Active("active", R.string.warranty_active, false),
    Expiring("expiring", R.string.warranty_expiring, true),
    Expired("expired", R.string.warranty_expired, true),
}

internal fun warrantyState(item: Item): WarrantyState? {
    if (item.draft || item.status != ItemStatus.InUse.code) return null
    val expiry = runCatching { LocalDate.parse(item.warrantyExpiresAt) }.getOrNull() ?: return null
    val today = LocalDate.now(ZoneOffset.UTC)
    return when {
        expiry.isBefore(today) -> WarrantyState.Expired
        !expiry.isAfter(today.plusDays(60)) -> WarrantyState.Expiring
        else -> WarrantyState.Active
    }
}

internal data class ItemActivity(val onLoan: Boolean, val inService: Boolean)

internal data class TrackingEntry(
    val id: String, val itemId: String, val name: String, val type: String, val detail: String,
    val date: String, val label: Int, val glyph: Glyph, val warning: Boolean = false, val cover: ItemCover? = null,
)

internal fun overdue(date: String): Boolean =
    runCatching { LocalDate.parse(date).isBefore(LocalDate.now(ZoneOffset.UTC)) }.getOrDefault(false)
