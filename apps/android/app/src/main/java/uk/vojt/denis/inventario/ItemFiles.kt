package uk.vojt.denis.inventario

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.res.stringResource

/** The ways to add a file. The pickers stay registered while the sheet is closed, because their results come later. */
@Composable
internal fun AttachMenu(
    open: Boolean, close: () -> Unit, group: Group, api: InventoryApi, entity: String, kind: String,
    camera: (document: Boolean) -> Unit, picked: (files: List<android.net.Uri>, photos: Boolean) -> Unit, existing: (Attachment) -> Unit,
) {
    var choosing by rememberSaveable { mutableStateOf(false) }
    val gallery = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia(20)) { if (it.isNotEmpty()) picked(it, true) }
    val documents = rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { if (it.isNotEmpty()) picked(it, false) }
    if (open) AppSheet(close, stringResource(R.string.add_photos_and_documents), busy = false) {
        SheetAction(Glyph.Camera, stringResource(R.string.take_photo)) { close(); camera(false) }
        SheetAction(Glyph.Receipt, stringResource(R.string.photograph_document), stringResource(R.string.photograph_document_hint)) {
            close()
            camera(true)
        }
        SheetAction(Glyph.Gallery, stringResource(R.string.pick_photo)) {
            close()
            gallery.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
        }
        SheetAction(Glyph.Document, stringResource(R.string.pick_document)) { close(); documents.launch(arrayOf("*/*")) }
        SheetAction(Glyph.Documents, stringResource(R.string.attach_existing_file)) { close(); choosing = true }
    }
    if (choosing) ExistingFilePicker(group, api, entity, kind, { choosing = false }) { file ->
        choosing = false
        existing(file)
    }
}
