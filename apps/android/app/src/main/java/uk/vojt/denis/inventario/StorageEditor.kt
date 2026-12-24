package uk.vojt.denis.inventario

import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun StorageEditor(
    isArea: Boolean, id: String?, parentId: String, group: Group, api: InventoryApi,
    places: List<Place>, areas: List<Area>, close: () -> Unit, saved: (deleted: Boolean) -> Unit,
) {
    val place = places.firstOrNull { !isArea && it.id == id }
    val area = areas.firstOrNull { isArea && it.id == id }
    var name by rememberSaveable(id, isArea) { mutableStateOf(place?.name ?: area?.name.orEmpty()) }
    var address by rememberSaveable(id) { mutableStateOf(place?.address.orEmpty()) }
    var parent by rememberSaveable(id, parentId) { mutableStateOf(area?.locationId ?: parentId) }
    var icon by rememberSaveable(id, isArea) { mutableStateOf(place?.icon ?: area?.icon.orEmpty()) }
    var description by rememberSaveable(id) { mutableStateOf(place?.description.orEmpty()) }
    var removing by rememberSaveable { mutableStateOf(false) }
    val mutation = rememberMutation()
    val enabled = !mutation.busy
    val title = when {
        isArea && id == null -> R.string.add_area
        isArea -> R.string.edit_area
        id == null -> R.string.add_location
        else -> R.string.edit_location
    }

    if (removing && id != null) ConfirmInventoryAction(
        R.string.delete_place,
        stringResource(if (isArea) R.string.remove_area_confirmation else R.string.remove_location_confirmation,
            area?.name ?: place?.name.orEmpty()),
        mutation.busy, mutation.failure, close = { mutation.reset(); removing = false },
        confirm = { mutation.run({ saved(true) }) { api.removeStorage(group.slug, isArea, id) } },
    ) else AppSheet({ if (enabled) close() }, stringResource(title)) {
        SheetForm(mutation.failure, actions = {
            if (id != null) OutlinedButton(enabled = enabled, onClick = { mutation.reset(); removing = true },
                colors = ButtonDefaults.outlinedButtonColors(contentColor = MaterialTheme.colorScheme.error)) {
                Text(stringResource(R.string.delete_place))
            }
            Button(
                enabled = enabled && name.isNotBlank() && (!isArea || parent.isNotBlank()), modifier = Modifier.weight(1f),
                onClick = {
                    mutation.run({ saved(false) }) {
                        if (isArea) api.saveArea(group.slug, id, name, parent, icon)
                        else api.savePlace(group.slug, id, name, address, icon, description)
                    }
                },
            ) { Text(stringResource(if (mutation.busy) R.string.saving else R.string.save)) }
        }) {
            OutlinedTextField(
                name, { name = it.takeRunes(200) }, modifier = Modifier.fillMaxWidth(), enabled = enabled, singleLine = true,
                label = { Text(stringResource(if (isArea) R.string.area_name else R.string.location_name)) },
                shape = MaterialTheme.shapes.medium,
            )
            if (isArea) if (places.size > 1) FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                places.forEach { location ->
                    FilterChip(parent == location.id, { parent = location.id }, { Text(location.name) }, enabled = enabled)
                }
            } else Unit else {
                OutlinedTextField(
                    description, { description = it.replace('\n', ' ').takeRunes(200) }, modifier = Modifier.fillMaxWidth(), enabled = enabled,
                    label = { Text(stringResource(R.string.description)) }, shape = MaterialTheme.shapes.medium,
                )
                OutlinedTextField(
                    address, { address = it.takeRunes(2000) }, modifier = Modifier.fillMaxWidth(), enabled = enabled,
                    label = { Text(stringResource(R.string.location_address)) },
                    shape = MaterialTheme.shapes.medium,
                )
            }
            IconPicker(if (isArea) areaIcons else placeIcons, icon, enabled) { icon = it }
        }
    }
}
