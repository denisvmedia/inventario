package uk.vojt.denis.inventario

import androidx.activity.compose.BackHandler
import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.PressInteraction
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.saveable.listSaver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset
import java.util.UUID

/** A file in the form. It is a local file, a file already on the server, or both after its upload. */
private data class FormFile(val path: String, val title: String, val mime: String, val uploaded: String = "") {
    val staged get() = StagedFile(File(path), title, mime)
}

private val FormFilesSaver = listSaver<List<FormFile>, String>(
    save = { files -> files.flatMap { listOf(it.path, it.title, it.mime, it.uploaded) } },
    restore = { it.chunked(4).map { (path, title, mime, uploaded) -> FormFile(path, title, mime, uploaded) } },
)

private enum class Recognition { Off, Running, Done, Nothing, Failed, Unavailable }

/** The text of the form. Every field is a string, as in the text fields, until it is saved. */
private data class FormValues(
    val name: String = "", val brand: String = "", val model: String = "", val serial: String = "", val notes: String = "",
    val area: String = "", val type: String = "", val quantity: String = "1", val price: String = "", val currency: String = "",
    val value: String = "", val purchased: String = "", val warranty: String = "",
) {
    companion object {
        val Saver: Saver<FormValues, Any> = listSaver(
            save = { with(it) { listOf(name, brand, model, serial, notes, area, type, quantity, price, currency, value, purchased, warranty) } },
            restore = { FormValues(it[0], it[1], it[2], it[3], it[4], it[5], it[6], it[7], it[8], it[9], it[10], it[11], it[12]) },
        )
    }
}

internal fun String.asAmount() = trim().replace(" ", "").replace("\u00a0", "").replace(',', '.')
internal fun String.isAmount() = isBlank() || asAmount().toBigDecimalOrNull()?.signum()?.let { it >= 0 } == true
private fun String.asDate() = runCatching { LocalDate.parse(trim().take(10)).toString() }.getOrDefault("")

