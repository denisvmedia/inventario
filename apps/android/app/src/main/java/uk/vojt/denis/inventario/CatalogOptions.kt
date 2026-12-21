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

internal enum class ItemStatus(val code: String, val label: Int) {
    InUse("in_use", R.string.status_in_use),
    Sold("sold", R.string.status_sold),
    Lost("lost", R.string.status_lost),
    Disposed("disposed", R.string.status_disposed),
    WrittenOff("written_off", R.string.status_written_off),
    Donated("donated", R.string.status_donated),
    Stolen("stolen", R.string.status_stolen),
}

@Composable
internal fun CatalogOptions(
    group: Group, api: InventoryApi, areas: List<Area>, places: List<Place>,
    selectedArea: String, unassigned: Boolean, type: String, status: String, sort: String,
    warranty: String, onlyLent: Boolean, close: () -> Unit,
    apply: (area: String, unassigned: Boolean, type: String, status: String, sort: String, warranty: String, lent: Boolean) -> Unit,
) {
    var pendingArea by rememberSaveable { mutableStateOf(selectedArea) }
    var onlyUnassigned by rememberSaveable { mutableStateOf(unassigned) }
    var pendingType by rememberSaveable { mutableStateOf(type) }
    var pendingStatus by rememberSaveable { mutableStateOf(status) }
    var pendingSort by rememberSaveable { mutableStateOf(sort) }
    var pendingWarranty by rememberSaveable { mutableStateOf(warranty) }
    var pendingLent by rememberSaveable { mutableStateOf(onlyLent) }
    var pickingArea by rememberSaveable { mutableStateOf(false) }
    var types by remember { mutableStateOf<List<ItemType>>(emptyList()) }
    var failure by remember { mutableStateOf<Failure?>(null) }
    var retry by remember { mutableIntStateOf(0) }
    LaunchedEffect(api, retry) {
        failure = null
        attempt({ failure = it }) { types = api.itemTypes(group.slug) }
    }

    if (pickingArea) {
        AreaDialog(areas, places, stringResource(R.string.all_areas), {
            pendingArea = it
            onlyUnassigned = false
            pickingArea = false
        }, extra = {
            TextButton(onClick = {
                pendingArea = ""
                onlyUnassigned = true
                pickingArea = false
            }) { Text(stringResource(R.string.unassigned)) }
        }, dismiss = { pickingArea = false })
        return
    }

    AlertDialog(
        onDismissRequest = close,
        title = { Text(stringResource(R.string.filters_and_sort)) },
        text = {
            Column(
                Modifier.verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                val location = areas.firstOrNull { it.id == pendingArea }
                Text(stringResource(R.string.area), style = MaterialTheme.typography.labelLarge)
                OutlinedButton(onClick = { pickingArea = true }, modifier = Modifier.fillMaxWidth()) {
                    Text(when {
                        onlyUnassigned -> stringResource(R.string.unassigned)
                        location != null -> location.name
                        else -> stringResource(R.string.all_areas)
                    })
                }
                CatalogSelect(R.string.filter_type, pendingType, listOf("" to stringResource(R.string.all_types)) +
                    types.map { it.slug to itemTypeLabel(it) }) { pendingType = it }
                ErrorText(failure)
                if (failure != null) TextButton(onClick = { retry++ }) { Text(stringResource(R.string.retry)) }
                CatalogSelect(R.string.filter_status, pendingStatus, listOf("" to stringResource(R.string.all_statuses)) +
                    ItemStatus.entries.map { it.code to stringResource(it.label) }) { pendingStatus = it }
                CatalogSelect(R.string.report_warranty, pendingWarranty, listOf("" to stringResource(R.string.all_statuses)) +
                    WarrantyState.entries.map { it.code to stringResource(it.label) }) { pendingWarranty = it }
                FilterChip(selected = pendingLent, onClick = { pendingLent = !pendingLent },
                    label = { Text(stringResource(R.string.only_lent_out)) })
                CatalogSelect(R.string.sort_items, pendingSort, listOf(
                    "" to stringResource(R.string.sort_name),
                    "-name" to stringResource(R.string.sort_name_desc),
                    "-registered_date" to stringResource(R.string.sort_newest),
                    "registered_date" to stringResource(R.string.sort_oldest),
                    "-current_price" to stringResource(R.string.sort_value),
                )) { pendingSort = it }
            }
        },
        confirmButton = {
            Button(onClick = { apply(pendingArea, onlyUnassigned, pendingType, pendingStatus, pendingSort, pendingWarranty, pendingLent) }) {
                Text(stringResource(R.string.apply_filters))
            }
        },
        dismissButton = { TextButton(onClick = close) { Text(stringResource(R.string.cancel)) } },
    )
}

@Composable
internal fun CatalogSelect(
    label: Int, selected: String, options: List<Pair<String, String>>, enabled: Boolean = true, change: (String) -> Unit,
) {
    var open by remember { mutableStateOf(false) }
    Column {
        Text(stringResource(label), style = MaterialTheme.typography.labelLarge)
        Box {
            OutlinedButton(onClick = { open = true }, enabled = enabled, modifier = Modifier.fillMaxWidth()) {
                Text(options.firstOrNull { it.first == selected }?.second ?: selected)
            }
            DropdownMenu(expanded = open, onDismissRequest = { open = false }, modifier = Modifier.heightIn(max = 320.dp)) {
                options.forEach { (key, name) ->
                    DropdownMenuItem(text = { Text(name) }, onClick = {
                        change(key)
                        open = false
                    })
                }
            }
        }
    }
}
