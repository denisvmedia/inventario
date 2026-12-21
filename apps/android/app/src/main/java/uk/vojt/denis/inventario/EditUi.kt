package uk.vojt.denis.inventario

import android.Manifest
import android.content.pm.PackageManager
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.File
import java.util.UUID

@Composable
internal fun ItemEditor(
    id: String?, connectionScope: String, group: Group, connection: Connection, api: InventoryApi,
    places: List<Place>, areas: List<Area>, back: () -> Unit, done: (String) -> Unit,
    resumeDraft: String? = null, afterDraftSaved: () -> Unit,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var name by rememberSaveable { mutableStateOf("") }
    var brand by rememberSaveable { mutableStateOf("") }
    var model by rememberSaveable { mutableStateOf("") }
    var serial by rememberSaveable { mutableStateOf("") }
    var notes by rememberSaveable { mutableStateOf("") }
    var area by rememberSaveable { mutableStateOf("") }
    var selectedType by rememberSaveable { mutableStateOf("") }
    var quantity by rememberSaveable { mutableStateOf("1") }
    var itemTypes by remember { mutableStateOf<List<ItemType>>(emptyList()) }
    var typeError by remember { mutableStateOf<Failure?>(null) }
    var pickingType by rememberSaveable { mutableStateOf(false) }
    var dirty by rememberSaveable { mutableStateOf(false) }
    var loaded by rememberSaveable { mutableStateOf(id == null && resumeDraft == null) }
    var revision by rememberSaveable { mutableLongStateOf(0) }
    var retries by remember { mutableIntStateOf(0) }
    var pickingArea by rememberSaveable { mutableStateOf(false) }
    var selecting by rememberSaveable { mutableStateOf(false) }
    var choosingExisting by rememberSaveable { mutableStateOf(false) }
    var discard by rememberSaveable { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var preparing by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<Failure?>(null) }
    val clientKey = rememberSaveable { UUID.randomUUID().toString() }
    val promotionKey = rememberSaveable { UUID.randomUUID().toString() }
    var promotionPending by rememberSaveable { mutableStateOf(false) }
    var draftId by rememberSaveable { mutableStateOf(resumeDraft.orEmpty()) }
    var draftRevision by rememberSaveable { mutableLongStateOf(0) }
    var draftValues by rememberSaveable { mutableStateOf("{}") }
    var savedItemId by rememberSaveable { mutableStateOf(id.orEmpty()) }
    var savedValues by rememberSaveable { mutableStateOf(false) }
    var filePath by rememberSaveable { mutableStateOf("") }
    var fileName by rememberSaveable { mutableStateOf("") }
    var fileMime by rememberSaveable { mutableStateOf("") }
    var fileIsImage by rememberSaveable { mutableStateOf(false) }
    var uploadedId by rememberSaveable { mutableStateOf("") }
    var pendingCapture by rememberSaveable { mutableStateOf("") }
    val partialSave = savedValues && fileName.isNotEmpty() && error != null

    LaunchedEffect(id, resumeDraft, retries) {
        if (!loaded) {
            error = null
            attempt({ error = it }) {
                if (id != null) {
                    val item = api.item(group.slug, id)
                    name = item.name
                    brand = item.brand
                    model = item.model
                    serial = item.serial
                    notes = item.comments
                    area = item.areaId.orEmpty()
                    selectedType = item.type
                    quantity = item.count.toString()
                    revision = item.revision ?: 0
                } else if (resumeDraft != null) {
                    val draft = api.draft(group.slug, resumeDraft)
                    val values = draft.values
                    name = values.text("name")
                    brand = values.text("brand")
                    model = values.text("model")
                    serial = values.text("serial_number")
                    notes = values.text("comments")
                    area = values.text("area_id")
                    selectedType = values.text("type").ifBlank { selectedType }
                    quantity = values.optInt("count", 1).toString()
                    draftRevision = draft.revision
                    draftValues = values.toString()
                }
                loaded = true
            }
        }
    }

    LaunchedEffect(id, retries) {
        typeError = null
        attempt({ typeError = it }) {
            itemTypes = api.itemTypes(group.slug)
            if (id == null && !promotionPending && itemTypes.none { it.slug == selectedType }) {
                selectedType = (itemTypes.firstOrNull { it.slug == "other" } ?: itemTypes.firstOrNull())?.slug.orEmpty()
            }
            if (itemTypes.isEmpty()) typeError = Failure.Unexpected
        }
    }

    fun changed() { dirty = true; savedValues = false }
    fun clearFile() {
        if (filePath.isNotEmpty()) File(filePath).delete()
        filePath = ""
        fileName = ""
        fileMime = ""
        fileIsImage = false
        uploadedId = ""
    }
    fun accept(staged: StagedFile, asImage: Boolean) {
        clearFile()
        filePath = staged.file.path
        fileName = staged.title
        fileMime = staged.mime
        fileIsImage = asImage
        dirty = true
        error = null
    }
    fun stage(uri: android.net.Uri?, asImage: Boolean) {
        if (uri == null) return
        preparing = true
        scope.launch {
            try { attempt({ error = it }) { accept(stageFile(context, connectionScope, uri, asPhoto = asImage), asImage) } }
            finally { preparing = false }
        }
    }

    val photoPicker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { stage(it, true) }
    val documentPicker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { stage(it, false) }
    val camera = rememberLauncherForActivityResult(ActivityResultContracts.TakePicture()) { success ->
        val file = pendingCapture.takeIf(String::isNotBlank)?.let(::File)
        pendingCapture = ""
        if (file != null && success && file.length() > 0) accept(StagedFile(file, defaultPhotoName(context, "image/jpeg"), "image/jpeg"), true)
        else file?.delete()
    }
    fun takePhoto() {
        try {
            val file = File.createTempFile("photo-", ".jpg", captureDirectory(context, connectionScope))
            pendingCapture = file.path
            camera.launch(localUri(context, file))
        } catch (_: Exception) {
            pendingCapture.takeIf(String::isNotBlank)?.let(::File)?.delete()
            pendingCapture = ""
            error = Failure.Camera
        }
    }
    val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (granted) takePhoto() else error = Failure.Camera
    }

    fun closeEditor() {
        if (!busy && !preparing) {
            if (dirty || filePath.isNotEmpty()) discard = true else back()
        }
    }
    BackHandler(enabled = busy || preparing || dirty || filePath.isNotEmpty(), onBack = ::closeEditor)

    fun formFields() = ItemFields(name, brand, model, serial, notes, area.ifBlank { null },
        selectedType.ifBlank { null }, quantity.toIntOrNull())

    suspend fun attachSelected(entity: String, draft: Boolean) {
        if (filePath.isBlank() && uploadedId.isBlank()) return
        if (uploadedId.isEmpty()) {
            val file = File(filePath)
            if (!file.isFile) throw AppError(Failure.Storage)
            uploadedId = connection.upload(group.slug, file, fileName, fileMime).id
        }
        api.attach(group.slug, uploadedId, entity, fileIsImage, draft = draft)
        clearFile()
    }

    fun saveDraft() {
        error = null
        busy = true
        val fields = formFields()
        scope.launch {
            try {
                attempt({ error = it }) {
                    val draft = if (draftId.isBlank()) api.createDraft(group.slug, clientKey, fields, selectedType)
                    else api.updateDraft(group.slug, Draft(draftId, draftRevision, JSONObject(draftValues)), fields, selectedType)
                    draftId = draft.id
                    draftRevision = draft.revision
                    draftValues = draft.values.toString()
                    attachSelected(draft.id, draft = true)
                    dirty = false
                    afterDraftSaved()
                }
            } finally { busy = false }
        }
    }

    fun save() {
        error = null
        busy = true
        val fields = formFields()
        scope.launch {
            try {
                var completed = false
                attempt({ error = it }) {
                    if (!savedValues) {
                        val item = if (savedItemId.isEmpty()) {
                            if (draftId.isEmpty()) {
                                val created = api.createDraft(group.slug, clientKey, fields, selectedType)
                                draftId = created.id
                                draftRevision = created.revision
                                draftValues = created.values.toString()
                            }
                            promotionPending = true
                            try {
                                api.promote(group, Draft(draftId, draftRevision, JSONObject(draftValues)),
                                    promotionKey, fields, selectedType)
                                    .also { promotionPending = false }
                            } catch (rejected: AppError) {
                                if (rejected.failure in setOf(Failure.InvalidFields, Failure.Forbidden,
                                        Failure.Conflict, Failure.RateLimited, Failure.Missing)) {
                                    promotionPending = false
                                }
                                throw rejected
                            }
                        } else api.update(group.slug, savedItemId, revision.takeIf { it > 0 }, fields)
                        savedItemId = item.id
                        revision = item.revision ?: 0
                        savedValues = true
                    }
                    attachSelected(savedItemId, draft = false)
                    dirty = false
                    completed = true
                }
                if (completed) withContext(Dispatchers.Main.immediate) { done(savedItemId) }
            } finally { busy = false }
        }
    }

    if (!loaded && error == null) {
        Loading()
        return
    }
    Box(Modifier.fillMaxSize().imePadding(), contentAlignment = Alignment.TopCenter) {
        Column(
            Modifier.widthIn(max = 680.dp).fillMaxWidth().verticalScroll(rememberScrollState()).padding(20.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            if (!loaded) {
                ErrorText(error)
                TextButton(onClick = { retries++ }) { Text(stringResource(R.string.retry)) }
                TextButton(onClick = back) { Text(stringResource(R.string.cancel)) }
                return@Column
            }
            val enabled = !busy && !preparing
            val editable = enabled && !promotionPending
            OutlinedTextField(name, { name = it.takeRunes(255); changed() }, singleLine = true,
                modifier = Modifier.fillMaxWidth(), enabled = editable, label = { Text(stringResource(R.string.item_name)) })
            run {
                Box {
                    val current = itemTypes.firstOrNull { it.slug == selectedType }
                    OutlinedButton(enabled = editable && itemTypes.isNotEmpty(), onClick = { pickingType = true }) {
                        GlyphIcon(itemGlyph(selectedType), Modifier.size(19.dp))
                        Spacer(Modifier.width(8.dp))
                        val label = current?.let { itemTypeLabel(it) }
                            ?: selectedType.ifBlank { stringResource(R.string.loading) }
                        Text(stringResource(R.string.item_type_value, label))
                    }
                    DropdownMenu(
                        expanded = pickingType, onDismissRequest = { pickingType = false },
                        modifier = Modifier.heightIn(max = 320.dp),
                    ) {
                        itemTypes.forEach { type ->
                            DropdownMenuItem(text = { Text(itemTypeLabel(type)) }, onClick = {
                                selectedType = type.slug
                                pickingType = false
                                changed()
                            })
                        }
                    }
                }
                if (typeError != null) {
                    ErrorText(typeError)
                    TextButton(onClick = { retries++ }) { Text(stringResource(R.string.retry)) }
                }
            }
            val validQuantity = (quantity.toIntOrNull() ?: 0) > 0
            OutlinedTextField(
                quantity, { quantity = it.filter(Char::isDigit).take(9); changed() },
                singleLine = true, enabled = editable, modifier = Modifier.fillMaxWidth(),
                label = { Text(stringResource(R.string.quantity_label)) },
                isError = !validQuantity,
                supportingText = if (validQuantity) null else { { Text(stringResource(R.string.quantity_error)) } },
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
            )
            OutlinedButton(enabled = editable, onClick = { pickingArea = true }) {
                GlyphIcon(Glyph.Place, Modifier.size(19.dp))
                Spacer(Modifier.width(8.dp))
                Text(areas.firstOrNull { it.id == area }?.let { a ->
                    places.firstOrNull { it.id == a.locationId }?.name?.let { "$it / ${a.name}" } ?: a.name
                } ?: stringResource(if (area.isEmpty()) R.string.unassigned else R.string.area))
            }
            OutlinedTextField(brand, { brand = it; changed() }, singleLine = true,
                modifier = Modifier.fillMaxWidth(), enabled = editable, label = { Text(stringResource(R.string.brand)) })
            OutlinedTextField(model, { model = it; changed() }, singleLine = true,
                modifier = Modifier.fillMaxWidth(), enabled = editable, label = { Text(stringResource(R.string.model)) })
            OutlinedTextField(serial, { serial = it; changed() }, singleLine = true,
                modifier = Modifier.fillMaxWidth(), enabled = editable, label = { Text(stringResource(R.string.serial_number)) })
            OutlinedTextField(notes, { notes = it; changed() }, minLines = 2,
                modifier = Modifier.fillMaxWidth(), enabled = editable, label = { Text(stringResource(R.string.notes)) })
            if (fileName.isBlank()) Surface(
                onClick = { selecting = true }, enabled = enabled, modifier = Modifier.fillMaxWidth(),
                shape = MaterialTheme.shapes.large, color = MaterialTheme.colorScheme.secondaryContainer,
            ) {
                Row(Modifier.padding(13.dp), horizontalArrangement = Arrangement.spacedBy(12.dp),
                    verticalAlignment = Alignment.CenterVertically) {
                    GlyphTile(Glyph.Attach)
                    Text(stringResource(R.string.attach_file), Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
                    GlyphIcon(Glyph.Chevron, Modifier.size(18.dp))
                }
            } else Surface(
                Modifier.fillMaxWidth(), shape = MaterialTheme.shapes.large,
                color = MaterialTheme.colorScheme.surfaceContainer,
            ) {
                Row(Modifier.padding(12.dp), horizontalArrangement = Arrangement.spacedBy(12.dp),
                    verticalAlignment = Alignment.CenterVertically) {
                    GlyphTile(if (fileIsImage) Glyph.Photo else Glyph.Document)
                    Column(Modifier.weight(1f)) {
                        Text(fileName, style = MaterialTheme.typography.titleMedium)
                        TextButton(enabled = enabled, onClick = ::clearFile) { Text(stringResource(R.string.remove_file)) }
                    }
                }
            }
            if (promotionPending && !busy) Text(stringResource(R.string.promotion_retry))
            if (partialSave) Text(stringResource(R.string.upload_retry), style = MaterialTheme.typography.bodyMedium)
            ErrorText(error)
            if (!enabled) LinearProgressIndicator(Modifier.fillMaxWidth())
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Button(
                    enabled = enabled && name.isNotBlank() && validQuantity &&
                        (savedItemId.isNotEmpty() || promotionPending || itemTypes.any { it.slug == selectedType }),
                    onClick = ::save,
                ) {
                    Text(stringResource(if (busy) R.string.saving else if (partialSave || promotionPending) R.string.retry else R.string.save))
                }
                TextButton(enabled = enabled, onClick = ::closeEditor) { Text(stringResource(R.string.cancel)) }
            }
            if (savedItemId.isBlank() && !promotionPending) TextButton(
                enabled = enabled && validQuantity && selectedType.isNotBlank(),
                onClick = ::saveDraft,
            ) { Text(stringResource(R.string.save_draft)) }
        }
    }
    if (pickingArea) AreaDialog(areas, places, stringResource(R.string.unassigned), {
        area = it; pickingArea = false; changed()
    }, dismiss = { pickingArea = false })
    if (selecting) AlertDialog(
        onDismissRequest = { selecting = false },
        title = { Text(stringResource(R.string.attach_file)) },
        text = {
            Column {
                TextButton(onClick = {
                    selecting = false
                    if (ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED)
                        takePhoto()
                    else permission.launch(Manifest.permission.CAMERA)
                }) {
                    GlyphIcon(Glyph.Camera, Modifier.size(20.dp))
                    Spacer(Modifier.width(8.dp))
                    Text(stringResource(R.string.take_photo))
                }
                TextButton(onClick = {
                    selecting = false
                    photoPicker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
                }) {
                    GlyphIcon(Glyph.Photo, Modifier.size(20.dp))
                    Spacer(Modifier.width(8.dp))
                    Text(stringResource(R.string.pick_photo))
                }
                TextButton(onClick = {
                    selecting = false
                    documentPicker.launch(arrayOf("application/pdf", "image/*", "text/plain", "application/octet-stream"))
                }) {
                    GlyphIcon(Glyph.Document, Modifier.size(20.dp))
                    Spacer(Modifier.width(8.dp))
                    Text(stringResource(R.string.pick_document))
                }
                TextButton(onClick = { selecting = false; choosingExisting = true }) {
                    GlyphIcon(Glyph.Link, Modifier.size(20.dp))
                    Spacer(Modifier.width(8.dp))
                    Text(stringResource(R.string.attach_existing_file))
                }
            }
        },
        confirmButton = { TextButton(onClick = { selecting = false }) { Text(stringResource(R.string.cancel)) } },
    )
    if (choosingExisting) ExistingFilePicker(
        group, api, savedItemId.ifBlank { draftId }, savedItemId.isBlank(), { choosingExisting = false },
        selected = { attachment ->
            clearFile()
            uploadedId = attachment.id
            fileName = attachment.title
            fileIsImage = attachment.mime.startsWith("image/")
            dirty = true
            error = null
            choosingExisting = false
        },
    )
    if (discard) AlertDialog(
        onDismissRequest = { discard = false },
        title = { Text(stringResource(R.string.discard_title)) },
        text = { Text(stringResource(R.string.discard_intro)) },
        confirmButton = {
            TextButton(onClick = { clearFile(); discard = false; back() }) { Text(stringResource(R.string.discard)) }
        },
        dismissButton = { TextButton(onClick = { discard = false }) { Text(stringResource(R.string.keep_editing)) } },
    )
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
