package uk.vojt.denis.inventario

import android.content.Context
import android.net.Uri
import androidx.annotation.StringRes
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.grid.LazyGridState
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.io.File
import java.time.Duration
import java.time.Instant
import java.util.UUID
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import org.json.JSONObject

/**
 * Where files go: to [item], or to the inventory itself when it is empty. [kind] says whether that is an item, an area or a location.
 * [backup] marks a backup to import.
 */
internal data class UploadTarget(
    val account: String, val group: String, val item: String = "", val backup: Boolean = false, val kind: String = "commodity",
)

/** A file on its way to the server. [sent] is its id there, and [tried] the moment when it first left this phone. */
internal class Upload(val id: String, val target: UploadTarget, file: StagedFile?, @Volatile var sent: String = "", @Volatile var tried: Long = 0) {
    /** The copy on this phone, or null while it is being made. */
    var file by mutableStateOf(file)
    var failure by mutableStateOf<Failure?>(null)
    var queued = file != null

    /** When the queue tries this file again after an error of the server. Null when it does not. */
    var again by mutableStateOf<Long?>(null)

    /** How many such errors there were since the user last asked for a try or signed in. */
    var errors = 0

    /** The sign-in in which the last of them happened. */
    var signIn: SignIn? = null

    /** Why the file is not on the server yet. [offline] is the text for a server that cannot be reached. */
    @StringRes
    fun note(offline: Int = R.string.upload_waits): Int? = failure?.let {
        when {
            it == Failure.Network -> offline
            it == Failure.RateLimited || again != null -> R.string.upload_again
            else -> it.message()
        }
    }
}

/** The answers of a server, or of a proxy in front of it, that a restart can explain. */
private val SERVER_ERRORS = setOf(500, 502, 503, 504)

/** The pauses before a file is tried again after such an answer. There are few, because each try can send the whole file. */
private val PAUSES = listOf(30_000L, 120_000L, 480_000L)

/**
 * Sends files while the user does something else. A file stays on this phone until the server has it or the user discards it,
 * also when the app is closed in between. [ready] returns another file when the server would refuse the format of the one it gets.
 */
