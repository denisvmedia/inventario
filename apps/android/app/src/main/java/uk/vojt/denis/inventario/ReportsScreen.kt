package uk.vojt.denis.inventario

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File

internal data class ReportType(val type: ItemType, val count: Int)
internal data class InventoryReport(
    val types: List<ReportType>, val value: String, val valued: Int, val unknown: Int,
    val warranted: Int, val expiring: Int, val expired: Int,
    val places: List<PlaceValue> = emptyList(), val areas: List<PlaceValue> = emptyList(),
)

/** The recorded value of a location or an area. */
internal data class PlaceValue(val id: String, val name: String, val value: java.math.BigDecimal, val items: Int)

@Composable
internal fun ReportsScreen(
    group: Group, api: InventoryApi, back: () -> Unit, openInsurance: () -> Unit, show: (CatalogQuery) -> Unit,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var report by remember(api) { mutableStateOf<InventoryReport?>(null) }
    var error by remember { mutableStateOf<Failure?>(null) }
    var retry by remember { mutableIntStateOf(0) }
    var byArea by rememberSaveable { mutableStateOf(false) }
    var exporting by remember { mutableStateOf(false) }
    var exported by remember { mutableStateOf(false) }
    var exportError by remember { mutableStateOf<Failure?>(null) }
    var preparedPath by rememberSaveable { mutableStateOf("") }
    LaunchedEffect(api, retry) {
        error = null
        attempt({ error = it }) { report = api.report(group.slug) }
    }
    val destination = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("text/csv")) { uri ->
        val source = preparedPath.takeIf(String::isNotBlank)?.let(::File)
        preparedPath = ""
        if (uri == null) {
            source?.delete()
        } else if (source != null) {
            exporting = true
            scope.launch {
                try {
                    attempt({ exportError = it }) {
                        withContext(Dispatchers.IO) {
                            try {
                                if (!source.isFile) throw AppError(Failure.Storage)
                                val sink = context.contentResolver.openOutputStream(uri) ?: throw AppError(Failure.Storage)
                                sink.use { output -> source.inputStream().use { it.copyTo(output) } }
                            } catch (_: java.io.IOException) {
                                throw AppError(Failure.Storage)
                            } finally { source.delete() }
                        }
                        exported = true
                    }
                } finally { exporting = false }
            }
        } else {
            exportError = Failure.Storage
        }
    }
    fun prepareExport() {
        exporting = true
        exported = false
        exportError = null
        scope.launch {
            var staged: File? = null
            var pickerLaunched = false
            try {
                attempt({ exportError = it }) {
                    withContext(Dispatchers.IO) {
                        val places = api.locations(group.slug)
                        val areas = api.areas(group.slug)
                        staged = File.createTempFile("inventory-report-", ".csv", context.cacheDir)
                        writeInventoryCsv(requireNotNull(staged), group, api, places, areas)
                    }
                    preparedPath = requireNotNull(staged).path
                    destination.launch("inventario-insurance-inventory.csv")
                    pickerLaunched = true
                }
            } finally {
                if (!pickerLaunched) {
                    staged?.delete()
                    preparedPath = ""
                }
                exporting = false
            }
        }
    }
    val data = report
    val colors = MaterialTheme.colorScheme
    AppScreen(title = { ScreenTitle(stringResource(R.string.reports)) }, back = back) { padding ->
        LazyColumn(Modifier.fillMaxSize(), contentPadding = padding) {
            item {
                FailureRow(error, { retry++ })
                if (data == null && error == null) SkeletonRows(6)
            }
            if (data != null) {
                item {
                    Column(Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text(stringResource(R.string.recorded_inventory_value), color = colors.onSurfaceVariant)
                        Text(if (data.valued == 0) stringResource(R.string.unknown_value) else money(data.value, group.currency),
                            style = MaterialTheme.typography.displaySmall)
                        Text(stringResource(R.string.report_value_coverage, data.valued, data.unknown),
                            style = MaterialTheme.typography.bodyMedium, color = colors.onSurfaceVariant)
                    }
                    SectionTitle(stringResource(R.string.report_warranty))
                    val warranties = listOf(WarrantyState.Active to data.warranted, WarrantyState.Expiring to data.expiring,
                        WarrantyState.Expired to data.expired)
                    if (LocalDensity.current.largeText) warranties.forEach { (state, count) ->
                        ListItem(
                            headlineContent = { Text(stringResource(state.label)) },
                            trailingContent = { Text(count.toString(), style = MaterialTheme.typography.titleMedium) },
                            modifier = Modifier.clickable { show(CatalogQuery(warranty = state.code)) },
                        )
                    } else Row(Modifier.padding(horizontal = 16.dp).height(IntrinsicSize.Max), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        warranties.forEach { (state, count) ->
                            Surface({ show(CatalogQuery(warranty = state.code)) }, Modifier.weight(1f).fillMaxHeight(), shape = MaterialTheme.shapes.medium, color = colors.surfaceContainer) {
                                Column(Modifier.padding(12.dp)) {
                                    Text(count.toString(), style = MaterialTheme.typography.headlineSmall)
                                    Text(stringResource(state.label), style = MaterialTheme.typography.bodySmall, color = colors.onSurfaceVariant)
                                }
                            }
                        }
                    }
                    Column(Modifier.padding(top = 16.dp)) {
                        LinkRow(Glyph.Print, stringResource(R.string.web_insurance), stringResource(R.string.insurance_hint), openInsurance)
                        LinkRow(Glyph.Document, stringResource(R.string.export_insurance_inventory), stringResource(R.string.export_csv_hint)) {
                            if (!exporting && preparedPath.isBlank()) prepareExport()
                        }
                        if (exporting) LinearProgressIndicator(Modifier.fillMaxWidth().padding(horizontal = 16.dp))
                        Box(Modifier.padding(horizontal = 16.dp)) {
                            ErrorText(exportError)
                            if (exported) Text(stringResource(R.string.report_exported))
                        }
                    }
                }
                val parts = if (byArea) data.areas else data.places
                if (data.places.isNotEmpty()) item(key = "value-title") {
                    SectionTitle(stringResource(R.string.report_value_by_place))
                    SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp)) {
                        listOf(false to R.string.backup_places, true to R.string.areas).forEachIndexed { index, (areas, label) ->
                            SegmentedButton(byArea == areas, { byArea = areas }, SegmentedButtonDefaults.itemShape(index, 2)) { Text(stringResource(label)) }
                        }
                    }
                }
                val most = parts.maxOfOrNull { it.value.toFloat() }?.coerceAtLeast(1f) ?: 1f
                items(parts, key = { "value-${it.id}" }) { part ->
                    ListItem(
                        headlineContent = {
                            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                                Text(part.name, Modifier.weight(1f))
                                Text(money(part.value.toPlainString(), group.currency), style = MaterialTheme.typography.titleSmall)
                            }
                        },
                        leadingContent = { GlyphTile(if (byArea) Glyph.Rooms else Glyph.Place) },
                        supportingContent = {
                            LinearProgressIndicator({ part.value.toFloat() / most }, Modifier.fillMaxWidth().padding(top = 6.dp), drawStopIndicator = {})
                        },
                        modifier = Modifier.clickable { show(if (byArea) CatalogQuery(area = part.id) else CatalogQuery(place = part.id)) },
                    )
                }
                item(key = "types-title") { SectionTitle(stringResource(R.string.report_counts_by_type)) }
                val total = data.types.sumOf(ReportType::count).coerceAtLeast(1)
                items(data.types.filter { it.count > 0 }, key = { it.type.slug }) { entry ->
                    ListItem(
                        headlineContent = {
                            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                                Text(itemTypeLabel(entry.type), Modifier.weight(1f))
                                Text(entry.count.toString(), style = MaterialTheme.typography.titleSmall)
                            }
                        },
                        leadingContent = { GlyphTile(itemGlyph(entry.type.slug)) },
                        supportingContent = {
                            LinearProgressIndicator({ entry.count / total.toFloat() }, Modifier.fillMaxWidth().padding(top = 6.dp),
                                drawStopIndicator = {})
                        },
                        modifier = Modifier.clickable { show(CatalogQuery(type = entry.type.slug, active = false)) },
                    )
                }
            }
        }
    }
}