@Composable
internal fun ItemEditor(
    id: String?, resumeDraft: String?, captured: List<StagedFile>, connectionScope: String, group: Group, connection: Connection,
    api: InventoryApi, places: List<Place>, areas: List<Area>, back: () -> Unit,
    takePhotos: (Int, (List<StagedFile>) -> Unit) -> Unit, done: (String) -> Unit, draftSaved: () -> Unit, openBatch: (String) -> Unit,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var form by rememberSaveable(stateSaver = FormValues.Saver) { mutableStateOf(FormValues(currency = group.currency)) }
    // Prices as they came from the server; while they are unchanged the stored conversion stays valid.
    var original by rememberSaveable { mutableStateOf(listOf("", "", "")) }
    var suggested by rememberSaveable { mutableStateOf(emptyList<String>()) }
    var extra by rememberSaveable { mutableStateOf("{}") }
    var files by rememberSaveable(stateSaver = FormFilesSaver) {
        mutableStateOf(if (id == null && resumeDraft == null) captured.map { FormFile(it.file.path, it.title, it.mime) } else emptyList())
    }
    var itemTypes by remember { mutableStateOf<List<ItemType>>(emptyList()) }
    var typeError by remember { mutableStateOf<Failure?>(null) }
    var dirty by rememberSaveable { mutableStateOf(files.isNotEmpty()) }
    var loaded by rememberSaveable { mutableStateOf(id == null && resumeDraft == null) }
    var revision by rememberSaveable { mutableLongStateOf(0) }
    var retries by remember { mutableIntStateOf(0) }
    var picking by rememberSaveable { mutableStateOf("") }
    var discard by rememberSaveable { mutableStateOf(false) }
    var purchaseOpen by rememberSaveable { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<Failure?>(null) }
    val clientKey = rememberSaveable { UUID.randomUUID().toString() }
    val promotionKey = rememberSaveable { UUID.randomUUID().toString() }
    var promotionPending by rememberSaveable { mutableStateOf(false) }
    var draftId by rememberSaveable { mutableStateOf(resumeDraft.orEmpty()) }
    var draftRevision by rememberSaveable { mutableLongStateOf(0) }
    var draftValues by rememberSaveable { mutableStateOf("{}") }
    var savedItemId by rememberSaveable { mutableStateOf(id.orEmpty()) }
    var savedValues by rememberSaveable { mutableStateOf(false) }
    val partialSave = savedValues && files.isNotEmpty() && error != null

    var recognition by rememberSaveable { mutableStateOf(if (files.any { it.staged.canScan() }) Recognition.Running else Recognition.Off) }
    var recognitionFailure by remember { mutableStateOf<Failure?>(null) }
    var products by remember { mutableStateOf<List<ScannedProduct>>(emptyList()) }

    LaunchedEffect(id, resumeDraft, retries) {
        if (!loaded) {
            error = null
            attempt({ error = it }) {
                if (id != null) {
                    val item = api.item(group.slug, id)
                    form = FormValues(item.name, item.brand, item.model, item.serial, item.comments, item.areaId.orEmpty(), item.type,
                        item.count.toString(), item.purchasePrice, item.purchaseCurrency.ifBlank { group.currency }, item.currentPrice,
                        item.purchaseDate, item.warrantyExpiresAt)
                    revision = item.revision ?: 0
                } else if (resumeDraft != null) {
                    val draft = api.draft(group.slug, resumeDraft)
                    val values = draft.values
                    form = FormValues(values.text("name"), values.text("brand"), values.text("model"), values.text("serial_number"),
                        values.text("comments"), values.text("area_id"), values.text("type").ifBlank { form.type },
                        values.optInt("count", 1).toString(), values.text("original_price"),
                        values.text("original_price_currency").ifBlank { group.currency }, values.text("current_price"),
                        values.text("purchase_date"), values.text("warranty_expires_at"))
                    draftRevision = draft.revision
                    draftValues = values.toString()
                }
                original = listOf(form.price, form.currency, form.value)
                purchaseOpen = listOf(form.price, form.value, form.purchased, form.warranty).any(String::isNotBlank)
                loaded = true
            }
        }
    }
    LaunchedEffect(id, retries) {
        typeError = null
        attempt({ typeError = it }) {
            itemTypes = api.itemTypes(group.slug)
            if (id == null && !promotionPending && itemTypes.none { it.slug == form.type }) {
                form = form.copy(type = (itemTypes.firstOrNull { it.slug == "other" } ?: itemTypes.firstOrNull())?.slug.orEmpty())
            }
            if (itemTypes.isEmpty()) typeError = Failure.Unexpected
        }
    }

    /** Fills the fields the user has not written in. A new choice replaces only earlier suggestions. */
    fun use(product: ScannedProduct) {
        val values = product.values
        val marked = mutableSetOf<String>()
        fun pick(key: String, current: String, blank: String = "", clean: (String) -> String = { it }): String {
            if (current.isNotBlank() && current != blank && key !in suggested) return current
            val found = clean(values.text(key).trim())
            if (found.isBlank()) return if (key in suggested) blank else current
            marked += key
            return found
        }
        val defaultType = (itemTypes.firstOrNull { it.slug == "other" } ?: itemTypes.firstOrNull())?.slug.orEmpty()
        form = form.copy(
            name = pick("name", form.name) { it.takeRunes(255) }, brand = pick("brand", form.brand) { it.takeRunes(100) },
            model = pick("model", form.model) { it.takeRunes(100) }, serial = pick("serial_number", form.serial),
            notes = pick("comments", form.notes),
            type = pick("type", form.type, defaultType) { slug -> slug.takeIf { itemTypes.any { type -> type.slug == slug } }.orEmpty() },
            quantity = pick("quantity", form.quantity, "1") { it.toDoubleOrNull()?.toInt()?.takeIf { n -> n > 0 }?.toString().orEmpty() },
            price = pick("original_price", form.price) { it.takeIf(String::isAmount)?.asAmount().orEmpty() },
            purchased = pick("purchase_date", form.purchased, clean = String::asDate),
            warranty = pick("warranty_expires_at", form.warranty, clean = String::asDate),
        )
        if ("original_price" in marked) form = form.copy(currency = pick("original_price_currency", form.currency, form.currency) {
            it.uppercase().takeIf { code -> code.length == 3 }.orEmpty()
        }.ifBlank { group.currency })
        suggested = marked.toList()
        extra = JSONObject().apply {
            values.text("short_name").trim().takeIf(String::isNotBlank)?.let { put("short_name", it.takeRunes(40)) }
            for (key in listOf("tags", "urls")) values.optJSONArray(key)?.let { list ->
                val kept = List(list.length(), list::optString).map(String::trim).filter(String::isNotBlank).distinctBy(String::lowercase)
                if (kept.isNotEmpty()) put(key, JSONArray(kept))
            }
        }.toString()
        if (listOf(form.price, form.purchased, form.warranty).any(String::isNotBlank)) purchaseOpen = true
        dirty = true
    }

    // Recognition runs beside the open form, so nobody waits for it.
    LaunchedEffect(recognition, itemTypes.isNotEmpty()) {
        if (recognition != Recognition.Running || itemTypes.isEmpty()) return@LaunchedEffect
        recognitionFailure = null
        attempt({
            recognitionFailure = it
            recognition = if (it == Failure.ScanUnavailable) Recognition.Unavailable else Recognition.Failed
        }) {
            val copies = scanCopies(context, files.filter { it.path.isNotEmpty() }.map(FormFile::staged))
            try {
                products = api.scan(group.slug, copies)
            } finally {
                copies.filter { copy -> files.none { it.path == copy.file.path } }.forEach { it.file.delete() }
            }
            products.firstOrNull()?.let(::use)
            if (products.size > 1) picking = "product"
            recognition = if (products.isEmpty()) Recognition.Nothing else Recognition.Done
        }
    }

    fun edit(next: FormValues, key: String? = null) {
        form = next
        if (key != null && key in suggested) suggested = suggested - key
        dirty = true
        savedValues = false
    }
    fun remove(file: FormFile) {
        if (file.path.isNotEmpty()) File(file.path).delete()
        files = files - file
        if (files.isEmpty() && recognition == Recognition.Running) recognition = Recognition.Off
    }
    fun add(staged: List<StagedFile>) {
        val first = files.isEmpty() && id == null && resumeDraft == null && form.name.isBlank()
        files = files + staged.map { FormFile(it.file.path, it.title, it.mime) }
        dirty = true
        error = null
        if (first && staged.any(StagedFile::canScan)) recognition = Recognition.Running
    }
    fun leave() {
        files.toList().forEach(::remove)
        back()
    }
    fun closeEditor() { if (!busy) { if (dirty) discard = true else leave() } }
    BackHandler(enabled = busy || dirty, onBack = ::closeEditor)

    val quantity = form.quantity.toIntOrNull() ?: 0
    val foreign = form.price.isNotBlank() && form.currency != group.currency
    val pricesKept = listOf(form.price, form.currency) == original.take(2)
    val needsValue = foreign && form.value.isBlank() && !pricesKept
    val valid = form.name.isNotBlank() && quantity > 0 && form.price.isAmount() && form.value.isAmount() &&
        (form.price.isBlank() || form.currency.length == 3) && !needsValue

    fun fields() = ItemFields(form.name, form.brand, form.model, form.serial, form.notes, form.area.ifBlank { null },
        form.type.ifBlank { null }, form.quantity.toIntOrNull(), PurchaseFields(form.price.asAmount(), form.currency, form.value.asAmount(),
            form.purchased, form.warranty, keepConversion = pricesKept))
    fun baseValues() = JSONObject(draftValues).apply {
        JSONObject(extra).let { more -> more.keys().forEach { key -> if (isNull(key) || !has(key)) put(key, more.get(key)) } }
    }

    suspend fun attachAll(entity: String, draft: Boolean) {
        for (file in files) {
            var current = file
            if (current.uploaded.isEmpty()) {
                val local = File(current.path)
                if (!local.isFile) throw AppError(Failure.Storage)
                current = current.copy(uploaded = connection.upload(group.slug, local, current.title, current.mime).id)
                files = files.map { if (it == file) current else it }
            }
            api.attach(group.slug, current.uploaded, entity, current.staged.isPhoto, draft = draft)
            remove(current)
        }
    }
    fun work(action: suspend () -> Unit) {
        error = null
        busy = true
        scope.launch { try { attempt({ error = it }, action) } finally { busy = false } }
    }
    fun keep(draft: Draft) {
        draftId = draft.id
        draftRevision = draft.revision
        draftValues = draft.values.toString()
    }
    fun saveDraft() = work {
        if (recognition == Recognition.Running) recognition = Recognition.Off
        keep(if (draftId.isBlank()) api.createDraft(group.slug, clientKey, fields(), form.type, baseValues())
        else api.updateDraft(group.slug, Draft(draftId, draftRevision, baseValues()), fields(), form.type))
        attachAll(draftId, draft = true)
        dirty = false
        withContext(Dispatchers.Main.immediate) { draftSaved() }
    }
    fun save() = work {
        if (recognition == Recognition.Running) recognition = Recognition.Off
        if (!savedValues) {
            val item = if (savedItemId.isEmpty()) {
                if (draftId.isEmpty()) keep(api.createDraft(group.slug, clientKey, fields(), form.type, baseValues()))
                promotionPending = true
                try {
                    api.promote(group, Draft(draftId, draftRevision, baseValues()), promotionKey, fields(), form.type)
                        .also { promotionPending = false }
                } catch (rejected: AppError) {
                    if (rejected.failure in setOf(Failure.InvalidFields, Failure.Forbidden, Failure.Conflict, Failure.RateLimited,
                            Failure.Missing)) promotionPending = false
                    throw rejected
                }
            } else api.update(group.slug, savedItemId, revision.takeIf { it > 0 }, fields())
            savedItemId = item.id
            revision = item.revision ?: 0
            savedValues = true
        }
        attachAll(savedItemId, draft = false)
        dirty = false
        withContext(Dispatchers.Main.immediate) { done(savedItemId) }
    }
    /** Hands the photos to the server, which prepares a draft for every product on them. */
    fun reviewAll() = work {
        val ids = files.filter { it.staged.mime in batchTypes }.map { file ->
            file.uploaded.ifEmpty {
                connection.upload(group.slug, File(file.path), file.title, file.mime).id
                    .also { uploaded -> files = files.map { if (it == file) it.copy(uploaded = uploaded) else it } }
            }
        }
        val batch = api.startBatch(group.slug, ids, clientKey)
        files.toList().forEach(::remove)
        dirty = false
        withContext(Dispatchers.Main.immediate) { openBatch(batch) }
    }

    val enabled = !busy
    val editable = enabled && !promotionPending
    val title = when {
        resumeDraft != null -> R.string.edit_draft
        id != null -> R.string.edit_item
        else -> R.string.new_item
    }
    AppScreen(
        title = { ScreenTitle(stringResource(title)) }, back = ::closeEditor, close = true,
        actions = {
            if (loaded) Button(
                onClick = ::save, modifier = Modifier.padding(end = 12.dp),
                enabled = enabled && valid && (savedItemId.isNotEmpty() || promotionPending || itemTypes.any { it.slug == form.type }),
            ) {
                Text(stringResource(if (busy) R.string.saving else if (partialSave || promotionPending) R.string.retry else R.string.save))
            }
        },
    ) { padding ->
        if (!loaded) {
            Box(Modifier.fillMaxSize().padding(padding), contentAlignment = Alignment.TopCenter) {
                if (error == null) CircularProgressIndicator(Modifier.padding(48.dp)) else FailureRow(error, { retries++ })
            }
            return@AppScreen
        }
        Column(Modifier.fillMaxSize().padding(top = padding.calculateTopPadding()).imePadding(), horizontalAlignment = Alignment.CenterHorizontally) {
            if (busy) LinearProgressIndicator(Modifier.fillMaxWidth())
            Column(
                Modifier.widthIn(max = 680.dp).fillMaxWidth().verticalScroll(rememberScrollState())
                    .padding(top = 8.dp, bottom = padding.calculateBottomPadding() + 24.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                FileStrip(files, enabled, ::remove) { picking = "file" }
                RecognitionNotice(recognition, recognitionFailure, products.size, { recognition = Recognition.Running }) { picking = "product" }
                if (error != null) Column(Modifier.padding(horizontal = 16.dp)) {
                    if (promotionPending) Text(stringResource(R.string.promotion_retry))
                    if (partialSave) Text(stringResource(R.string.upload_retry))
                    ErrorText(error)
                }
                Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    FormField(form.name, { edit(form.copy(name = it.takeRunes(255)), "name") }, R.string.item_name, editable,
                        "name" in suggested, capitalize = true)
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        val type = itemTypes.firstOrNull { it.slug == form.type }
                        PickField(type?.let { itemTypeLabel(it) } ?: form.type, stringResource(R.string.filter_type), itemGlyph(form.type),
                            editable && itemTypes.isNotEmpty(), Modifier.weight(1f), "type" in suggested) { picking = "type" }
                        FormField(form.quantity, { edit(form.copy(quantity = it.filter(Char::isDigit).take(9)), "quantity") },
                            R.string.quantity_label, editable, false, Modifier.weight(0.55f), KeyboardType.Number,
                            problem = R.string.quantity_error.takeIf { quantity <= 0 })
                    }
                    if (typeError != null) FailureRow(typeError, { retries++ })
                    PickField(areas.firstOrNull { it.id == form.area }?.let { areaName(it, places) }
                        ?: stringResource(if (form.area.isEmpty()) R.string.unassigned else R.string.area),
                        stringResource(R.string.area), Glyph.Place, editable) { picking = "area" }
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        FormField(form.brand, { edit(form.copy(brand = it), "brand") }, R.string.brand, editable, "brand" in suggested,
                            Modifier.weight(1f), capitalize = true)
                        FormField(form.model, { edit(form.copy(model = it), "model") }, R.string.model, editable, "model" in suggested,
                            Modifier.weight(1f))
                    }
                    FormField(form.serial, { edit(form.copy(serial = it), "serial_number") }, R.string.serial_number, editable,
                        "serial_number" in suggested)
                    FormField(form.notes, { edit(form.copy(notes = it), "comments") }, R.string.notes, editable, "comments" in suggested,
                        lines = 3, capitalize = true)
                }
                PurchaseSection(purchaseOpen, { purchaseOpen = !purchaseOpen }, form, suggested, editable, quantity > 1, needsValue,
                    group.currency, ::edit)
                if (savedItemId.isBlank() && !promotionPending) OutlinedButton(
                    onClick = ::saveDraft, enabled = enabled && quantity > 0 && form.type.isNotBlank(),
                    modifier = Modifier.padding(horizontal = 16.dp).fillMaxWidth(),
                ) { Text(stringResource(R.string.save_draft)) }
            }
        }
    }
    when (picking) {
        "type" -> ChoiceSheet(stringResource(R.string.filter_type), itemTypes.map { Choice(it.slug, itemTypeLabel(it), itemGlyph(it.slug)) },
            form.type, { picking = "" }) { edit(form.copy(type = it), "type"); picking = "" }
        "area" -> AreaSheet(areas, places, listOf(Choice("", stringResource(R.string.unassigned), Glyph.Unlink)), form.area,
            { picking = "" }) { edit(form.copy(area = it)); picking = "" }
        "product" -> if (products.isNotEmpty()) ProductSheet(products, files.any { it.mime in batchTypes }, { picking = "" },
            { picking = ""; reviewAll() }) { use(it); picking = "" }
    }
    AttachMenu(
        picking == "file", { picking = "" }, connectionScope, group, api, savedItemId.ifBlank { draftId }, savedItemId.isBlank(),
        camera = { takePhotos(10, ::add) }, picked = ::add, failed = { error = it },
        existing = { file ->
            files = files + FormFile("", file.title, file.mime, file.id)
            dirty = true
            error = null
        },
    )
    if (discard) AlertDialog(
        onDismissRequest = { discard = false },
        title = { Text(stringResource(R.string.discard_title)) },
        text = { Text(stringResource(R.string.discard_intro)) },
        confirmButton = { TextButton(onClick = { discard = false; leave() }) { Text(stringResource(R.string.discard)) } },
        dismissButton = { TextButton(onClick = { discard = false }) { Text(stringResource(R.string.keep_editing)) } },
    )
}

