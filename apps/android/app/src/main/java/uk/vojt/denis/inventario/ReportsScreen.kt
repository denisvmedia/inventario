package uk.vojt.denis.inventario

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.text.NumberFormat
import java.util.Currency

internal data class ReportType(val type: ItemType, val count: Int)
internal data class InventoryReport(
    val types: List<ReportType>, val value: String, val valued: Int, val unknown: Int,
    val warranted: Int, val expiring: Int, val expired: Int,
)

@Composable
internal fun ReportsScreen(group: Group, api: InventoryApi) {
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
    if (data == null && error == null) {
        Loading()
        return
    }
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
        LazyColumn(
            Modifier.widthIn(max = 780.dp).fillMaxSize(), contentPadding = PaddingValues(20.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            item {
                ErrorText(error)
                if (error != null && data == null) TextButton(onClick = { retry++ }) {
                    Text(stringResource(R.string.retry))
                }
            }
            if (data != null) {
                item {
                    Surface(shape = MaterialTheme.shapes.extraLarge, color = MaterialTheme.colorScheme.secondaryContainer) {
                        Column(Modifier.fillMaxWidth().padding(20.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            Text(stringResource(R.string.recorded_inventory_value), style = MaterialTheme.typography.titleMedium)
                            val value = data.value.toBigDecimalOrNull()
                            val displayed = if (data.valued == 0 || value == null) stringResource(R.string.unknown_value)
                            else runCatching {
                                NumberFormat.getCurrencyInstance().apply { currency = Currency.getInstance(group.currency) }.format(value)
                            }.getOrElse { "${data.value} ${group.currency}" }
                            Text(displayed, style = MaterialTheme.typography.headlineLarge)
                            Text(stringResource(R.string.report_value_coverage, data.valued, data.unknown))
                        }
                    }
                }
                item {
                    Text(stringResource(R.string.report_warranty), style = MaterialTheme.typography.titleLarge)
                    Text(stringResource(R.string.report_warranty_counts, data.warranted, data.expiring, data.expired),
                        style = MaterialTheme.typography.bodyMedium)
                }
                item {
                    Text(stringResource(R.string.report_counts_by_type), style = MaterialTheme.typography.titleLarge)
                    Text(stringResource(R.string.report_item_total, data.types.sumOf(ReportType::count)),
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                items(data.types, key = { it.type.slug }) { entry ->
                    Surface(shape = MaterialTheme.shapes.large, color = MaterialTheme.colorScheme.surface) {
                        Row(Modifier.fillMaxWidth().padding(12.dp), horizontalArrangement = Arrangement.spacedBy(12.dp),
                            verticalAlignment = Alignment.CenterVertically) {
                            GlyphTile(itemGlyph(entry.type.slug))
                            Text(itemTypeLabel(entry.type), Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
                            Text(entry.count.toString())
                        }
                    }
                }
                item {
                    Button(enabled = !exporting && preparedPath.isBlank(), onClick = ::prepareExport) {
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
