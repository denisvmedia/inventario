package uk.vojt.denis.inventario

import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

private val working = setOf("pending", "in_progress", "running")

/** Backups the server keeps: make one, save it to the phone, bring one from a file, restore. */
@Composable
internal fun BackupsScreen(
    group: Group, api: InventoryApi, places: List<Place>, message: SnackbarHostState, back: () -> Unit, open: (String) -> Unit,
) {
    val context = LocalContext.current
    val resources = LocalResources.current
    val scope = rememberCoroutineScope()
    val mutation = rememberMutation()
    val (rows, failure, reload) = rememberLoaded { api.records("g", group.slug, "exports") }
    var creating by rememberSaveable { mutableStateOf(false) }
    val busy = rows.orEmpty().any { it.text("status") in working }
    LaunchedEffect(rows) { if (busy) { delay(2_500); reload() } }
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) mutation.run({ reload(); scope.launch { message.showSnackbar(resources.getString(R.string.backup_imported)) } }) {
            importBackup(context, api, group, uri)
        }
    }
    AppScreen({ ScreenTitle(stringResource(R.string.web_backups)) }, back = back, actions = {
        IconButton({ picker.launch(arrayOf("*/*")) }, enabled = !mutation.busy) {
            GlyphIcon(Glyph.Upload, description = stringResource(R.string.import_backup))
        }
    }, fab = {
        ExtendedFloatingActionButton(onClick = { creating = true }, text = { Text(stringResource(R.string.make_backup)) },
            icon = { GlyphIcon(Glyph.Add, description = stringResource(R.string.make_backup)) })
    }) { padding ->
        LazyColumn(Modifier.fillMaxSize(), contentPadding = padding.withButton()) {
            item {
                if (mutation.busy && !creating) LinearProgressIndicator(Modifier.fillMaxWidth())
                FailureRow(failure ?: mutation.failure.takeIf { !creating }, reload)
                when {
                    rows == null && failure == null -> SkeletonRows(4)
                    rows?.isEmpty() == true -> EmptyInventory(Glyph.Backup, stringResource(R.string.backups_empty), stringResource(R.string.backups_empty_hint))
                }
            }
            items(rows.orEmpty(), key = Record::id) { backup ->
                val status = backup.text("status")
                ListItem(
                    headlineContent = { Text(backup.text("description").ifBlank { stringResource(R.string.backup) }) },
                    supportingContent = {
                        Text(listOfNotNull(momentText(backup.text("created_date")),
                            if (status == "completed") sizeText(backup.values.optLong("file_size")) else stringResource(jobState(status))).joinToString(" · "))
                    },
                    leadingContent = { GlyphTile(if (status == "failed") Glyph.Warning else Glyph.Backup) },
                    trailingContent = if (status in working) { { CircularProgressIndicator(Modifier.size(24.dp)) } } else null,
                    modifier = Modifier.animateItem(fadeInSpec = null).clickable { open(backup.id) },
                )
            }
        }
    }
    if (creating) {
        fun close() { creating = false; mutation.reset() }
        FormSheet(stringResource(R.string.make_backup), listOf(
            FormLine("description", R.string.description, required = true, limit = 500),
            FormLine("places", R.string.backup_places, Input.Options, choices = places.map { Choice(it.id, it.name) }),
            FormLine("include_file_data", R.string.backup_files, Input.Switch, hint = R.string.backup_files_hint),
        ), mapOf("description" to stringResource(R.string.backup_of, trackingDate(java.time.LocalDate.now().toString())), "include_file_data" to "true"),
            mutation, ::close, R.string.create, stringResource(R.string.backup_intro)) { values ->
            mutation.run({ close(); reload() }) {
                val chosen = values["places"].orEmpty().lines().filter(String::isNotBlank)
                val fields = obj("type" to if (chosen.isEmpty()) "full_database" else "selected_items", "description" to values["description"],
                    "include_file_data" to (values["include_file_data"] == "true"))
                if (chosen.isNotEmpty()) fields.put("selected_items", org.json.JSONArray(chosen.map {
                    obj("id" to it, "type" to "location", "include_all" to true, "name" to places.firstOrNull { place -> place.id == it }?.name.orEmpty())
                }))
                api.act("exports", fields, "g", group.slug, "exports")
            }
        }
    }
}

private suspend fun importBackup(context: android.content.Context, api: InventoryApi, group: Group, uri: Uri) {
    val name = context.contentResolver.query(uri, arrayOf(android.provider.OpenableColumns.DISPLAY_NAME), null, null, null)
        ?.use { if (it.moveToFirst()) it.getString(0) else null } ?: "backup.inb"
    val copy = withContext(Dispatchers.IO) { File.createTempFile("restore-", ".inb", context.cacheDir) }
    try {
        withContext(Dispatchers.IO) {
            val stream = context.contentResolver.openInputStream(uri) ?: throw AppError(Failure.Storage)
            stream.use { input -> copy.outputStream().use { input.copyTo(it) } }
        }
        val path = api.connection.send(copy, name, "application/octet-stream", "file", "g", group.slug, "uploads", "restores")
            .let { it.optJSONObject("attributes") ?: it.resource().attributes() }.strings("fileNames").first()
        api.act("exports", obj("description" to name, "source_file_name" to name, "source_file_path" to path), "g", group.slug, "exports", "import")
    } finally {
        copy.delete()
    }
}