internal class UploadQueue(
    private val folder: File, private val scope: CoroutineScope, private val now: () -> Long = { System.nanoTime() / 1_000_000 },
    private val ready: suspend (StagedFile) -> StagedFile = { it }, private val active: () -> Active?,
) {
    private val entries = mutableStateListOf<Upload>()
    private var worker: Job? = null

    /** Goes up when files have reached the server, so that the screens read their lists again. */
    var finished by mutableIntStateOf(0)
        private set
    val size get() = entries.size

    init {
        val stored = folder.listFiles().orEmpty()
        stored.filter { it.extension == "json" }.sortedBy(File::lastModified).forEach { record ->
            runCatching { read(record) }.getOrNull()?.let(entries::add) ?: record.delete()
        }
        val known = entries.map(Upload::id).toSet()
        stored.filter { it.extension == "draft" || it.extension != "json" && it.nameWithoutExtension !in known }.forEach(File::delete)
    }

    fun of(account: String): List<Upload> = entries.filter { it.target.account == account }

    fun of(account: String, group: String): List<Upload> = of(account).filter { it.target.group == group }

    fun add(target: UploadTarget, files: List<StagedFile>) {
        files.forEach { staged ->
            val upload = Upload(UUID.randomUUID().toString(), target, null)
            entries += upload
            keep(upload, staged)
        }
        run()
    }

    /** Copies what the user picked in another app and then sends it. */
    fun take(context: Context, target: UploadTarget, picked: List<Uri>, asPhoto: Boolean, failed: (Failure) -> Unit) {
        val waiting = picked.map { it to Upload(UUID.randomUUID().toString(), target, null) }
        entries += waiting.map { it.second }
        folder.mkdirs()
        scope.launch {
            waiting.forEach { (uri, upload) ->
                attempt({ entries -= upload; failed(it) }) {
                    val staged = stageFile(context, folder, uri, asPhoto).copy(document = !asPhoto)
                    if (upload in entries) keep(upload, staged) else staged.file.delete()
                    run()
                }
            }
        }
    }

    fun retry(files: List<Upload>) {
        files.filter { it.file != null }.forEach { it.failure = null; it.again = null; it.errors = 0; it.queued = true }
        run()
    }

    /**
     * Tries again what failed because of the connection, the session or the rate limit, and what has waited long enough after an
     * error. A new sign-in ends the pauses and starts to count the errors anew.
     */
    fun resume() {
        val signIn = active()?.connection?.signIn
        if (signIn != null) entries.filter { it.errors > 0 && it.signIn !== signIn }.forEach { it.errors = 0; it.again = now() }
        entries.filter {
            val again = it.again
            it.failure in setOf(Failure.Network, Failure.Expired, Failure.RateLimited) || again != null && again <= now()
        }.forEach { it.queued = true }
        run()
    }

    fun discard(files: List<Upload>) = files.toList().forEach { upload ->
        entries -= upload
        upload.file?.file?.delete()
        record(upload).delete()
    }

    /** Files of another server or account do not stay on this phone. Returns how many were deleted. */
    fun keepOnly(account: (String) -> Boolean): Int = entries.filterNot { account(it.target.account) }.also(::discard).size

    /** How many files do not stay on this phone when [next] signs in. */
    fun lostTo(next: Active): Int = entries.count { !next.keeps(it.target.account) }

    /** How many files stay on this phone for [current], also while nobody is signed in. */
    fun waitingFor(current: Active): Int = entries.count { current.keeps(it.target.account) }

    private fun record(upload: Upload) = File(folder, "${upload.id}.json")

    private fun keep(upload: Upload, staged: StagedFile) {
        folder.mkdirs()
        val file = File(folder, "${upload.id}.asset")
        // The record comes first: a file without one is taken for a leftover.
        write(upload, staged)
        if (!staged.file.renameTo(file)) {
            staged.file.copyTo(file, overwrite = true)
            staged.file.delete()
        }
        upload.file = staged.copy(file = file)
        upload.queued = true
    }

    /** Replaces the record at once. The next start takes a file with half a record for a leftover and deletes it. */
    private fun write(upload: Upload, staged: StagedFile) {
        val values = obj(
            "account" to upload.target.account, "group" to upload.target.group, "item" to upload.target.item, "backup" to upload.target.backup,
            "kind" to upload.target.kind, "document" to staged.document,
            "title" to staged.title, "mime" to staged.mime, "sent" to upload.sent, "tried" to upload.tried)
        val draft = File(folder, "${upload.id}.draft")
        val written = runCatching { draft.writeText(values.toString()) }.isSuccess && draft.renameTo(record(upload))
        if (!written) throw AppError(Failure.Storage)
    }

    private fun read(record: File): Upload? {
        val file = File(folder, "${record.nameWithoutExtension}.asset").takeIf(File::isFile) ?: return null
        val values = JSONObject(record.readText())
        return Upload(record.nameWithoutExtension, UploadTarget(values.getString("account"), values.getString("group"), values.text("item"),
            values.optBoolean("backup"), values.text("kind").ifEmpty { "commodity" }),
            StagedFile(file, values.getString("title"), values.getString("mime"), values.optBoolean("document")), values.text("sent"),
            values.optLong("tried"))
    }

    private fun run() {
        if (worker?.isActive == true) return
        worker = scope.launch {
            var fresh = false
            while (true) {
                val current = active()?.takeIf { it.account != null } ?: break
                val next = entries.firstOrNull { it.queued && it.target.account == current.mediaKey() } ?: break
                val signIn = current.connection.signIn
                var status = 0
                try {
                    attempt({
                        // Whatever has ended the session, the file goes on with the next one.
                        val signedIn = active()?.mediaKey() == next.target.account
                        next.failure = if (signedIn) it else Failure.Expired
                        // Nothing tells whether a backup has arrived, so it is not sent again by itself.
                        val repeats = signedIn && status in SERVER_ERRORS && !next.target.backup
                        if (repeats) next.signIn = signIn
                        next.again = if (repeats) PAUSES.getOrNull(next.errors++)?.let { pause -> now() + pause } else null
                    }) {
                        // The file belongs to one account, and it is on its way for longer than one call.
                        try {
                            current.connection.inOneSignIn { send(current.connection, next) }
                        } catch (error: AppError) {
                            status = error.status
                            throw error
                        }
                        discard(listOf(next))
                        fresh = true
                    }
                } catch (_: CancellationException) {
                    // The connection was closed. The file waits until this account is open again.
                    ensureActive()
                    break
                }
                next.queued = false
                // The rate limit is for the whole account, so its files wait together until the next [resume].
                if (status == 429 && next.failure == Failure.RateLimited)
                    entries.filter { it.queued && it.target.account == next.target.account }
                        .forEach { it.failure = Failure.RateLimited; it.queued = false }
                if (fresh && entries.none { it.queued && it.target == next.target }) {
                    fresh = false
                    finished++
                }
            }
        }
    }

    private fun Upload.stored() = file?.takeIf { it.file.isFile } ?: throw AppError(Failure.Storage)

    /** Replaces a photo that the server would refuse. A version of the app that keeps photos in any format can have left it here. */
    private suspend fun prepare(upload: Upload) {
        val stored = upload.stored()
        val staged = ready(stored)
        if (staged === stored) return
        // It can be discarded in the meantime.
        if (upload !in entries) { staged.file.delete(); throw AppError(Failure.Storage) }
        upload.tried = 0
        try { keep(upload, staged) } catch (error: Exception) { staged.file.delete(); throw error }
    }

    private suspend fun send(connection: Connection, upload: Upload) {
        val (_, group, item, backup, kind) = upload.target
        if (upload.sent.isEmpty() && !backup) prepare(upload)
        val staged = upload.stored()
        val api = InventoryApi(connection)
        // A file that is already on the server is not sent again. The answer to the last try can be lost on the way.
        if (upload.sent.isEmpty() && upload.tried > 0) {
            val taken = entries.map(Upload::sent).toSet()
            upload.sent = api.unusedCopy(group, staged.file, Instant.ofEpochMilli(upload.tried), taken).orEmpty()
            if (upload.sent.isNotEmpty()) write(upload, staged)
        }
        if (upload.sent.isEmpty()) {
            upload.sent = if (backup) connection.send(staged.file, staged.title, "application/octet-stream", "file", "g", group, "uploads", "restores")
                .let { it.optJSONObject("attributes") ?: it.resource().attributes() }.strings("fileNames").first()
            else connection.upload(group, staged.file, staged.title, staged.mime) {
                if (upload.tried == 0L) { upload.tried = System.currentTimeMillis(); write(upload, staged) }
            }.id
            write(upload, staged)
        }
        if (backup) api.act("exports", obj("description" to staged.title, "source_file_name" to staged.title, "source_file_path" to upload.sent),
            "g", group, "exports", "import")
        else if (item.isNotEmpty()) {
            api.attach(group, upload.sent, item, staged.isPicture, kind)
            // An item keeps its documents apart, so the server files a photo of one there by itself. A place has one set of files.
            if (kind != "commodity" && staged.isPhoto && staged.document) api.fileUnder(group, upload.sent, "documents")
        }
    }
}

