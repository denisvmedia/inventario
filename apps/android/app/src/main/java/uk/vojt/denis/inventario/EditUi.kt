package uk.vojt.denis.inventario

import androidx.compose.ui.graphics.Color
import androidx.activity.compose.BackHandler
import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.BringIntoViewSpec
import androidx.compose.foundation.gestures.LocalBringIntoViewSpec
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
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.Dp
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
private data class FormFile(
    val path: String, val title: String, val mime: String, val uploaded: String = "", val document: Boolean = false,
) {
    val staged get() = StagedFile(File(path), title, mime, document)
}

private val FormFilesSaver = listSaver<List<FormFile>, String>(
    save = { files -> files.flatMap { listOf(it.path, it.title, it.mime, it.uploaded, it.document.toString()) } },
    restore = { it.chunked(5).map { (path, title, mime, uploaded, document) -> FormFile(path, title, mime, uploaded, document.toBoolean()) } },
)

private enum class Recognition { Off, Running, Done, Nothing, Failed, Unavailable }

/** The text of the form. Every field is a string, as in the text fields, until it is saved. */
private data class FormValues(
    val name: String = "", val brand: String = "", val model: String = "", val serial: String = "", val notes: String = "",
    val area: String = "", val type: String = "", val quantity: String = "1", val price: String = "", val currency: String = "",
    val value: String = "", val purchased: String = "", val warranty: String = "", val short: String = "", val tags: String = "",
    val seller: String = "", val warrantyNotes: String = "", val moreSerials: String = "", val partNumbers: String = "", val addresses: String = "",
    val custom: String = "{}",
) {
    val hasMore get() = listOf(short, moreSerials, partNumbers, addresses).any(String::isNotBlank)

    /** The fields that are written only when the form shows them. */
    fun more(custom: JSONObject) = MoreFields(short.trim(), tags.lines().filter(String::isNotBlank), seller, warrantyNotes.trim(), moreSerials.entries(),
        partNumbers.entries(), addresses.entries(), custom)

    private fun String.entries() = lines().map(String::trim).filter(String::isNotEmpty).distinct()

    companion object {
        val Saver: Saver<FormValues, Any> = listSaver(
            save = {
                with(it) {
                    listOf(name, brand, model, serial, notes, area, type, quantity, price, currency, value, purchased, warranty, short, tags,
                        seller, warrantyNotes, moreSerials, partNumbers, addresses, custom)
                }
            },
            restore = {
                FormValues(it[0], it[1], it[2], it[3], it[4], it[5], it[6], it[7], it[8], it[9], it[10], it[11], it[12], it[13], it[14],
                    it[15], it[16], it[17], it[18], it[19], it[20])
            },
        )
    }
}

private val groupedDigits = Regex("[-+]?[0-9]{1,3}(\\p{Zs}[0-9]{3})+([.,][0-9]*)?")

/** A typed number in the form that the server reads. Spaces of any width go only from between groups of three digits. */
internal fun String.asAmount() = trim().let { text ->
    if (groupedDigits.matches(text)) text.filterNot { it.category == CharCategory.SPACE_SEPARATOR } else text
}.replace(',', '.')

/** Whether this can be sent as a price. [draft] marks a text that comes from a draft. */
internal fun String.isAmount(draft: Boolean = false) = isBlank() || asNumber(draft).isSentAmount()
private fun String.isSentAmount() = toBigDecimalOrNull()?.signum()?.let { it >= 0 } == true
private fun String.asDate() = runCatching { LocalDate.parse(trim().take(10)).toString() }.getOrDefault("")

