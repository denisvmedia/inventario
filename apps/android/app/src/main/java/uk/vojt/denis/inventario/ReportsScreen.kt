package uk.vojt.denis.inventario

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.*
import androidx.compose.runtime.*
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
internal fun ReportsScreen(group: Group, api: InventoryApi, places: List<Place>, areas: List<Area>) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var report by remember(api) { mutableStateOf<InventoryReport?>(null) }
    var error by remember { mutableStateOf<Failure?>(null) }
    var retry by remember { mutableIntStateOf(0) }
    var exporting by remember { mutableStateOf(false) }
    var exported by remember { mutableStateOf(false) }
    LaunchedEffect(api, retry) {
        error = null
        attempt({ error = it }) { report = api.report(group.slug) }
    }
    val destination = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("text/csv")) { uri ->
        if (uri != null) {
            exporting = true
            exported = false
            error = null
            scope.launch {
                try {
                    attempt({ error = it }) {
                        withContext(Dispatchers.IO) {
                            val areaNames = areas.associate { area ->
                                area.id to listOfNotNull(places.firstOrNull { it.id == area.locationId }?.name, area.name)
                                    .joinToString(" / ")
                            }
                            val staged = File.createTempFile("inventory-report-", ".csv", context.cacheDir)
                            try {
                                staged.bufferedWriter().use { writer ->
                                    writer.appendLine("asset_id,item,serial_number,area,quantity,current_price,group_currency,purchase_price,purchase_currency")
                                    var page = 1
                                    do {
                                        val result = api.items(group.slug, page = page++, includeInactive = false)
                                        result.entries.forEach { item ->
                                            writer.appendLine(listOf(item.asset, item.name, item.serial,
                                                areaNames[item.areaId].orEmpty(), item.count.toString(), item.currentPrice,
                                                group.currency, item.purchasePrice, item.purchaseCurrency).joinToString(",", transform = ::csvCell))
                                        }
                                    } while (result.hasMore)
                                }
                                val sink = context.contentResolver.openOutputStream(uri) ?: throw AppError(Failure.Storage)
                                sink.use { output -> staged.inputStream().use { it.copyTo(output) } }
                            } finally { staged.delete() }
                        }
                        exported = true
                    }
                } finally { exporting = false }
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
                    Button(enabled = !exporting, onClick = { destination.launch("inventario-insurance-inventory.csv") }) {
                        Text(stringResource(R.string.export_insurance_inventory))
                    }
                    if (exporting) LinearProgressIndicator(Modifier.fillMaxWidth())
                    if (exported) Text(stringResource(R.string.report_exported))
                }
            }
        }
    }
}

private fun csvCell(value: String): String {
    val lead = value.trimStart().firstOrNull()
    val safe = if (lead != null && lead in "=+-@") "'$value" else value
    return "\"" + safe.replace("\"", "\"\"") + "\""
}