/** The formats the server accepts for a batch of products. */
internal val batchTypes = setOf("image/jpeg", "image/png", "application/pdf")

@Composable
private fun FileStrip(files: List<FormFile>, enabled: Boolean, remove: (FormFile) -> Unit, add: () -> Unit) {
    if (files.isEmpty()) {
        Surface(onClick = add, enabled = enabled, modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp),
            shape = MaterialTheme.shapes.large, color = MaterialTheme.colorScheme.surfaceContainer) {
            Row(Modifier.padding(16.dp), horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically) {
                GlyphTile(Glyph.Camera)
                Text(stringResource(R.string.add_photos_and_documents), style = MaterialTheme.typography.bodyLarge)
            }
        }
        return
    }
    LazyRow(contentPadding = PaddingValues(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        items(files, key = { it.path.ifEmpty { it.uploaded } }) { file ->
            Box(Modifier.animateItem()) { Shot(file.staged, 104.dp, if (enabled) { { remove(file) } } else null) }
        }
        item(key = "add") {
            Surface(onClick = add, enabled = enabled, modifier = Modifier.size(104.dp), shape = MaterialTheme.shapes.medium,
                color = MaterialTheme.colorScheme.surfaceContainerHigh) {
                Box(contentAlignment = Alignment.Center) { GlyphIcon(Glyph.Add, description = stringResource(R.string.add_photos_and_documents)) }
            }
        }
    }
}