@Composable
internal fun ItemEditor(
    id: String?, resumeDraft: String?, captured: List<StagedFile>, connectionScope: String, group: Group, connection: Connection,
    api: InventoryApi, places: List<Place>, areas: List<Area>, lookups: ItemLookups, lookupsChanged: () -> Unit, back: () -> Unit,
    takePhotos: (Int, (List<StagedFile>) -> Unit) -> Unit, done: (String) -> Unit, draftSaved: () -> Unit, openBatch: (String) -> Unit, area: String = "",
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var form by rememberSaveable(stateSaver = FormValues.Saver) { mutableStateOf(FormValues(currency = group.currency, area = area)) }
    // Prices as they came from the server; while they are unchanged the stored conversion stays valid.
    var original by rememberSaveable { mutableStateOf(listOf("", "", "")) }
    // The prices of a draft that nobody has changed in this form yet.
    var drafted by rememberSaveable { mutableStateOf(emptyList<String>()) }
    var suggested by rememberSaveable { mutableStateOf(emptyList<String>()) }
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
    var moreOpen by rememberSaveable { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    // While the chosen files are copied and converted. Without them the item is not saved.
    var staging by remember { mutableStateOf(false) }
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
    val customFields = lookups.fields + missingFields(lookups.fields, JSONObject(form.custom))
    fun custom() = customValues(lookups.fields, JSONObject(form.custom), group.currency)

    LaunchedEffect(id, resumeDraft, retries) {
        if (!loaded) {
            error = null
            attempt({ error = it }) {
                if (id != null) {
                    val item = api.item(group.slug, id)
                    form = FormValues(item.name, item.brand, item.model, item.serial, item.comments, item.areaId.orEmpty(), item.type,
                        item.count.toString(), item.purchasePrice, item.purchaseCurrency.ifBlank { group.currency }, item.currentPrice,
                        item.purchaseDate, item.warrantyExpiresAt, item.shortName, item.tags.joinToString("\n"), item.sellerId, item.warrantyNotes,
                        item.extraSerials.joinToString("\n"), item.partNumbers.joinToString("\n"), item.urls.joinToString("\n"),
                        item.customFields.toString())
                    revision = item.revision ?: 0
                } else if (resumeDraft != null) {
                    val draft = api.draft(group.slug, resumeDraft)
                    val values = draft.values
                    form = FormValues(values.text("name"), values.text("brand"), values.text("model"), values.text("serial_number"),
                        values.text("comments"), values.text("area_id"), values.text("type").ifBlank { form.type },
                        values.optInt("count", 1).toString(), values.text("original_price"),
                        values.text("original_price_currency").ifBlank { group.currency }, values.text("current_price"),
                        values.text("purchase_date"), values.text("warranty_expires_at"), values.text("short_name"),
                        values.strings("tags").joinToString("\n"), values.text("seller_id"), values.text("warranty_notes"),
                        values.strings("extra_serial_numbers").joinToString("\n"), values.strings("part_numbers").joinToString("\n"),
                        Wire.webAddresses(values).joinToString("\n"), (values.optJSONObject("custom_fields") ?: JSONObject()).toString())
                    drafted = listOf("price", "value")
                    draftRevision = draft.revision
                    draftValues = values.toString()
                }
                original = listOf(form.price, form.currency, form.value)
                purchaseOpen = listOf(form.price, form.value, form.purchased, form.warranty, form.seller).any(String::isNotBlank)
                moreOpen = form.hasMore
                loaded = true
                // A field or a choice can be newer than the list this app has read.
                val values = custom()
                if (values.keys().asSequence().any { id -> lookups.fields.none { it.id == id } } ||
                    lookups.fields.any { it.text("type") == "select" && it.problem(values) != null }) lookupsChanged()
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

    /** Loads again all that is missing, because the form can show an error in two places. */
    fun retry() {
        retries++
        if (lookups.fieldsFailure != null) lookupsChanged()
    }

    // A type can start the fields of the inventory with a value.
    var filledFor by rememberSaveable { mutableStateOf<String?>(null) }
    LaunchedEffect(loaded, form.type, itemTypes, lookups.fields) {
        if (!loaded) return@LaunchedEffect
        // An item or a draft that was opened keeps what it has until its type changes.
        if (filledFor == null && (id != null || resumeDraft != null)) filledFor = form.type
        val type = itemTypes.firstOrNull { it.slug == form.type } ?: return@LaunchedEffect
        if (filledFor == form.type || lookups.fields.isEmpty()) return@LaunchedEffect
        filledFor = form.type
        form = form.copy(custom = withDefaults(lookups.fields, type.id, custom()).toString())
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
        fun found(key: String) = values.strings(key).map(String::trim).filter(String::isNotBlank).distinctBy(String::lowercase)
        form = form.copy(
            short = pick("short_name", form.short) { it.takeRunes(40) },
            tags = (form.tags.lines() + found("tags").map { label ->
                lookups.tags.firstOrNull { it.text("label").equals(label, ignoreCase = true) }?.text("slug") ?: label
            }).filter(String::isNotBlank).distinct().joinToString("\n"),
            addresses = (form.addresses.lines() + found("urls")).filter(String::isNotBlank).distinct().joinToString("\n"),
        )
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
        drafted = drafted.filter { if (it == "price") next.price == form.price else next.value == form.value }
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
        files = files + staged.map { FormFile(it.file.path, it.title, it.mime, document = it.document) }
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
    val priceFits = form.price.isAmount("price" in drafted)
    val valueFits = form.value.isAmount("value" in drafted)
    val addressesValid = form.addresses.lines().all { it.isBlank() || it.isWebAddress() }
    val customValues = custom()
    // The first field that stops the item from being saved.
    val problem = when {
        form.name.isBlank() -> "name"
        savedItemId.isEmpty() && !promotionPending && itemTypes.none { it.slug == form.type } -> "type"
        quantity <= 0 -> "quantity"
        else -> customProblem(customFields, customValues) ?: when {
            !priceFits -> "price"
            form.price.isNotBlank() && form.currency.length != 3 -> "currency"
            !valueFits || needsValue -> "value"
            !addressesValid -> "addresses"
            else -> null
        }
    }
    var asked by remember { mutableStateOf<Asked?>(null) }

    fun fields() = ItemFields(form.name, form.brand, form.model, form.serial, form.notes, form.area.ifBlank { null },
        form.type.ifBlank { null }, form.quantity.toIntOrNull(), PurchaseFields(form.price.asNumber("price" in drafted), form.currency,
            form.value.asNumber("value" in drafted), form.purchased, form.warranty, keepConversion = pricesKept), form.more(custom()))
    fun baseValues() = JSONObject(draftValues)

    suspend fun attachAll(entity: String, draft: Boolean) {
        for (file in files) {
            var current = file
            if (current.uploaded.isEmpty()) {
                val local = File(current.path)
                if (!local.isFile) throw AppError(Failure.Storage)
                current = current.copy(uploaded = connection.upload(group.slug, local, current.title, current.mime).id)
                files = files.map { if (it == file) current else it }
            }
            api.attach(group.slug, current.uploaded, entity, current.staged.isPicture, if (draft) "draft" else "commodity")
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
                            Failure.Missing, Failure.InventoryDeleted, Failure.CurrencyChanging)) promotionPending = false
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
        fill = true,
        title = { ScreenTitle(stringResource(title)) }, back = ::closeEditor, close = true,
        actions = {
            if (loaded) Button(
                onClick = {
                    if (problem == null) save() else {
                        if (problem in setOf("price", "currency", "value")) purchaseOpen = true
                        if (problem == "addresses") moreOpen = true
                        if (problem == "type") picking = "type"
                        asked = Asked(problem)
                    }
                },
                modifier = Modifier.padding(end = 12.dp), enabled = enabled && !staging && (itemTypes.isNotEmpty() || problem != "type"),
            ) {
                Text(stringResource(if (busy) R.string.saving else if (partialSave || promotionPending) R.string.retry else R.string.save))
            }
        },
    ) { padding ->
        if (!loaded) {
            Box(Modifier.fillMaxSize().padding(padding), contentAlignment = Alignment.TopCenter) {
                if (error == null) CircularProgressIndicator(Modifier.padding(48.dp)) else FailureRow(error, ::retry)
            }
            return@AppScreen
        }
        CompositionLocalProvider(LocalAsked provides asked, scrollAbove(padding.calculateBottomPadding())) { Column(
            Modifier.fillMaxSize().padding(top = padding.calculateTopPadding()).imePadding(),
            horizontalAlignment = Alignment.CenterHorizontally) {
            if (busy || staging) LinearProgressIndicator(Modifier.fillMaxWidth())
            Column(
                Modifier.widthIn(max = 680.dp).fillMaxWidth().verticalScroll(rememberScrollState())
                    .padding(top = 8.dp, bottom = padding.calculateBottomPadding() + 24.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                FileStrip(files, enabled && !staging, ::remove) { picking = "file" }
                RecognitionNotice(recognition, recognitionFailure, products.size, { recognition = Recognition.Running }) { picking = "product" }
                if (error != null) Column(Modifier.padding(horizontal = 16.dp)) {
                    if (promotionPending) Text(stringResource(R.string.promotion_retry))
                    if (partialSave) Text(stringResource(R.string.upload_retry))
                    ErrorText(error)
                }
                Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    FormField(form.name, { edit(form.copy(name = it.takeRunes(255)), "name") }, R.string.item_name, editable,
                        "name" in suggested, Modifier.fillMaxWidth().focusWhenAsked("name"), capitalize = true,
                        problem = R.string.name_needed.takeIf { asked?.field == "name" && form.name.isBlank() })
                    FieldRow {
                        val type = itemTypes.firstOrNull { it.slug == form.type }
                        PickField(type?.let { itemTypeLabel(it) } ?: form.type, stringResource(R.string.filter_type), itemGlyph(form.type),
                            editable && itemTypes.isNotEmpty(), Modifier.weight(1f), "type" in suggested) { picking = "type" }
                        FormField(form.quantity, { edit(form.copy(quantity = it.filter(Char::isDigit).take(9)), "quantity") },
                            R.string.quantity_label, editable, false, Modifier.weight(0.55f).focusWhenAsked("quantity"), KeyboardType.Number,
                            problem = R.string.quantity_error.takeIf { quantity <= 0 })
                    }
                    if (typeError != null) FailureRow(typeError, ::retry)
                    PickField(areas.firstOrNull { it.id == form.area }?.let { areaName(it, places) }
                        ?: stringResource(if (form.area.isEmpty()) R.string.unassigned else R.string.area),
                        stringResource(R.string.area), Glyph.Place, editable) { picking = "area" }
                    FieldRow {
                        FormField(form.brand, { edit(form.copy(brand = it), "brand") }, R.string.brand, editable, "brand" in suggested,
                            Modifier.weight(1f), capitalize = true)
                        FormField(form.model, { edit(form.copy(model = it), "model") }, R.string.model, editable, "model" in suggested,
                            Modifier.weight(1f))
                    }
                    FormField(form.serial, { edit(form.copy(serial = it), "serial_number") }, R.string.serial_number, editable,
                        "serial_number" in suggested)
                    FormField(form.notes, { edit(form.copy(notes = it), "comments") }, R.string.notes, editable, "comments" in suggested,
                        lines = 3, capitalize = true)
                    PickField(form.tags.lines().filter(String::isNotBlank).joinToString(", ") { lookups.tagLabel(it) },
                        stringResource(R.string.web_tags), Glyph.Tag, editable) { picking = "tags" }
                    val itemType = itemTypes.firstOrNull { it.slug == form.type }
                    // Without the list the form cannot show the values it holds.
                    if (customValues.keys().asSequence().any { id -> lookups.fields.none { it.id == id } })
                        FailureRow(lookups.fieldsFailure, ::retry)
                    CustomInputs(customFields.filter { it.shownFor(itemType, customValues) }, JSONObject(form.custom), customValues,
                        group.currency, editable, api, group.slug) { edit(form.copy(custom = it.toString())) }
                }
                PurchaseSection(purchaseOpen, { purchaseOpen = !purchaseOpen }, form, suggested, editable, quantity > 1, priceFits, valueFits,
                    needsValue, group.currency, lookups.sellers.firstOrNull { it.id == form.seller }?.text("name").orEmpty(),
                    { picking = "seller" }, ::edit)
                MoreSection(moreOpen, { moreOpen = !moreOpen }, form, editable, addressesValid, ::edit)
                if (savedItemId.isBlank() && !promotionPending) OutlinedButton(
                    onClick = ::saveDraft, enabled = enabled && !staging && quantity > 0 && form.type.isNotBlank(),
                    modifier = Modifier.padding(horizontal = 16.dp).fillMaxWidth(),
                ) { Text(stringResource(R.string.save_draft)) }
            }
        } }
    }
    when (picking) {
        "type" -> ChoiceSheet(stringResource(R.string.filter_type), itemTypes.map { Choice(it.slug, itemTypeLabel(it), itemGlyph(it.slug)) },
            form.type, { picking = "" }) { edit(form.copy(type = it), "type"); picking = "" }
        "area" -> AreaSheet(areas, places, listOf(Choice("", stringResource(R.string.unassigned), Glyph.Unlink)), form.area,
            { picking = "" }) { edit(form.copy(area = it)); picking = "" }
        "tags" -> TagSheet(null, lookups.tags, form.tags.lines().filter(String::isNotBlank), rememberMutation(), { picking = "" }) { chosen, _ ->
            edit(form.copy(tags = chosen.joinToString("\n")))
            picking = ""
        }
        "seller" -> ChoiceSheet(stringResource(R.string.seller), listOf(Choice("", stringResource(R.string.no_seller), Glyph.Unlink)) +
            lookups.sellers.map { Choice(it.id, it.text("name"), Glyph.Store) } + Choice(NEW, stringResource(R.string.add_seller), Glyph.Add),
            form.seller, { picking = "" }) { key ->
            if (key == NEW) picking = "new-seller" else { edit(form.copy(seller = key)); picking = "" }
        }
        "new-seller" -> {
            val adding = rememberMutation()
            FormSheet(stringResource(R.string.add_seller), sellerLines, emptyMap(), adding, { picking = "" }) { values ->
                var created = ""
                adding.run({ edit(form.copy(seller = created)); picking = ""; lookupsChanged() }) {
                    created = api.saveRecord("sellers", null, JSONObject(values), "g", group.slug, "sellers").resource().getString("id")
                }
            }
        }
        "product" -> if (products.isNotEmpty()) ProductSheet(products, files.any { it.mime in batchTypes }, { picking = "" },
            { picking = ""; reviewAll() }) { use(it); picking = "" }
    }
    AttachMenu(
        picking == "file", { picking = "" }, group, api, savedItemId.ifBlank { draftId }, if (savedItemId.isBlank()) "draft" else "commodity",
        camera = { document -> takePhotos(10) { shots -> add(shots.map { it.copy(document = document) }) } }, picked = { chosen, photo ->
            scope.launch {
                staging = true
                var refused: Failure? = null
                val staged = stageFiles(context, connectionScope, chosen, photo) { refused = it }
                if (staged.isNotEmpty()) add(staged.map { it.copy(document = !photo) })
                error = refused
                staging = false
            }
        },
        existing = { file ->
            files = files + FormFile("", file.title, file.mime, file.id, document = !file.isPicture)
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
            Box(Modifier.animateItem(fadeInSpec = null)) { Shot(file.staged, 104.dp, if (enabled) { { remove(file) } } else null) }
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
    AppSheet(dismiss, stringResource(R.string.choose_product), busy = false) {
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
    open: Boolean, toggle: () -> Unit, form: FormValues, suggested: List<String>, enabled: Boolean, several: Boolean,
    priceFits: Boolean, valueFits: Boolean, needsValue: Boolean, groupCurrency: String, seller: String, pickSeller: () -> Unit,
    edit: (FormValues, String?) -> Unit,
) {
    Column(Modifier.animateContentSize()) {
        ListItem(
            headlineContent = { Text(stringResource(R.string.purchase_and_warranty)) },
            leadingContent = { GlyphIcon(Glyph.Receipt) },
            trailingContent = { GlyphIcon(Glyph.Down, Modifier.rotate(if (open) 180f else 0f)) },
            modifier = Modifier.clickable(onClick = toggle),
        )
        if (open) Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            FieldRow {
                FormField(form.price, { edit(form.copy(price = it.take(20)), "original_price") }, R.string.purchase_price, enabled,
                    "original_price" in suggested, Modifier.weight(1f).focusWhenAsked("price"), KeyboardType.Decimal,
                    problem = R.string.amount_error.takeUnless { priceFits }) { it.canBecome(valid = String::isAmount) }
                FormField(form.currency, { edit(form.copy(currency = it.filter(Char::isLetter).uppercase().take(3)), "original_price_currency") },
                    R.string.currency, enabled, false, Modifier.weight(0.5f).focusWhenAsked("currency"),
                    problem = R.string.currency_short.takeIf { form.price.isNotBlank() && form.currency.length != 3 })
            }
            FormField(form.value, { edit(form.copy(value = it.take(20)), null) }, R.string.current_value, enabled, false,
                Modifier.fillMaxWidth().focusWhenAsked("value"), KeyboardType.Decimal, suffix = groupCurrency, detail = groupCurrency,
                problem = if (valueFits) R.string.value_needed.takeIf { needsValue } else R.string.amount_error) {
                it.canBecome(valid = String::isAmount)
            }
            DateField(form.purchased, R.string.purchase_date, enabled, suggested = "purchase_date" in suggested) {
                edit(form.copy(purchased = it), "purchase_date")
            }
            PickField(seller, stringResource(R.string.seller), Glyph.Store, enabled, open = pickSeller)
            if (!several) DateField(form.warranty, R.string.warranty_end, enabled, suggested = "warranty_expires_at" in suggested) {
                edit(form.copy(warranty = it), "warranty_expires_at")
            }
            if (!several && form.warranty.isNotBlank()) FormField(form.warrantyNotes, { edit(form.copy(warrantyNotes = it.takeRunes(1000)), null) },
                R.string.warranty_notes, enabled, false, lines = 2, capitalize = true)
        }
    }
}

@Composable
private fun MoreSection(
    open: Boolean, toggle: () -> Unit, form: FormValues, enabled: Boolean, addressesValid: Boolean, edit: (FormValues, String?) -> Unit,
) {
    Column(Modifier.animateContentSize()) {
        ListItem(
            headlineContent = { Text(stringResource(R.string.more_fields)) },
            leadingContent = { GlyphIcon(Glyph.List) },
            trailingContent = { GlyphIcon(Glyph.Down, Modifier.rotate(if (open) 180f else 0f)) },
            modifier = Modifier.clickable(onClick = toggle),
        )
        if (open) Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            FormField(form.short, { edit(form.copy(short = it.takeRunes(40)), null) }, R.string.short_name, enabled, false, capitalize = true)
            FormField(form.moreSerials, { edit(form.copy(moreSerials = it), null) }, R.string.more_serials, enabled, false, lines = 2, hint = R.string.one_per_line)
            FormField(form.partNumbers, { edit(form.copy(partNumbers = it), null) }, R.string.part_numbers, enabled, false, lines = 2, hint = R.string.one_per_line)
            FormField(form.addresses, { edit(form.copy(addresses = it), null) }, R.string.web_addresses, enabled, false,
                Modifier.fillMaxWidth().focusWhenAsked("addresses"), lines = 2, keyboard = KeyboardType.Uri, hint = R.string.one_per_line,
                problem = R.string.web_address_error.takeIf { !addressesValid }) { text ->
                text.lines().all { it.isBlank() || it.canBecome(valid = String::isWebAddress) }
            }
        }
    }
}

private const val NEW = "new"

/** Scrolls a field that gets the focus to where the bar of this [height] at the bottom does not cover it. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun scrollAbove(height: Dp): ProvidedValue<BringIntoViewSpec> {
    val covered = with(LocalDensity.current) { (height + 12.dp).toPx() }
    return LocalBringIntoViewSpec provides remember(covered) {
        object : BringIntoViewSpec {
            override fun calculateScrollDistance(offset: Float, size: Float, containerSize: Float) =
                super.calculateScrollDistance(offset, size, containerSize - covered)
        }
    }
}

/** A field belongs to the types it names. One without types, or one that already has a value, is always shown. */
private fun Record.shownFor(type: ItemType?, values: JSONObject): Boolean {
    val types = this.values.optJSONArray("templates")?.objects().orEmpty().map { it.text("item_type_id") }
    return types.isEmpty() || type?.id in types || !values.isNull(id)
}

/** The most that the server takes for a field of this type: digits before and after the decimal point, or characters. */
internal fun limitsOf(type: String): List<Int> = when (type) {
    "number" -> listOf(15, 10)
    "money" -> listOf(13, 2)
    "text" -> listOf(200)
    "long_text" -> listOf(10_000)
    "url" -> listOf(2048)
    else -> emptyList()
}

private fun Record.options() = values.optJSONArray("options")?.objects().orEmpty()

/** The text under a field of the inventory's own whose value does not fit, or null. The server gets the [values] as they are here. */
internal fun Record.problem(values: JSONObject): Int? {
    if (values.isNull(id)) return null
    val type = text("type")
    val value = values.text(id)
    fun digits(text: String): Int? {
        val number = text.toBigDecimalOrNull()?.stripTrailingZeros() ?: return R.string.amount_error
        val (whole, decimals) = limitsOf(type)
        return R.string.digits_error.takeIf { number.scale() > decimals || number.precision() - number.scale() > whole }
    }
    fun length(text: String) = R.string.length_error.takeIf { text.codePointCount(0, text.length) > limitsOf(type).single() }
    return when (type) {
        // The spaces around a text do not count, those of a long text do.
        "text" -> length(value.trim())
        "long_text" -> length(value)
        "url" -> if (value.isWebAddress()) length(value.trim()) else R.string.web_address_error
        "number" -> digits(value)
        "money" -> values.optJSONObject(id).let { money ->
            digits(money?.text("amount").orEmpty()) ?: R.string.currency_short.takeIf { money?.text("currency")?.length != 3 }
        }
        "date" -> R.string.choice_error.takeUnless { runCatching { LocalDate.parse(value).year in 1..9999 }.getOrDefault(false) }
        "boolean" -> R.string.choice_error.takeUnless { values.opt(id) is Boolean }
        "select" -> R.string.choice_error.takeUnless { options().any { it.text("id") == value } }
        else -> null
    }
}

/** Whether typing on can still make the text of this field valid. */
internal fun Record.canBecomeValid(typed: String): Boolean =
    typed.canBecome { problem(obj(id to customValue(text("type"), it, "AAA"))) == null }

internal fun customValid(fields: List<Record>, values: JSONObject): Boolean = customProblem(fields, values) == null

/** The first input of the inventory's own fields whose value does not fit. */
private fun customProblem(fields: List<Record>, values: JSONObject): String? = fields.firstNotNullOfOrNull { field ->
    field.problem(values)?.let { if (it == R.string.currency_short) currencyOf(field.id) else field.id }
}

/** The name of the input for the currency of a money field. */
private fun currencyOf(field: String) = "$field.currency"

/** One comma between up to three digits and three more can separate thousands as well as decimals. */
private val unclearComma = Regex("[-+]?[1-9][0-9]{0,2},[0-9]{3}")

/** A text that is no number stays as it is, so that the person can correct it. So does one in a [draft] that can mean two numbers. */
internal fun String.asNumber(draft: Boolean) =
    asAmount().takeIf { it.toBigDecimalOrNull() != null && !(draft && unclearComma.matches(trim())) } ?: this

/** What the server gets for the text [typed] into a field of this [type], or found in a [draft]. A null clears the value. */
internal fun customValue(type: String, typed: String, currency: String, draft: Boolean = false): Any? = when {
    typed.isBlank() -> null
    type == "money" -> obj("amount" to typed.asNumber(draft), "currency" to currency.ifBlank { null })
    type == "number" -> typed.asNumber(draft)
    else -> typed
}

/** The key of a number or an amount as it was written in this form. It stays so until it is saved, because "1 2" can become "1 200". */
private const val TYPED = "typed"

/** Marks an amount that comes from a draft while the person has changed only its currency. */
private const val DRAFTED = "drafted"

/** What the form holds for an amount after a change of its currency. [held] is what it held before. */
internal fun withCurrency(held: JSONObject?, amount: String, currency: String): JSONObject =
    obj(TYPED to amount, "currency" to currency, DRAFTED to (held?.has(TYPED) != true || held.optBoolean(DRAFTED)))

/**
 * Stands in for the [fields] that the form has typed values for and that are not in the list, because it is still loading or could not be
 * loaded. Only numbers and amounts are held as they were typed.
 */
internal fun missingFields(fields: List<Record>, held: JSONObject): List<Record> =
    held.keys().asSequence().filter { id -> held.optJSONObject(id)?.has(TYPED) == true && fields.none { it.id == id } }.map { id ->
        Record.of(obj("id" to id, "type" to if (held.getJSONObject(id).has("currency")) "money" else "number"))
    }.toList()

/**
 * The values of the form as the server gets them. The web form saves the text of an input with a currency, {value, currency}, in a draft, and
 * nobody checks a draft. A text that does not fit its field stays, and so does the value of a field that is not among [fields], unless it was
 * typed in this form.
 */
internal fun customValues(fields: List<Record>, values: JSONObject, currency: String): JSONObject = JSONObject(values.toString()).apply {
    (fields + missingFields(fields, values)).filter { !isNull(it.id) }.forEach { field ->
        val held = get(field.id)
        val entry = held as? JSONObject ?: obj("value" to held)
        val key = listOf(TYPED, "value", "amount").firstOrNull(entry::has)
        val type = field.text("type")
        // An item can have an empty text. For the other types a blank text is no value.
        if (key == null || held is JSONArray || (held as? String)?.isBlank() == true && type in setOf("text", "long_text")) return@forEach
        // Android writes a large number with an exponent.
        val text = (entry.opt(key) as? Number)?.toString()?.toBigDecimalOrNull()?.toPlainString() ?: entry.text(key)
        val flag = if (type == "boolean") text.toBooleanStrictOrNull() else null
        // The web form names no currency until somebody chooses one. Here an empty one has been cleared.
        val code = entry.text("currency").ifBlank { if (key == "value" || !entry.has("currency")) currency else "" }
        val draft = key != TYPED || entry.optBoolean(DRAFTED)
        put(field.id, flag ?: customValue(type, text, code, draft) ?: JSONObject.NULL)
    }
}

/** The fields the inventory defines itself, with the control that fits their type. [held] is what the form holds, [values] what the server gets. */
@Composable
private fun CustomInputs(
    fields: List<Record>, held: JSONObject, values: JSONObject, currency: String, enabled: Boolean, api: InventoryApi, group: String,
    change: (JSONObject) -> Unit,
) {
    var choosing by rememberSaveable { mutableStateOf("") }
    fields.forEach { field ->
        val value = values.text(field.id)
        // A null clears the value on the server; a missing key leaves it as it is.
        fun set(next: Any?) = change(JSONObject(held.toString()).put(field.id, next ?: JSONObject.NULL))
        val name = field.text("name").ifBlank { stringResource(R.string.web_custom_fields) }
        val type = field.text("type")
        val typed = held.optJSONObject(field.id)?.takeIf { it.has(TYPED) }
        val problem = field.problem(values)
        val support = problem?.let { stringResource(it, *limitsOf(type).toTypedArray()) }
        val modifier = Modifier.fillMaxWidth().focusWhenAsked(field.id)
        when (type) {
            "date" -> DateField(value, R.string.status_date, enabled, modifier, name = name, problem = support) { set(it.ifBlank { null }) }
            "boolean" -> PickField(when (value) {
                "true" -> stringResource(R.string.yes)
                "false" -> stringResource(R.string.no)
                else -> value
            }, name, Glyph.Fields, enabled, modifier, problem = support) { choosing = field.id }
            "select" -> PickField(field.options().firstOrNull { it.text("id") == value }?.text("label") ?: value,
                name, Glyph.Fields, enabled, modifier, problem = support) { choosing = field.id }
            "item_link" -> LinkedItemField(value, name, enabled, api, group) { choosing = field.id }
            "money" -> {
                val money = values.optJSONObject(field.id)
                FieldRow {
                    val amount = (typed?.text(TYPED) ?: money?.text("amount")).orEmpty()
                    val code = typed?.text("currency") ?: money?.text("currency") ?: currency
                    val short = problem == R.string.currency_short
                    FormInput(amount, name, enabled, KeyboardType.Decimal, Modifier.weight(1f).focusWhenAsked(field.id), support.takeUnless { short },
                        field::canBecomeValid) {
                        set(obj(TYPED to it, "currency" to code))
                    }
                    FormInput(code, stringResource(R.string.currency), enabled && amount.isNotBlank(), KeyboardType.Text,
                        Modifier.weight(0.5f).focusWhenAsked(currencyOf(field.id)), support.takeIf { short }) {
                        set(withCurrency(held.optJSONObject(field.id), amount, it.filter(Char::isLetter).uppercase().take(3)))
                    }
                }
            }
            "number" -> FormInput(typed?.text(TYPED) ?: value, name, enabled, KeyboardType.Decimal, modifier, support, field::canBecomeValid) {
                set(obj(TYPED to it))
            }
            else -> FormInput(value, name, enabled, if (type == "url") KeyboardType.Uri else KeyboardType.Text, modifier, support,
                field::canBecomeValid, lines = if (type == "long_text") 3 else 1) { set(it.ifBlank { null }) }
        }
        if (choosing == field.id) {
            val none = Choice("", stringResource(R.string.no_value), Glyph.Unlink)
            when (type) {
                "item_link" -> ItemPickSheet(api, group, { choosing = "" }) { set(it?.id); choosing = "" }
                "boolean" -> ChoiceSheet(name, listOf(none, Choice("true", stringResource(R.string.yes)), Choice("false", stringResource(R.string.no))),
                    value, { choosing = "" }) { set(it.ifBlank { null }?.toBooleanStrict()); choosing = "" }
                else -> ChoiceSheet(name, listOf(none) + field.options().map { Choice(it.text("id"), it.text("label")) },
                    value, { choosing = "" }) { set(it.ifBlank { null }); choosing = "" }
            }
        }
    }
}

@Composable
private fun FormInput(
    value: String, name: String, enabled: Boolean, keyboard: KeyboardType, modifier: Modifier, problem: String?,
    canBecomeValid: (String) -> Boolean = { true }, lines: Int = 1, change: (String) -> Unit,
) {
    val field = remember { MutableInteractionSource() }
    val shown = shownProblem(problem, field) { canBecomeValid(value) }
    OutlinedTextField(value, change, modifier, enabled = enabled, label = { Text(name, maxLines = 1) }, singleLine = lines == 1, minLines = lines,
        isError = shown != null, supportingText = shown?.let { { Text(it) } }, interactionSource = field, shape = MaterialTheme.shapes.medium,
        keyboardOptions = KeyboardOptions(keyboardType = keyboard))
}

@Composable
private fun LinkedItemField(id: String, name: String, enabled: Boolean, api: InventoryApi, group: String, open: () -> Unit) {
    val title by produceState("", id) { value = ""; if (id.isNotBlank()) attempt({}) { value = api.item(group, id).name } }
    PickField(if (id.isBlank()) "" else title.ifBlank { "…" }, name, Glyph.Link, enabled, open = open)
}

/** Finds one item by name. A blank answer takes the link off. */
@Composable
internal fun ItemPickSheet(
    api: InventoryApi, group: String, close: () -> Unit, optional: Boolean = true, choose: (Item?) -> Unit,
) {
    var search by rememberSaveable { mutableStateOf("") }
    val list = rememberPaged(api, search, reload = 0, key = Item::id, wait = if (search.isBlank()) 0 else 250) { page -> api.items(group, search, page = page) }
    AppSheet(close, stringResource(R.string.choose_item), busy = false) {
        OutlinedTextField(search, { search = it }, Modifier.fillMaxWidth().padding(horizontal = 24.dp), singleLine = true,
            label = { Text(stringResource(R.string.search)) }, shape = MaterialTheme.shapes.medium)
        androidx.compose.foundation.lazy.LazyColumn(Modifier.weight(1f, fill = false)) {
            if (optional) item { SheetAction(Glyph.Unlink, stringResource(R.string.no_value)) { choose(null) } }
            paged(list, Item::id, { EmptyInventory(Glyph.Box, stringResource(R.string.no_items)) }) { item ->
                ListItem(
                    headlineContent = { Text(item.name) }, supportingContent = item.asset.ifBlank { null }?.let { { Text(it) } },
                    leadingContent = { Thumbnail(LocalPhotos.current?.rememberCover(item.cover, CoverSize.Row), itemGlyph(item.type), 48.dp) },
                    modifier = Modifier.clickable { choose(item) }.padding(horizontal = 8.dp),
                    colors = ListItemDefaults.colors(containerColor = Color.Transparent),
                )
            }
        }
    }
}

@Composable
private fun FormField(
    value: String, change: (String) -> Unit, label: Int, enabled: Boolean, suggested: Boolean, modifier: Modifier = Modifier.fillMaxWidth(),
    keyboard: KeyboardType = KeyboardType.Text, lines: Int = 1, capitalize: Boolean = false, suffix: String? = null, problem: Int? = null,
    hint: Int? = null, detail: String = "", canBecomeValid: (String) -> Boolean = { true },
) {
    val field = remember { MutableInteractionSource() }
    val shown = shownProblem(problem, field) { canBecomeValid(value) }
    OutlinedTextField(
        value, change, modifier, enabled = enabled, label = { Text(stringResource(label), maxLines = 1) }, singleLine = lines == 1, minLines = lines,
        isError = shown != null, supportingText = (shown ?: hint)?.let { { Text(stringResource(it, detail)) } }, suffix = suffix?.let { { Text(it) } },
        trailingIcon = if (suggested) { { SuggestionMark() } } else null, interactionSource = field, shape = MaterialTheme.shapes.medium,
        keyboardOptions = KeyboardOptions(keyboardType = keyboard,
            capitalization = if (capitalize) KeyboardCapitalization.Sentences else KeyboardCapitalization.None),
    )
}

@Composable
private fun SuggestionMark() = GlyphIcon(Glyph.Sparkle, Modifier.size(18.dp), stringResource(R.string.suggested),
    MaterialTheme.colorScheme.primary)

/** Fields or buttons side by side, or below each other when the text is large. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun FieldRow(content: @Composable RowScope.() -> Unit) {
    val gap = Arrangement.spacedBy(12.dp)
    if (LocalDensity.current.largeText) FlowRow(verticalArrangement = gap, maxItemsInEachRow = 1) { content() }
    else Row(horizontalArrangement = gap, content = content)
}

/** Looks like the text fields around it and opens a sheet. */
@Composable
internal fun PickField(
    value: String, label: String, glyph: Glyph, enabled: Boolean, modifier: Modifier = Modifier.fillMaxWidth(), suggested: Boolean = false,
    problem: String? = null, open: () -> Unit,
) {
    val presses = remember { MutableInteractionSource() }
    val latest by rememberUpdatedState(open)
    LaunchedEffect(presses) { presses.interactions.collect { if (it is PressInteraction.Release) latest() } }
    OutlinedTextField(
        value, {}, modifier, enabled = enabled, readOnly = true, singleLine = true, label = { Text(label, maxLines = 1) },
        isError = problem != null, supportingText = problem?.let { { Text(it) } },
        leadingIcon = { GlyphIcon(glyph) }, trailingIcon = { if (suggested) SuggestionMark() else GlyphIcon(Glyph.Down) },
        interactionSource = presses, shape = MaterialTheme.shapes.medium,
    )
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun DateField(value: String, label: Int, enabled: Boolean, modifier: Modifier = Modifier, suggested: Boolean = false, required: Boolean = false,
    name: String? = null, problem: String? = null, change: (String) -> Unit) {
    var open by rememberSaveable { mutableStateOf(false) }
    PickField(value.takeIf(String::isNotBlank)?.let { trackingDate(it) }.orEmpty(), name ?: stringResource(label), Glyph.Calendar, enabled,
        modifier.fillMaxWidth(), suggested, problem) { open = true }
    if (open) {
        val state = rememberDatePickerState(runCatching { LocalDate.parse(value) }.getOrElse { LocalDate.now() }
            .atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli())
        DatePickerDialog(
            onDismissRequest = { open = false },
            confirmButton = {
                TextButton(enabled = state.selectedDateMillis != null, onClick = {
                    state.selectedDateMillis?.let { change(Instant.ofEpochMilli(it).atOffset(ZoneOffset.UTC).toLocalDate().toString()) }
                    open = false
                }) { Text(stringResource(android.R.string.ok)) }
            },
            dismissButton = {
                if (value.isNotBlank() && !required) TextButton(onClick = { change(""); open = false }) { Text(stringResource(R.string.clear)) }
                TextButton(onClick = { open = false }) { Text(stringResource(R.string.cancel)) }
            },
        ) { DatePicker(state) }
    }
}

@Composable
internal fun itemTypeLabel(type: ItemType): String = typeName(LocalContext.current, type)