internal val csvColumns = listOf("asset_id", "item", "serial_number", "area", "quantity", "current_price", "group_currency", "purchase_price",
    "purchase_currency")

/** The line of [item], which is kept in [area], in the order of [csvColumns]. */
internal fun csvRow(item: Item, area: String, currency: String): String =
    listOf(item.asset, item.name, item.serial, area, item.count.toString(), item.currentPrice, currency, item.purchasePrice,
        item.purchaseCurrency).joinToString(",", transform = ::csvCell)

internal suspend fun writeInventoryCsv(
    file: File, group: Group, api: InventoryApi, places: List<Place>, areas: List<Area>,
) {
    val placeNames = places.associate { it.id to it.name }
    val areaNames = areas.associate { area ->
        area.id to listOfNotNull(placeNames[area.locationId], area.name).joinToString(" / ")
    }
    file.bufferedWriter().use { writer ->
        writer.appendLine(csvColumns.joinToString(","))
        var page = 1
        var result = api.items(group.slug, page = page, includeInactive = false)
        val total = result.total
        val selection = result.selectionDigest
        val seen = mutableSetOf<String>()
        while (true) {
            if (result.total != total || result.selectionDigest != selection) throw AppError(Failure.ExportChanged)
            result.entries.forEach { item ->
                if (!seen.add(item.id)) throw AppError(Failure.ExportChanged)
                writer.appendLine(csvRow(item, areaNames[item.areaId].orEmpty(), group.currency))
            }
            if (!result.hasMore) break
            result = api.items(group.slug, page = ++page, includeInactive = false)
        }
        if (total != null && seen.size != total) throw AppError(Failure.ExportChanged)
    }
}

/** A cell in quotes. A spreadsheet takes a text that starts like a formula for one, so an apostrophe comes before it. */
internal fun csvCell(value: String): String {
    val lead = value.trimStart().firstOrNull()
    val safe = if (lead != null && lead in "=+-@") "'$value" else value
    return "\"" + safe.replace("\"", "\"\"") + "\""
}