@Composable
private fun RecognitionNotice(state: Recognition, failure: Failure?, products: Int, retry: () -> Unit, choose: () -> Unit) {
    if (state == Recognition.Off) return
    val colors = MaterialTheme.colorScheme
    Surface(
        Modifier.fillMaxWidth().padding(horizontal = 16.dp).animateContentSize().semantics { liveRegion = LiveRegionMode.Polite },
        shape = MaterialTheme.shapes.large, color = if (state in setOf(Recognition.Running, Recognition.Done)) colors.primaryContainer
        else colors.surfaceContainerHigh,
    ) {
        Column {
            Row(Modifier.padding(start = 16.dp, end = 8.dp).heightIn(min = 56.dp), verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                GlyphIcon(Glyph.Sparkle)
                Text(
                    when (state) {
                        Recognition.Running -> stringResource(R.string.recognizing)
                        Recognition.Done -> if (products > 1) pluralStringResource(R.plurals.products_found, products, products)
                        else stringResource(R.string.recognized)
                        Recognition.Nothing -> stringResource(R.string.recognized_nothing)
                        else -> stringResource((failure ?: Failure.ScanFailed).message())
                    },
                    Modifier.weight(1f).padding(vertical = 10.dp), style = MaterialTheme.typography.bodyMedium,
                )
                if (state == Recognition.Done && products > 1) TextButton(onClick = choose) { Text(stringResource(R.string.choose)) }
                if (state == Recognition.Failed) TextButton(onClick = retry) { Text(stringResource(R.string.retry)) }
            }
            if (state == Recognition.Running) LinearProgressIndicator(Modifier.fillMaxWidth())
        }
    }
}

