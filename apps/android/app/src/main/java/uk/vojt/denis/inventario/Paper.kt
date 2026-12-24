package uk.vojt.denis.inventario

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Typeface
import android.graphics.pdf.PdfDocument
import android.os.Bundle
import android.os.CancellationSignal
import android.os.ParcelFileDescriptor
import android.print.PageRange
import android.print.PrintAttributes
import android.print.PrintDocumentAdapter
import android.print.PrintDocumentInfo
import android.print.PrintManager
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import android.text.TextUtils
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.core.graphics.scale
import java.io.File
import java.io.FileOutputStream
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** One label: the code opens [link], the lines say what it is. */
internal data class PrintLabel(val title: String, val name: String, val detail: String, val link: String)

private const val MM = 72f / 25.4f

/** Label sheets in points. The two sheets match Avery L7160 (A4) and Avery 5160 (Letter). */
internal enum class LabelSheet(
    val label: Int, val page: Pair<Float, Float>, val size: Pair<Float, Float>, val columns: Int, val rows: Int,
    val margin: Pair<Float, Float>, val gap: Float, val padding: Float, val text: Triple<Float, Float, Float>,
) {
    Single(R.string.label_single, 63.5f * MM to 38.1f * MM, 63.5f * MM to 38.1f * MM, 1, 1, 0f to 0f, 0f, 3f * MM, Triple(13f, 8.5f, 7f)),
    A4(R.string.label_a4, 210f * MM to 297f * MM, 63.5f * MM to 38.1f * MM, 3, 7, 7.21f * MM to 15.15f * MM, 2.54f * MM, 3f * MM, Triple(13f, 8.5f, 7f)),
    Letter(R.string.label_letter, 612f to 792f, 189f to 72f, 3, 10, 13.5f to 36f, 9f, 5.8f, Triple(10f, 7f, 6f)),
}

private fun textPaint(size: Float, bold: Boolean = false, tint: Int = Color.BLACK) = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
    textSize = size
    color = tint
    typeface = if (bold) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
}

private fun lay(text: String, paint: TextPaint, width: Float, lines: Int = Int.MAX_VALUE): StaticLayout =
    StaticLayout.Builder.obtain(text, 0, text.length, paint, width.toInt().coerceAtLeast(1)).setMaxLines(lines)
        .setEllipsize(TextUtils.TruncateAt.END).setAlignment(Layout.Alignment.ALIGN_NORMAL).build()

private fun Canvas.put(layout: StaticLayout, x: Float, y: Float) {
    save()
    translate(x, y)
    layout.draw(this)
    restore()
}

/** A null is a place on the sheet that stays empty. */
internal fun writeLabels(file: File, labels: List<PrintLabel?>, sheet: LabelSheet) {
    val document = PdfDocument()
    try {
        labels.chunked(sheet.columns * sheet.rows).forEachIndexed { number, part ->
            val page = document.startPage(PdfDocument.PageInfo.Builder(sheet.page.first.toInt(), sheet.page.second.toInt(), number + 1).create())
            part.forEachIndexed { index, label ->
                if (label == null) return@forEachIndexed
                val x = sheet.margin.first + (index % sheet.columns) * (sheet.size.first + sheet.gap) + sheet.padding
                val y = sheet.margin.second + (index / sheet.columns) * sheet.size.second + sheet.padding
                val side = sheet.size.second - sheet.padding * 2
                page.canvas.drawBitmap(qrBitmap(label.link, 0), null, RectF(x, y, x + side, y + side), Paint())
                val left = x + side + sheet.padding
                val width = sheet.size.first - side - sheet.padding * 3
                var top = y
                val (large, middle, small) = sheet.text
                val room = y + side
                for ((text, paint, lines) in listOf(Triple(label.title, textPaint(large, bold = true), 1),
                    Triple(label.name, textPaint(middle), if (sheet == LabelSheet.Letter) 2 else 3),
                    Triple(label.detail, textPaint(small, tint = Color.DKGRAY), 2))) {
                    if (text.isBlank()) continue
                    val layout = lay(text, paint, width, lines)
                    if (top + layout.height > room + 1f) break
                    page.canvas.put(layout, left, top)
                    top += layout.height + 2f
                }
            }
            document.finishPage(page)
        }
        file.outputStream().use(document::writeTo)
    } finally {
        document.close()
    }
}

