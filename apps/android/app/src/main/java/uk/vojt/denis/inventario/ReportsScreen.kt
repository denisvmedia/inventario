package uk.vojt.denis.inventario

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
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
)

@Composable
internal fun ReportsScreen(group: Group, api: InventoryApi, back: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var report by remember(api) { mutableStateOf<InventoryReport?>(null) }
    var error by remember { mutableStateOf<Failure?>(null) }
    var retry by remember { mutableIntStateOf(0) }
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
                    Row(Modifier.padding(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        listOf(R.string.warranty_active to data.warranted, R.string.warranty_expiring to data.expiring,
                            R.string.warranty_expired to data.expired).forEach { (label, count) ->
                            Surface(Modifier.weight(1f), shape = MaterialTheme.shapes.medium, color = colors.surfaceContainer) {
                                Column(Modifier.padding(12.dp)) {
                                    Text(count.toString(), style = MaterialTheme.typography.headlineSmall)
                                    Text(stringResource(label), style = MaterialTheme.typography.bodySmall, color = colors.onSurfaceVariant)
                                }
                            }
                        }
                    }
                    SectionTitle(stringResource(R.string.report_counts_by_type))
                }
                val total = data.types.sumOf(ReportType::count).coerceAtLeast(1)
                items(data.types.filter { it.count > 0 }, key = { it.type.slug }) { entry ->
                    ListItem(
                        headlineContent = { Text(itemTypeLabel(entry.type)) }, leadingContent = { GlyphTile(itemGlyph(entry.type.slug)) },
                        supportingContent = {
                            LinearProgressIndicator({ entry.count / total.toFloat() }, Modifier.fillMaxWidth().padding(top = 6.dp),
                                drawStopIndicator = {})
                        },
                        trailingContent = { Text(entry.count.toString(), style = MaterialTheme.typography.titleMedium) },
                    )
                }
                item {
                    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        FilledTonalButton(enabled = !exporting && preparedPath.isBlank(), onClick = ::prepareExport, modifier = Modifier.fillMaxWidth()) {
                            Text(stringResource(R.string.export_insurance_inventory))
                        }
                        if (exporting) LinearProgressIndicator(Modifier.fillMaxWidth())
                        ErrorText(exportError)
                        if (exported) Text(stringResource(R.string.report_exported))
                    }
                }
            }
        }
    }
}

internal suspend fun writeInventoryCsv(
    file: File, group: Group, api: InventoryApi, places: List<Place>, areas: List<Area>,
) {
    val placeNames = places.associate { it.id to it.name }
    val areaNames = areas.associate { area ->
        area.id to listOfNotNull(placeNames[area.locationId], area.name).joinToString(" / ")
    }
    file.bufferedWriter().use { writer ->
        writer.appendLine("asset_id,item,serial_number,area,quantity,current_price,group_currency,purchase_price,purchase_currency")
        var page = 1
        var result = api.items(group.slug, page = page, includeInactive = false)
        val total = result.total
        val selection = result.selectionDigest
        val seen = mutableSetOf<String>()
        while (true) {
            if (result.total != total || result.selectionDigest != selection) throw AppError(Failure.ExportChanged)
            result.entries.forEach { item ->
                if (!seen.add(item.id)) throw AppError(Failure.ExportChanged)
                writer.appendLine(listOf(item.asset, item.name, item.serial, areaNames[item.areaId].orEmpty(),
                    item.count.toString(), item.currentPrice, group.currency, item.purchasePrice,
                    item.purchaseCurrency).joinToString(",", transform = ::csvCell))
            }
            if (!result.hasMore) break
            result = api.items(group.slug, page = ++page, includeInactive = false)
        }
        if (total != null && seen.size != total) throw AppError(Failure.ExportChanged)
    }
}

private fun csvCell(value: String): String {
    val lead = value.trimStart().firstOrNull()
    val safe = if (lead != null && lead in "=+-@") "'$value" else value
    return "\"" + safe.replace("\"", "\"\"") + "\""
}