@Composable
private fun ProductSheet(
    products: List<ScannedProduct>, canReviewAll: Boolean, dismiss: () -> Unit, reviewAll: () -> Unit, choose: (ScannedProduct) -> Unit,
) {
    AppSheet(dismiss, stringResource(R.string.choose_product)) {
        Column(Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState())) {
            products.forEach { product ->
                val values = product.values
                val price = values.text("original_price").takeIf(String::isNotBlank)
                    ?.let { money(it, values.text("original_price_currency").ifBlank { "" }) }
                SheetAction(itemGlyph(values.text("type")), product.name.ifBlank { stringResource(R.string.untitled_draft) },
                    listOfNotNull(values.text("brand").ifBlank { null }, price).joinToString(" · ").ifBlank { null }) { choose(product) }
            }
        }
        if (canReviewAll) Button(onClick = reviewAll, modifier = Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 12.dp)) {
            Text(pluralStringResource(R.plurals.add_all_products, products.size, products.size))
        }
    }
}

@Composable
private fun PurchaseSection(
    open: Boolean, toggle: () -> Unit, form: FormValues, suggested: List<String>, enabled: Boolean, several: Boolean, needsValue: Boolean,
    groupCurrency: String, edit: (FormValues, String?) -> Unit,
) {
    Column(Modifier.animateContentSize()) {
        ListItem(
            headlineContent = { Text(stringResource(R.string.purchase_and_warranty)) },
            leadingContent = { GlyphIcon(Glyph.Receipt) },
            trailingContent = { GlyphIcon(Glyph.Down, Modifier.rotate(if (open) 180f else 0f)) },
            modifier = Modifier.clickable(onClick = toggle),
        )
        if (open) Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                FormField(form.price, { edit(form.copy(price = it.take(20)), "original_price") }, R.string.purchase_price, enabled,
                    "original_price" in suggested, Modifier.weight(1f), KeyboardType.Decimal,
                    problem = R.string.amount_error.takeIf { !form.price.isAmount() })
                FormField(form.currency, { edit(form.copy(currency = it.filter(Char::isLetter).uppercase().take(3)), "original_price_currency") },
                    R.string.currency, enabled, false, Modifier.weight(0.5f))
            }
            FormField(form.value, { edit(form.copy(value = it.take(20)), null) }, R.string.current_value, enabled, false,
                keyboard = KeyboardType.Decimal, suffix = groupCurrency,
                problem = if (!form.value.isAmount()) R.string.amount_error else R.string.value_needed.takeIf { needsValue })
            DateField(form.purchased, R.string.purchase_date, enabled, "purchase_date" in suggested) {
                edit(form.copy(purchased = it), "purchase_date")
            }
            if (!several) DateField(form.warranty, R.string.warranty_end, enabled, "warranty_expires_at" in suggested) {
                edit(form.copy(warranty = it), "warranty_expires_at")
            }
        }
    }
}