/** An item as the report prints it. */
internal class ReportItem(val name: String, val lines: List<Pair<String, String>>, val photos: List<Bitmap>)

internal class Report(
    val title: String, val subtitle: String, val totals: List<Pair<String, String>>, val items: List<ReportItem>, val footer: String,
    val largePhotos: Boolean,
)

/** Writes the report on A4 pages. An item is moved to the next page as a whole when it does not fit. */
internal fun writeReport(file: File, report: Report) {
    val width = 595
    val height = 842
    val side = 42f
    val bottom = height - 52f
    val inner = width - side * 2
    val document = PdfDocument()
    var number = 0
    var page: PdfDocument.Page? = null
    var y = side
    val muted = Color.rgb(105, 98, 92)
    val rule = Paint().apply { color = Color.rgb(222, 215, 208); strokeWidth = 0.7f }
    fun finish() {
        page?.let {
            it.canvas.put(lay(report.footer, textPaint(8f, tint = muted), inner - 40f, 1), side, height - 36f)
            it.canvas.drawText(number.toString(), width - side - 10f, height - 28f, textPaint(8f, tint = muted))
            document.finishPage(it)
        }
        page = null
    }
    fun canvas(): Canvas {
        val current = page ?: document.startPage(PdfDocument.PageInfo.Builder(width, height, ++number).create()).also { page = it; y = side }
        return current.canvas
    }
    fun room(needed: Float) {
        if (page != null && y + needed > bottom && y > side + 1f) finish()
        canvas()
    }
    fun write(text: String, paint: TextPaint, x: Float = side, area: Float = inner, after: Float = 4f) {
        val layout = lay(text, paint, area)
        room(layout.height.toFloat())
        canvas().put(layout, x, y)
        y += layout.height + after
    }
    try {
        write(report.title, textPaint(20f, bold = true))
        write(report.subtitle, textPaint(10f, tint = muted), after = 12f)
        report.totals.forEach { (label, value) ->
            val amount = lay(value, textPaint(11f, bold = true), inner / 2)
            room(18f)
            canvas().put(lay(label, textPaint(11f), inner / 2), side, y)
            canvas().put(amount, width / 2f, y)
            y += amount.height + 5f
        }
        y += 6f
        report.items.forEach { item ->
            val thumb = 92f
            val hasSide = item.photos.isNotEmpty() && !report.largePhotos
            val left = if (hasSide) side + thumb + 14f else side
            val area = width - side - left
            val name = lay(item.name, textPaint(12.5f, bold = true), area)
            val label = 118f
            val rows = item.lines.filter { it.second.isNotBlank() }.map { (key, value) ->
                lay(key, textPaint(9f, tint = muted), label) to lay(value, textPaint(9f), area - label - 6f)
            }
            val rowsHeight = rows.sumOf { maxOf(it.first.height, it.second.height) + 3 }
            val block = name.height + 6f + rowsHeight
            room(minOf(maxOf(block, if (hasSide) thumb else 0f) + 18f, bottom - side))
            canvas().drawLine(side, y, width - side, y, rule)
            y += 9f
            val top = y
            if (hasSide) canvas().drawPhoto(item.photos.first(), RectF(side, top, side + thumb, top + thumb), crop = true)
            val firstPage = number
            canvas().put(name, left, y)
            y += name.height + 6f
            rows.forEach { (key, value) ->
                val line = maxOf(key.height, value.height).toFloat()
                room(line)
                canvas().put(key, left, y)
                canvas().put(value, left + label + 6f, y)
                y += line + 3f
            }
            if (hasSide && number == firstPage) y = maxOf(y, top + thumb)
            val rest = if (hasSide) item.photos.drop(1) else item.photos
            if (report.largePhotos) rest.forEach { photo ->
                val shown = minOf(inner / photo.width, 330f / photo.height)
                room(photo.height * shown + 10f)
                y += 6f
                canvas().drawPhoto(photo, RectF(side, y, side + photo.width * shown, y + photo.height * shown), crop = false)
                y += photo.height * shown + 4f
            } else rest.chunked(5).forEach { row ->
                val cell = (inner - 4 * 8f) / 5
                room(cell + 10f)
                y += 6f
                row.forEachIndexed { index, photo ->
                    val x = side + index * (cell + 8f)
                    canvas().drawPhoto(photo, RectF(x, y, x + cell, y + cell), crop = true)
                }
                y += cell + 4f
            }
            y += 9f
        }
        finish()
        file.outputStream().use(document::writeTo)
    } finally {
        page?.let(document::finishPage)
        document.close()
    }
}

