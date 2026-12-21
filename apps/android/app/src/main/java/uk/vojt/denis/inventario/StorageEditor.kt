package uk.vojt.denis.inventario

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch

@Composable
internal fun StorageEditor(
    isArea: Boolean, id: String?, parentId: String, group: Group, api: InventoryApi,
    places: List<Place>, areas: List<Area>, close: () -> Unit, saved: (deleted: Boolean) -> Unit,
) {
    val place = places.firstOrNull { !isArea && it.id == id }
    val area = areas.firstOrNull { isArea && it.id == id }
    val scope = rememberCoroutineScope()
    var name by rememberSaveable(id, isArea) { mutableStateOf(place?.name ?: area?.name.orEmpty()) }
    var address by rememberSaveable(id) { mutableStateOf(place?.address.orEmpty()) }
    var parent by rememberSaveable(id, parentId) { mutableStateOf(area?.locationId ?: parentId) }
    var pickingParent by remember { mutableStateOf(false) }
    var removing by rememberSaveable { mutableStateOf(false) }
    var failure by remember { mutableStateOf<Failure?>(null) }
    var busy by remember { mutableStateOf(false) }
    val title = when {
        isArea && id == null -> R.string.add_area
        isArea -> R.string.edit_area
        id == null -> R.string.add_location
        else -> R.string.edit_location
    }

    fun submit(delete: Boolean) {
        busy = true
        failure = null
        scope.launch {
            try {
                attempt({ failure = it }) {
                    if (delete && id != null) api.removeStorage(group.slug, isArea, id)
                    else if (isArea) api.saveArea(group.slug, id, name, parent)
                    else api.savePlace(group.slug, id, name, address)
                    saved(delete)
                }
            } finally { busy = false }
        }
    }

    AlertDialog(
        onDismissRequest = {
            if (!busy) {
                if (removing) removing = false else close()
            }
        },
        title = { Text(stringResource(if (removing) R.string.delete_place else title)) },
        text = {
            Column(
                Modifier.verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                if (removing) {
                    Text(stringResource(
                        if (isArea) R.string.remove_area_confirmation else R.string.remove_location_confirmation,
                        area?.name ?: place?.name.orEmpty(),
                    ))
                } else {
                    OutlinedTextField(
                        name, { name = it }, modifier = Modifier.fillMaxWidth(), enabled = !busy, singleLine = true,
                        label = { Text(stringResource(if (isArea) R.string.area_name else R.string.location_name)) },
                    )
                    if (isArea) {
                        Box {
                            OutlinedButton(onClick = { pickingParent = true }, enabled = !busy) {
                                Text(places.firstOrNull { it.id == parent }?.name ?: stringResource(R.string.location_name))
                            }
                            DropdownMenu(expanded = pickingParent, onDismissRequest = { pickingParent = false }) {
                                places.forEach { location ->
                                    DropdownMenuItem(text = { Text(location.name) }, onClick = {
                                        parent = location.id
                                        pickingParent = false
                                    })
                                }
                            }
                        }
                    } else {
                        OutlinedTextField(
                            address, { address = it }, modifier = Modifier.fillMaxWidth(), enabled = !busy,
                            label = { Text(stringResource(R.string.location_address)) },
                        )
                    }
                    if (id != null) TextButton(enabled = !busy, onClick = {
                        failure = null
                        removing = true
                    }) {
                        Text(stringResource(R.string.delete_place), color = MaterialTheme.colorScheme.error)
                    }
                }
                ErrorText(failure)
                if (busy) LinearProgressIndicator(Modifier.fillMaxWidth())
            }
        },
        confirmButton = {
            if (removing) Button(
                enabled = !busy, onClick = { submit(true) },
                colors = ButtonDefaults.buttonColors(containerColor = MaterialTheme.colorScheme.error),
            ) { Text(stringResource(R.string.delete_place)) }
            else Button(
                enabled = !busy && name.isNotBlank() && (!isArea || parent.isNotBlank()),
                onClick = { submit(false) },
            ) { Text(stringResource(R.string.save)) }
        },
        dismissButton = {
            TextButton(enabled = !busy, onClick = {
                if (removing) {
                    removing = false
                    failure = null
                } else close()
            }) { Text(stringResource(R.string.cancel)) }
        },
    )
}