@Composable
private fun FormField(
    value: String, change: (String) -> Unit, label: Int, enabled: Boolean, suggested: Boolean, modifier: Modifier = Modifier.fillMaxWidth(),
    keyboard: KeyboardType = KeyboardType.Text, lines: Int = 1, capitalize: Boolean = false, suffix: String? = null, problem: Int? = null,
) = OutlinedTextField(
    value, change, modifier, enabled = enabled, label = { Text(stringResource(label), maxLines = 1) }, singleLine = lines == 1, minLines = lines,
    isError = problem != null, supportingText = problem?.let { { Text(stringResource(it)) } }, suffix = suffix?.let { { Text(it) } },
    trailingIcon = if (suggested) { { SuggestionMark() } } else null, shape = MaterialTheme.shapes.medium,
    keyboardOptions = KeyboardOptions(keyboardType = keyboard,
        capitalization = if (capitalize) KeyboardCapitalization.Sentences else KeyboardCapitalization.None),
)

@Composable
private fun SuggestionMark() = GlyphIcon(Glyph.Sparkle, Modifier.size(18.dp), stringResource(R.string.suggested),
    MaterialTheme.colorScheme.primary)

/** Looks like the text fields around it and opens a sheet. */
@Composable
internal fun PickField(
    value: String, label: String, glyph: Glyph, enabled: Boolean, modifier: Modifier = Modifier.fillMaxWidth(), suggested: Boolean = false,
    open: () -> Unit,
) {
    val presses = remember { MutableInteractionSource() }
    val latest by rememberUpdatedState(open)
    LaunchedEffect(presses) { presses.interactions.collect { if (it is PressInteraction.Release) latest() } }
    OutlinedTextField(
        value, {}, modifier, enabled = enabled, readOnly = true, singleLine = true, label = { Text(label, maxLines = 1) },
        leadingIcon = { GlyphIcon(glyph) }, trailingIcon = { if (suggested) SuggestionMark() else GlyphIcon(Glyph.Down) },
        interactionSource = presses, shape = MaterialTheme.shapes.medium,
    )
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun DateField(value: String, label: Int, enabled: Boolean, suggested: Boolean = false, required: Boolean = false,
    name: String? = null, change: (String) -> Unit) {
    var open by rememberSaveable { mutableStateOf(false) }
    PickField(value.takeIf(String::isNotBlank)?.let { trackingDate(it) }.orEmpty(), name ?: stringResource(label), Glyph.Calendar, enabled, suggested = suggested) { open = true }
    if (open) {
        val state = rememberDatePickerState(runCatching { LocalDate.parse(value) }.getOrElse { LocalDate.now() }
            .atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli())
        DatePickerDialog(
            onDismissRequest = { open = false },
            confirmButton = {
                TextButton(enabled = state.selectedDateMillis != null, onClick = {
                    state.selectedDateMillis?.let { change(Instant.ofEpochMilli(it).atOffset(ZoneOffset.UTC).toLocalDate().toString()) }
                    open = false
                }) { Text(stringResource(R.string.apply_filters)) }
            },
            dismissButton = {
                if (value.isNotBlank() && !required) TextButton(onClick = { change(""); open = false }) { Text(stringResource(R.string.clear)) }
                TextButton(onClick = { open = false }) { Text(stringResource(R.string.cancel)) }
            },
        ) { DatePicker(state) }
    }
}

@Composable
internal fun itemTypeLabel(type: ItemType): String {
    if (type.name.isNotBlank()) return type.name
    val fallback = when (type.slug) {
        "white_goods" -> R.string.type_appliance
        "electronics" -> R.string.type_electronics
        "equipment" -> R.string.type_equipment
        "furniture" -> R.string.type_furniture
        "clothes" -> R.string.type_clothes
        "other" -> R.string.type_other
        else -> return type.slug
    }
    return stringResource(fallback)
}