private fun Canvas.drawPhoto(photo: Bitmap, target: RectF, crop: Boolean) {
    val source = if (crop) {
        val side = minOf(photo.width, photo.height)
        val x = (photo.width - side) / 2
        val y = (photo.height - side) / 2
        Rect(x, y, x + side, y + side)
    } else null
    drawBitmap(photo, source, target, Paint(Paint.FILTER_BITMAP_FLAG))
}

internal fun printFile(context: Context, file: File, name: String, media: PrintAttributes.MediaSize) {
    val adapter = object : PrintDocumentAdapter() {
        override fun onLayout(
            old: PrintAttributes?, new: PrintAttributes, cancel: CancellationSignal, answer: LayoutResultCallback, extras: Bundle?,
        ) {
            if (cancel.isCanceled) answer.onLayoutCancelled()
            else answer.onLayoutFinished(PrintDocumentInfo.Builder("$name.pdf").setContentType(PrintDocumentInfo.CONTENT_TYPE_DOCUMENT).build(), old != new)
        }

        override fun onWrite(pages: Array<PageRange>, target: ParcelFileDescriptor, cancel: CancellationSignal, answer: WriteResultCallback) {
            try {
                file.inputStream().use { input -> FileOutputStream(target.fileDescriptor).use { input.copyTo(it) } }
                answer.onWriteFinished(arrayOf(PageRange.ALL_PAGES))
            } catch (error: java.io.IOException) {
                answer.onWriteFailed(error.message)
            }
        }
    }
    context.getSystemService(PrintManager::class.java).print(name, adapter, PrintAttributes.Builder().setMediaSize(media)
        .setMinMargins(PrintAttributes.Margins.NO_MARGINS).build())
}

/** A document put together on the phone: preview, print, share. [make] runs again when a choice changes. */
@Composable
private fun PaperScreen(
    title: Int, name: String, media: PrintAttributes.MediaSize, message: SnackbarHostState, back: () -> Unit, vararg keys: Any?,
    options: @Composable () -> Unit, make: suspend (File) -> Unit,
) {
    val context = LocalContext.current
    val resources = LocalResources.current
    val scope = rememberCoroutineScope()
    var ready by remember { mutableStateOf<File?>(null) }
    var failure by remember { mutableStateOf<Failure?>(null) }
    var retry by remember { mutableIntStateOf(0) }
    val latest by rememberUpdatedState(make)
    LaunchedEffect(*keys, retry) {
        ready = null
        failure = null
        attempt({ failure = it }) {
            ready = withContext(Dispatchers.IO) {
                val directory = File(context.cacheDir, "opened").apply { mkdirs() }
                File.createTempFile("paper-", ".pdf", directory).also { latest(it) }
            }
        }
    }
    DisposableEffect(ready) {
        val file = ready
        onDispose { file?.delete() }
    }
    val file = ready
    AppScreen({ ScreenTitle(stringResource(title)) }, back = back, hidesOnScroll = false, fill = true, actions = {
        IconButton({
            if (file != null) scope.launch {
                attempt({ code -> scope.launch { message.showSnackbar(resources.getString(code.message())) } }) {
                    shareFile(context, file, Attachment("paper", name, "application/pdf", "documents"))
                }
            }
        }, enabled = file != null) { GlyphIcon(Glyph.Share, description = stringResource(R.string.share)) }
        IconButton({ if (file != null) printFile(context, file, name, media) }, enabled = file != null) {
            GlyphIcon(Glyph.Print, description = stringResource(R.string.print))
        }
    }) { padding ->
        Column(Modifier.fillMaxSize().padding(top = padding.calculateTopPadding())) {
            options()
            FailureRow(failure, { retry++ })
            Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.surfaceContainerHighest), contentAlignment = Alignment.Center) {
                if (file == null && failure == null) CircularProgressIndicator()
                if (file != null) PdfPreview(file, 12.dp, Modifier.fillMaxSize())
            }
        }
    }
}