@Composable
internal fun BackupScreen(
    id: String, group: Group, api: InventoryApi, message: SnackbarHostState, back: () -> Unit, restored: () -> Unit,
) {
    val mutation = rememberMutation()
    val saving = rememberFileSaver(message)
    val (backup, failure, reload) = rememberLoaded(id) { api.record("g", group.slug, "exports", id) }
    val (restores, _, reloadRestores) = rememberLoaded(id) { api.records("g", group.slug, "exports", id, "restores") }
    var step by rememberSaveable { mutableStateOf("") }
    val running = restores.orEmpty().any { it.text("status") in working }
    var watched by remember { mutableStateOf(false) }
    LaunchedEffect(restores) {
        if (running) { watched = true; delay(2_000); reloadRestores() } else if (watched) { watched = false; restored() }
    }
    LaunchedEffect(backup) { if (backup?.text("status") in working) { delay(2_000); reload() } }
    fun close() { step = ""; mutation.reset() }
    AppScreen({ ScreenTitle(stringResource(R.string.backup)) }, back = back) { padding ->
        LazyColumn(Modifier.fillMaxSize(), contentPadding = padding) {
            item {
                FailureRow(failure, reload)
                if (backup == null && failure == null) SkeletonRows(4)
            }
            if (backup != null) {
                val status = backup.text("status")
                item {
                    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        Text(backup.text("description").ifBlank { stringResource(R.string.backup) }, style = MaterialTheme.typography.headlineSmall)
                        Text(listOf(momentText(backup.text("created_date")), stringResource(jobState(status))).joinToString(" · "),
                            color = MaterialTheme.colorScheme.onSurfaceVariant)
                        if (backup.text("error_message").isNotBlank()) Text(backup.text("error_message"), color = MaterialTheme.colorScheme.error)
                        if (status in working || saving.busy) LinearProgressIndicator(Modifier.fillMaxWidth())
                        if (status == "completed") Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                            OutlinedButton({
                                val name = backup.text("file_path").substringAfterLast('/').ifBlank { "inventario.inb" }
                                saving.save(name, "application/octet-stream") { output ->
                                    val url = api.call("g", group.slug, "exports", id, "signed-url").attributes().text("url")
                                    api.connection.fetch(url) { it.body.byteStream().copyTo(output) }
                                }
                            }, Modifier.weight(1f), enabled = !saving.busy) { Text(stringResource(R.string.download)) }
                            Button({ step = "restore" }, Modifier.weight(1f), enabled = !running) { Text(stringResource(R.string.restore_item)) }
                        }
                    }
                }
                val counts = listOf("location_count" to R.string.backup_places, "area_count" to R.string.areas, "commodity_count" to R.string.items,
                    "file_count" to R.string.files).filter { backup.int(it.first) > 0 }
                items(counts) { (key, label) ->
                    ListItem(headlineContent = { Text(stringResource(label)) }, trailingContent = { Text(backup.int(key).toString()) })
                }
                if (!restores.isNullOrEmpty()) item { SectionLabel(stringResource(R.string.restores)) }
                items(restores.orEmpty(), key = Record::id) { restore ->
                    val dry = restore.values.optJSONObject("options")?.optBoolean("dry_run") == true
                    ListItem(
                        headlineContent = { Text(stringResource(if (dry) R.string.restore_check else R.string.restore)) },
                        supportingContent = {
                            Column {
                                Text(listOf(momentText(restore.text("created_date")), stringResource(jobState(restore.text("status")))).joinToString(" · "))
                                if (restore.text("status") == "completed") Text(stringResource(R.string.restore_counts,
                                    restore.int("commodity_count"), restore.int("error_count")))
                                if (restore.text("error_message").isNotBlank()) Text(restore.text("error_message"), color = MaterialTheme.colorScheme.error)
                            }
                        },
                        leadingContent = { GlyphTile(Glyph.Restore) },
                        trailingContent = if (restore.text("status") in working) { { CircularProgressIndicator(Modifier.size(24.dp)) } } else null,
                    )
                }
                item { SheetAction(Glyph.Delete, stringResource(R.string.delete_backup), danger = true, edge = 16.dp) { step = "delete" } }
            }
        }
    }
    when (step) {
        "delete" -> ConfirmInventoryAction(R.string.delete_backup, stringResource(R.string.delete_backup_confirmation), mutation.busy, mutation.failure, ::close) {
            mutation.run(back) { api.remove("g", group.slug, "exports", id) }
        }
        "restore" -> FormSheet(stringResource(R.string.restore), listOf(
            FormLine("strategy", R.string.restore_way, Input.Choice, required = true, glyph = Glyph.Backup, choices = listOf(
                Choice("merge_add", stringResource(R.string.restore_add), description = stringResource(R.string.restore_add_hint)),
                Choice("merge_update", stringResource(R.string.restore_update), description = stringResource(R.string.restore_update_hint)),
                Choice("full_replace", stringResource(R.string.restore_replace), description = stringResource(R.string.restore_replace_hint)))),
            FormLine("dry_run", R.string.restore_check, Input.Switch, hint = R.string.restore_check_hint),
        ), mapOf("strategy" to "merge_add", "dry_run" to "true"), mutation, ::close, R.string.start) { values ->
            mutation.run({ close(); reloadRestores() }) {
                api.act("restores", obj("description" to backup!!.text("description").ifBlank { "Restore" },
                    "options" to obj("strategy" to values["strategy"], "dry_run" to (values["dry_run"] == "true"))),
                    "g", group.slug, "exports", id, "restores")
            }
        }
    }
}
