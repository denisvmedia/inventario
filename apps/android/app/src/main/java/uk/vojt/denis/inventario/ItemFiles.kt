package uk.vojt.denis.inventario

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

/** Sends files to items in the background, so the user can keep moving through the app. */
internal class Uploads(
    private val scope: CoroutineScope, private val connection: Connection, private val api: InventoryApi, private val group: String,
) {
    private class Job(val item: String, val file: StagedFile, val done: () -> Unit, val failed: (Failure) -> Unit) {
        var uploaded = ""
    }

    private val running = mutableStateMapOf<String, Int>()
    private val stuck = mutableListOf<Job>()

    fun pending(item: String): Int = running[item] ?: 0

    fun add(item: String, files: List<StagedFile>, done: () -> Unit, failed: (Failure) -> Unit) =
        start(item, files.map { Job(item, it, done, failed) })

    fun retry(item: String) {
        val jobs = stuck.filter { it.item == item }
        stuck.removeAll(jobs)
        start(item, jobs)
    }

    fun forget(item: String) {
        stuck.filter { it.item == item }.forEach { it.file.file.delete() }
        stuck.removeAll { it.item == item }
    }

    fun link(item: String, file: Attachment, done: () -> Unit, failed: (Failure) -> Unit) {
        scope.launch { attempt(failed) { api.attach(group, file.id, item, file.isPhoto); done() } }
    }

    private fun start(item: String, jobs: List<Job>) {
        if (jobs.isEmpty()) return
        running[item] = pending(item) + jobs.size
        scope.launch {
            var failure: Failure? = null
            jobs.forEach { job ->
                attempt({ failure = it; stuck += job }) {
                    // A file that is already on the server is only linked again.
                    if (job.uploaded.isEmpty()) job.uploaded =
                        connection.upload(group, job.file.file, job.file.title, job.file.mime).id
                    api.attach(group, job.uploaded, item, job.file.isPhoto)
                    job.file.file.delete()
                }
                running[item] = (pending(item) - 1).coerceAtLeast(0)
            }
            jobs.first().done()
            failure?.let(jobs.first().failed)
        }
    }
}

/** The ways to add a file. The pickers stay registered while the sheet is closed, because their results come later. */
@Composable
internal fun AttachMenu(
    open: Boolean, close: () -> Unit, scopeName: String, group: Group, api: InventoryApi, entity: String, draft: Boolean,
    camera: () -> Unit, picked: (List<StagedFile>) -> Unit, failed: (Failure) -> Unit, existing: (Attachment) -> Unit,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var choosing by rememberSaveable { mutableStateOf(false) }
    fun stage(uris: List<android.net.Uri>, photos: Boolean) {
        if (uris.isNotEmpty()) scope.launch {
            attempt(failed) { picked(uris.map { stageFile(context, scopeName, it, asPhoto = photos) }) }
        }
    }
    val gallery = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia(20)) { stage(it, true) }
    val documents = rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { stage(it, false) }
    if (open) AppSheet(close, stringResource(R.string.add_photos_and_documents)) {
        SheetAction(Glyph.Camera, stringResource(R.string.take_photo)) { close(); camera() }
        SheetAction(Glyph.Gallery, stringResource(R.string.pick_photo)) {
            close()
            gallery.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
        }
        SheetAction(Glyph.Document, stringResource(R.string.pick_document)) { close(); documents.launch(arrayOf("*/*")) }
        SheetAction(Glyph.Documents, stringResource(R.string.attach_existing_file)) { close(); choosing = true }
    }
    if (choosing) ExistingFilePicker(group, api, entity, draft, { choosing = false }) { file ->
        choosing = false
        existing(file)
    }
}