@Composable
internal fun LabelsScreen(
    group: Group, api: InventoryApi, items: List<String>, areas: List<Area>, areaIds: List<String>, places: List<Place>,
    message: SnackbarHostState, back: () -> Unit,
) {
    var sheet by rememberSaveable { mutableStateOf(if (items.size + areaIds.size > 1) LabelSheet.A4 else LabelSheet.Single) }
    var skip by rememberSaveable { mutableIntStateOf(0) }
    val site = api.connection.endpoint
    val media = when (sheet) {
        LabelSheet.A4 -> PrintAttributes.MediaSize.ISO_A4
        LabelSheet.Letter -> PrintAttributes.MediaSize.NA_LETTER
        LabelSheet.Single -> PrintAttributes.MediaSize("label", "Label", 2500, 1500)
    }
    PaperScreen(R.string.print_labels, stringResource(R.string.labels_file), media, message, back, sheet, skip, items, areaIds, options = {
        LazyRow(contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            items(LabelSheet.entries) { entry -> FilterChip(sheet == entry, { sheet = entry; skip = 0 }, { Text(stringResource(entry.label)) }) }
            if (sheet != LabelSheet.Single) item {
                // A sheet that was used before starts at the first label that is still there.
                AssistChip({ skip = (skip + 1) % (sheet.columns * sheet.rows) }, { Text(stringResource(R.string.labels_skip, skip)) })
            }
        }
    }) { file ->
        val labels = areaIds.mapNotNull { id -> areas.firstOrNull { it.id == id } }.map { area ->
            PrintLabel(area.name, places.firstOrNull { it.id == area.locationId }?.name.orEmpty(), group.name,
                site.site("g", group.slug, "areas", area.id).toString())
        } + items.map { id ->
            val item = api.item(group.slug, id)
            PrintLabel(item.asset, item.name, item.serial, site.site("g", group.slug, "commodities", id).toString())
        }
        val blank = if (sheet == LabelSheet.Single) 0 else skip
        writeLabels(file, List(blank) { null } + labels, sheet)
    }
}

/** 80 MB for the pictures of one report. */
private const val REPORT_PIXELS = 20_000_000f

private fun Bitmap.atMost(side: Int): Bitmap {
    val scale = side.toFloat() / maxOf(width, height)
    return if (scale >= 1f) this else scale((width * scale).toInt().coerceAtLeast(1), (height * scale).toInt().coerceAtLeast(1))
}

/** What the insurance report covers. */
internal data class ReportScope(val items: List<String> = emptyList(), val place: String = "")

