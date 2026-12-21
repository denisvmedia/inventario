package uk.vojt.denis.inventario

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.util.UUID

@Composable
internal fun FilesScreen(
    active: Active, group: Group, api: InventoryApi, reload: Int, refresh: () -> Unit, message: SnackbarHostState,
    openBatch: (String) -> Unit,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var search by rememberSaveable { mutableStateOf("") }
    var type by rememberSaveable { mutableStateOf("") }
    var page by remember(api, search, type, reload) { mutableIntStateOf(1) }
    var rows by remember(api, search, type, reload) { mutableStateOf<List<Attachment>?>(null) }
    var more by remember(api, search, type, reload) { mutableStateOf(false) }
    var retry by remember { mutableIntStateOf(0) }
    var failure by remember { mutableStateOf<Failure?>(null) }
    var uploadError by remember { mutableStateOf<Failure?>(null) }
    var pending by remember { mutableStateOf(false) }
    var uploading by remember { mutableStateOf(false) }
    var fileAction by remember { mutableStateOf<Attachment?>(null) }
    var deleting by remember { mutableStateOf(false) }
    var scanning by remember { mutableStateOf(false) }
    var scanKey by rememberSaveable { mutableStateOf("") }
    var title by rememberSaveable { mutableStateOf("") }
    var actionFailure by remember { mutableStateOf<Failure?>(null) }
    var saving by remember { mutableStateOf(false) }
    fun mutate(action: suspend () -> Unit) {
        saving = true
        actionFailure = null
        scope.launch {
            try {
                attempt({ actionFailure = it }) {
                    action()
                    fileAction = null
                    refresh()
                }
            } finally { saving = false }
        }
    }
    LaunchedEffect(api, search, type, reload, page, retry) {
        pending = true
        failure = null
        try {
            if (page == 1 && search.isNotBlank()) delay(250)
            attempt({ failure = it }) {
                val response = api.groupFiles(group.slug, search, type, page)
                rows = (rows.orEmpty() + response.entries).distinctBy(Attachment::id)
                more = response.hasMore
            }
        } finally { pending = false }
    }
    val document = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) {
            uploading = true
            uploadError = null
            scope.launch {
                try {
                    attempt({ uploadError = it }) {
                        val file = stageFile(context, active.scope, uri, asPhoto = false)
                        try {
                            active.connection.upload(group.slug, file.file, file.title, file.mime)
                        } finally { file.file.delete() }
                        refresh()
                        scope.launch { message.showSnackbar(context.getString(R.string.file_uploaded)) }
                    }
                } finally { uploading = false }
            }
        }
    }

    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
        LazyColumn(
            Modifier.widthIn(max = 780.dp).fillMaxSize(), contentPadding = PaddingValues(20.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            item {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    OutlinedTextField(
                        search, { search = it }, modifier = Modifier.fillMaxWidth(), singleLine = true,
                        leadingIcon = { Icon(Icons.Filled.Search, null) },
                        label = { Text(stringResource(R.string.search_files)) },
                        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                        shape = MaterialTheme.shapes.large,
                    )
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                        FilterChip(selected = type.isEmpty(), onClick = { type = "" },
                            label = { Text(stringResource(R.string.all_files)) })
                        FilterChip(selected = type == "image", onClick = { type = "image" },
                            label = { Text(stringResource(R.string.photo_files)) })
                        FilterChip(selected = type == "document", onClick = { type = "document" },
                            label = { Text(stringResource(R.string.document_files)) })
                    }
                    if (group.canWrite) Button(enabled = !uploading, onClick = { document.launch(arrayOf("*/*")) }) {
                        Icon(Icons.Filled.Add, null)
                        Spacer(Modifier.width(6.dp))
                        Text(stringResource(R.string.upload_file))
                    }
                    ErrorText(uploadError)
                    ErrorText(failure)
                    if (failure != null) TextButton(onClick = { retry++ }) { Text(stringResource(R.string.retry)) }
                    if (pending || uploading) LinearProgressIndicator(Modifier.fillMaxWidth())
                }
            }
            if (rows?.isEmpty() == true && failure == null && !pending) item {
                EmptyInventory(Glyph.Document, stringResource(R.string.no_files))
            }
            items(rows.orEmpty(), key = Attachment::id) { attachment ->
                AttachmentRow(context, active.connection, group, attachment, open = {
                    scope.launch {
                        attempt({ code ->
                            scope.launch { message.showSnackbar(context.getString(code.message())) }
                        }) { openFile(context, active.connection, group.slug, attachment) }
                    }
                }, actions = if (group.canWrite) buildList {
                    add(R.string.rename_file to {
                        actionFailure = null
                        deleting = false
                        scanning = false
                        title = attachment.title
                        fileAction = attachment
                    })
                    add(R.string.move_to_trash to {
                        actionFailure = null
                        deleting = true
                        scanning = false
                        fileAction = attachment
                    })
                    if (attachment.mime in setOf("image/jpeg", "image/png", "application/pdf")) {
                        add(R.string.scan_file_for_items to {
                            actionFailure = null
                            deleting = false
                            scanning = true
                            scanKey = UUID.randomUUID().toString()
                            fileAction = attachment
                        })
                    }
                } else emptyList())
            }
            if (more && failure == null) item {
                TextButton(enabled = !pending, onClick = { page++ }) { Text(stringResource(R.string.load_more)) }
            }
        }
    }
    fileAction?.let { file ->
        if (scanning) AlertDialog(
            onDismissRequest = { if (!saving) fileAction = null },
            title = { Text(stringResource(R.string.scan_file_for_items)) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(stringResource(R.string.scan_file_confirmation, file.title))
                    ErrorText(actionFailure)
                    if (saving) LinearProgressIndicator(Modifier.fillMaxWidth())
                }
            },
            confirmButton = {
                Button(enabled = !saving, onClick = {
                    mutate { openBatch(api.startBatch(group.slug, file.id, scanKey)) }
                }) { Text(stringResource(R.string.scan_file_for_items)) }
            },
            dismissButton = {
                TextButton(enabled = !saving, onClick = { fileAction = null }) { Text(stringResource(R.string.cancel)) }
            },
        ) else if (deleting) ConfirmInventoryAction(
            R.string.move_to_trash, stringResource(R.string.trash_file_confirmation, file.title), saving, actionFailure,
            close = { fileAction = null }, confirm = { mutate { api.trashFile(group.slug, file.id) } },
        ) else AlertDialog(
            onDismissRequest = { if (!saving) fileAction = null },
            title = { Text(stringResource(R.string.rename_file)) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(
                        title, { title = it.takeRunes(255) }, modifier = Modifier.fillMaxWidth(),
                        enabled = !saving, singleLine = true, label = { Text(stringResource(R.string.file_title)) },
                    )
                    ErrorText(actionFailure)
                    if (saving) LinearProgressIndicator(Modifier.fillMaxWidth())
                }
            },
            confirmButton = {
                Button(enabled = !saving && title.isNotBlank(), onClick = {
                    mutate { api.renameFile(group.slug, file.id, title) }
                }) { Text(stringResource(R.string.save)) }
            },
            dismissButton = {
                TextButton(enabled = !saving, onClick = { fileAction = null }) { Text(stringResource(R.string.cancel)) }
            },
        )
    }
}
