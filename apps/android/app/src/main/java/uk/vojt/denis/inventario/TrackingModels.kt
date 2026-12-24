package uk.vojt.denis.inventario

import java.time.LocalDate
import java.time.ZoneOffset

/** The lists of the activity screen. [section] is the name under which an inventory can hide one. */
internal enum class TrackingKind(val path: String, val section: String, val label: Int, val glyph: Glyph, val care: CareKind?) {
    Upcoming("upcoming", "upcoming", R.string.upcoming, Glyph.Clock, CareKind.Reminder),
    Loans("loans", "loans", R.string.lent_out, Glyph.Lent, CareKind.Loan),
    Service("services", "loans", R.string.in_service, Glyph.Service, CareKind.Service),
    Maintenance("maintenance", "maintenance", R.string.web_maintenance, Glyph.Maintenance, CareKind.Maintenance),
    Warranties("warranties", "warranties", R.string.report_warranty, Glyph.Shield, null),
}

internal enum class WarrantyState(val code: String, val label: Int, val warning: Boolean) {
    Active("active", R.string.warranty_active, false),
    Expiring("expiring", R.string.warranty_expiring, true),
    Expired("expired", R.string.warranty_expired, true),
}

internal fun warrantyState(item: Item, today: LocalDate = LocalDate.now(ZoneOffset.UTC)): WarrantyState? {
    if (item.draft || item.status != ItemStatus.InUse.code) return null
    val expiry = runCatching { LocalDate.parse(item.warrantyExpiresAt) }.getOrNull() ?: return null
    return when {
        expiry.isBefore(today) -> WarrantyState.Expired
        !expiry.isAfter(today.plusDays(60)) -> WarrantyState.Expiring
        else -> WarrantyState.Active
    }
}

internal data class ItemActivity(val onLoan: Boolean, val inService: Boolean)

internal data class TrackingEntry(
    val id: String, val itemId: String, val name: String, val detail: String,
    val date: String, val label: Int, val glyph: Glyph, val warning: Boolean = false, val cover: ItemCover? = null,
    val record: CareRecord? = null,
)

internal fun overdue(date: String, today: LocalDate = LocalDate.now(ZoneOffset.UTC)): Boolean =
    runCatching { LocalDate.parse(date).isBefore(today) }.getOrDefault(false)