@Composable
internal fun InsuranceScreen(
    group: Group, api: InventoryApi, start: ReportScope, places: List<Place>, areas: List<Area>, types: List<ItemType>, lookups: ItemLookups,
    photos: Photos, message: SnackbarHostState, back: () -> Unit,
) {
    val context = LocalContext.current
    val resources = LocalResources.current
    var large by rememberSaveable { mutableStateOf(false) }
    var place by rememberSaveable { mutableStateOf(start.place) }
    var picking by rememberSaveable { mutableStateOf(false) }
    val everything = stringResource(R.string.whole_inventory)
    val dates = android.text.format.DateFormat.getMediumDateFormat(context)
    PaperScreen(R.string.report_file, stringResource(R.string.report_file), PrintAttributes.MediaSize.ISO_A4, message, back,
        large, place, start, options = {
            LazyRow(contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                if (start.items.isEmpty()) item {
                    AssistChip({ picking = true }, { Text(places.firstOrNull { it.id == place }?.name ?: everything) },
                        leadingIcon = { GlyphIcon(Glyph.Place, Modifier.size(18.dp)) })
                }
                item { FilterChip(large, { large = !large }, { Text(stringResource(R.string.large_photos)) }) }
            }
        }) { file ->
        val chosen = if (start.items.isNotEmpty()) start.items.map { api.item(group.slug, it) } else buildList {
            val query = buildList {
                add("include_inactive" to "false")
                if (place.isNotEmpty()) add("location_id" to place)
            }
            var page = 1
            do {
                val part = api.itemPage(group.slug, query, page)
                addAll(part.entries)
            } while (part.hasMore && page++ < 100)
        }
        val detailed = chosen.size == 1
        fun day(value: String) = runCatching { dates.format(java.sql.Date.valueOf(value.take(10))) }.getOrDefault(value)
        fun text(id: Int) = resources.getString(id)
        // The document keeps every picture until it is written, so a long report takes smaller ones.
        val side = kotlin.math.sqrt(REPORT_PIXELS / chosen.size.coerceAtLeast(1)).toInt()
        val rows = chosen.map { item ->
            val pictures = when {
                detailed -> api.files(group.slug, item.id, 1).entries.filter(Attachment::isPicture).take(12)
                    .mapNotNull { photo -> decodePhoto(photos.original(photo), if (large) 1400 else 700) }
                item.cover != null -> listOfNotNull(photos.cover(item.cover, if (large) CoverSize.Detail else CoverSize.Tile)?.atMost(side))
                else -> emptyList()
            }
            val area = areas.firstOrNull { it.id == item.areaId }
            ReportItem(item.name, listOf(
                text(R.string.asset_id) to item.asset,
                text(R.string.filter_type) to types.firstOrNull { it.slug == item.type }?.let { typeName(context, it) }.orEmpty(),
                text(R.string.maker) to listOf(item.brand, item.model).filter(String::isNotBlank).joinToString(" "),
                text(R.string.serial_number) to (listOf(item.serial) + item.extraSerials).filter(String::isNotBlank).joinToString(", "),
                text(R.string.area) to area?.let { listOfNotNull(places.firstOrNull { place -> place.id == it.locationId }?.name, it.name).joinToString(" / ") }.orEmpty(),
                text(R.string.quantity_label) to item.count.takeIf { it > 1 }?.toString().orEmpty(),
                text(R.string.purchase_date) to item.purchaseDate.takeIf(String::isNotBlank)?.let(::day).orEmpty(),
                text(R.string.purchase_price) to item.purchasePrice.takeIf(String::isNotBlank)?.let { money(it, item.purchaseCurrency.ifBlank { group.currency }) }.orEmpty(),
                text(R.string.seller) to lookups.sellers.firstOrNull { it.id == item.sellerId }?.text("name").orEmpty(),
                text(R.string.estimated_value) to item.worth(group.currency)?.let { money(it.toPlainString(), group.currency) }.orEmpty(),
                text(R.string.warranty_end) to item.warrantyExpiresAt.takeIf(String::isNotBlank)?.let(::day).orEmpty(),
                text(R.string.notes) to if (detailed) item.comments else "",
            ), pictures)
        }
        /** The sum of the amounts that are known, and how many items it leaves out. */
        fun sum(amounts: List<java.math.BigDecimal?>): String {
            val known = amounts.filterNotNull()
            val missing = amounts.size - known.size
            return money(known.fold(java.math.BigDecimal.ZERO, java.math.BigDecimal::add).toPlainString(), group.currency) +
                if (missing == 0) "" else " (" + resources.getQuantityString(R.plurals.report_left_out, missing, missing) + ")"
        }
        val today = dates.format(java.util.Date())
        writeReport(file, Report(
            title = text(R.string.report_file),
            subtitle = listOf(group.name, places.firstOrNull { it.id == place }?.name, today).filterNotNull().joinToString(" · "),
            totals = if (detailed) emptyList() else listOf(text(R.string.items) to chosen.size.toString(),
                text(R.string.report_cost) to sum(chosen.map { it.cost(group.currency) }),
                text(R.string.report_worth) to sum(chosen.map { it.worth(group.currency) })),
            items = rows, footer = resources.getString(R.string.report_footer, group.name, today), largePhotos = large,
        ))
    }
    if (picking) ChoiceSheet(stringResource(R.string.report_scope), listOf(Choice("", everything, Glyph.Box)) +
        places.map { Choice(it.id, it.name, Glyph.Place) }, place, { picking = false }) { place = it; picking = false }
}

/** The name of a type outside a composition. */
internal fun typeName(context: Context, type: ItemType): String = type.name.ifBlank {
    when (type.slug) {
        "white_goods" -> context.getString(R.string.type_appliance)
        "electronics" -> context.getString(R.string.type_electronics)
        "equipment" -> context.getString(R.string.type_equipment)
        "furniture" -> context.getString(R.string.type_furniture)
        "clothes" -> context.getString(R.string.type_clothes)
        "other" -> context.getString(R.string.type_other)
        else -> type.slug
    }
}
