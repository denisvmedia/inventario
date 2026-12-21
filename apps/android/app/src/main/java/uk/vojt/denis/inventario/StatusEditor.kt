package uk.vojt.denis.inventario

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun StatusEditor(
    item: Item, currency: String, busy: Boolean, failure: Failure?,
    close: () -> Unit, save: (ItemStatus, String?, String, String?) -> Unit,
) {
    var status by rememberSaveable { mutableStateOf(item.status) }
    var date by rememberSaveable {
        mutableStateOf(runCatching { LocalDate.parse(item.statusDate) }.getOrElse { LocalDate.now() }.toString())
    }
    var note by rememberSaveable { mutableStateOf(item.statusNote) }
    var price by rememberSaveable { mutableStateOf(item.salePrice) }
    var datePicker by rememberSaveable { mutableStateOf(false) }
    val selected = ItemStatus.entries.firstOrNull { it.code == status }
    val active = selected == ItemStatus.InUse
    val parsedDate = LocalDate.parse(date)
    val priceInput = price.trim().replace(',', '.')
    val sale = selected == ItemStatus.Sold
    val validPrice = !sale || priceInput.isEmpty() || priceInput.toBigDecimalOrNull()?.signum()?.let { it >= 0 } == true
    if (datePicker) {
        val picker = rememberDatePickerState(initialSelectedDateMillis = parsedDate.atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli())
        DatePickerDialog(
            onDismissRequest = { datePicker = false },
            confirmButton = {
                TextButton(enabled = picker.selectedDateMillis != null, onClick = {
                    picker.selectedDateMillis?.let {
                        date = Instant.ofEpochMilli(it).atOffset(ZoneOffset.UTC).toLocalDate().toString()
                    }
                    datePicker = false
                }) { Text(stringResource(R.string.apply_filters)) }
            },
            dismissButton = { TextButton(onClick = { datePicker = false }) { Text(stringResource(R.string.cancel)) } },
        ) { DatePicker(state = picker) }
        return
    }

    AlertDialog(
        onDismissRequest = { if (!busy) close() },
        title = { Text(stringResource(R.string.change_status)) },
        text = {
            Column(
                Modifier.verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                CatalogSelect(R.string.filter_status, status, ItemStatus.entries.map { it.code to stringResource(it.label) },
                    enabled = !busy) { status = it }
                if (!active && selected != null) {
                    OutlinedButton(onClick = { datePicker = true }, enabled = !busy) {
                        Text(stringResource(R.string.status_date_value,
                            parsedDate.format(DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM))))
                    }
                    OutlinedTextField(
                        note, { note = it.takeRunes(1024) }, modifier = Modifier.fillMaxWidth(), enabled = !busy,
                        label = { Text(stringResource(R.string.notes)) },
                    )
                    if (sale) OutlinedTextField(
                        price, { price = it }, modifier = Modifier.fillMaxWidth(), enabled = !busy,
                        label = { Text(stringResource(R.string.sale_price_label, currency)) }, isError = !validPrice,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal), singleLine = true,
                    )
                }
                ErrorText(failure)
                if (busy) LinearProgressIndicator(Modifier.fillMaxWidth())
            }
        },
        confirmButton = {
            Button(enabled = !busy && selected != null && validPrice, onClick = {
                if (selected != null) save(selected, date.takeUnless { active }, note.takeUnless { active }.orEmpty(),
                    priceInput.takeIf { sale && it.isNotBlank() })
            }) { Text(stringResource(R.string.save)) }
        },
        dismissButton = { TextButton(enabled = !busy, onClick = close) { Text(stringResource(R.string.cancel)) } },
    )
}