/** How far the clocks of the phone and the server may be apart. */
private val CLOCKS = Duration.ofMinutes(10)

/**
 * The id of the file among the server's [files] that an upload first [tried] at that time has left there, or null. It has the same
 * content, is attached to nothing, and belongs to no other upload that waits ([taken]).
 */
internal fun arrivedCopy(files: List<JSONObject>, sha256: String, tried: Instant, taken: Set<String>): String? = files.firstOrNull {
    val values = it.optJSONObject("attributes") ?: it
    val added = runCatching { Instant.parse(values.text("created_at")) }.getOrNull()
    values.text("sha256") == sha256 && (values.optJSONArray("links")?.length() ?: 0) == 0 && added != null && added >= tried - CLOCKS &&
        it.getString("id") !in taken
}?.getString("id")

internal val Context.uploads get() = (applicationContext as InventarioApplication).uploads

/** How many of [files] are on their way, or are not uploaded yet. */
@Composable
private fun uploadsText(files: List<Upload>): String {
    val failed = files.count { it.failure != null }
    return if (failed == 0) pluralStringResource(R.plurals.uploading_files, files.size, files.size)
        else pluralStringResource(R.plurals.files_not_uploaded, failed, failed)
}

/** Says the same as [UploadsRow] in one line, where files are added out of its sight. [show] leads to it. */
@Composable
internal fun UploadsLine(files: List<Upload>, show: () -> Unit) {
    if (files.isEmpty()) return
    Row(
        Modifier.fillMaxWidth().clickable(role = Role.Button, onClick = show).padding(horizontal = 16.dp).heightIn(min = 48.dp)
            .semantics { liveRegion = LiveRegionMode.Polite },
        horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        GlyphIcon(Glyph.Upload, tint = MaterialTheme.colorScheme.primary)
        Text(uploadsText(files), Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium)
    }
}

/** Goes to the [UploadsRow] at the top of [grid] when files are added, also from the middle of the list. */
@Composable
internal fun ShowNewUploads(files: List<Upload>, grid: LazyGridState) {
    var before by remember { mutableIntStateOf(files.size) }
    LaunchedEffect(files.size) {
        if (files.size > before) grid.requestScrollToItem(0)
        before = files.size
    }
}

/** The files that are on their way, or why they are not. */
@Composable
internal fun UploadsRow(files: List<Upload>, queue: UploadQueue, modifier: Modifier = Modifier) {
    if (files.isEmpty()) return
    var discarding by remember { mutableStateOf(false) }
    val failed = files.filter { it.failure != null }
    val note = failed.firstOrNull()?.note()
    Column(modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        if (note == null) {
            Text(uploadsText(files), style = MaterialTheme.typography.bodyMedium)
            LinearProgressIndicator(Modifier.fillMaxWidth())
        } else Surface(shape = MaterialTheme.shapes.large, color = MaterialTheme.colorScheme.surfaceContainer) {
            Column(Modifier.fillMaxWidth().padding(start = 16.dp, end = 8.dp, top = 14.dp, bottom = 4.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                    GlyphIcon(Glyph.Upload, tint = MaterialTheme.colorScheme.primary)
                    Column(Modifier.weight(1f)) {
                        Text(uploadsText(files), style = MaterialTheme.typography.titleSmall)
                        Text(stringResource(note),
                            style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
                Row(Modifier.align(Alignment.End)) {
                    TextButton({ discarding = true }) { Text(stringResource(R.string.delete)) }
                    TextButton({ queue.retry(failed) }) { Text(stringResource(R.string.retry)) }
                }
            }
        }
    }
    if (discarding) ConfirmInventoryAction(R.string.delete, pluralStringResource(R.plurals.discard_files, failed.size, failed.size), false, null,
        { discarding = false }) { discarding = false; queue.discard(failed) }
}

/** Asks before another account signs in, because the files that still wait for the one before are deleted then. */
internal class OtherAccount(private val queue: () -> UploadQueue) {
    class Question(val files: Int) {
        private val answer = CompletableDeferred<Boolean>()
        fun answer(signIn: Boolean) { answer.complete(signIn) }
        suspend fun wait() = answer.await()
    }

    private val asked = MutableStateFlow<Question?>(null)
    val question = asked.asStateFlow()

    suspend fun admits(next: Active): Boolean {
        val files = queue().lostTo(next)
        if (files == 0) return true
        val question = Question(files)
        asked.value = question
        return try { question.wait() } finally { asked.compareAndSet(question, null) }
    }
}

@Composable
internal fun OtherAccountQuestion(asker: OtherAccount) {
    val question = asker.question.collectAsStateWithLifecycle().value ?: return
    ConfirmInventoryAction(R.string.other_account_title, R.string.other_account_action, stringResource(R.string.other_account_before) + " " +
        pluralStringResource(R.plurals.other_account_files, question.files, question.files), false, null,
        { question.answer(false) }) { question.answer(true) }
}

/** Says on the page for signing in that the session is over, and how many files wait for the next one. */
@Composable
internal fun SessionEnded(current: Active) {
    val files = LocalContext.current.uploads.waitingFor(current)
    if (!current.ended && files == 0) return
    val ended = stringResource(R.string.error_expired)
    Notice(Glyph.Info, if (files == 0) ended else ended + "\n" + pluralStringResource(R.plurals.files_wait_for_sign_in, files, files), modifier = Modifier)
}

/** A paragraph about what signing out does to the files that are not on the server yet, or nothing when there are none. */
@Composable
internal fun unsentText(queue: UploadQueue): String =
    if (queue.size == 0) "" else "\n\n" + pluralStringResource(R.plurals.unsent_files_deleted, queue.size, queue.size)
