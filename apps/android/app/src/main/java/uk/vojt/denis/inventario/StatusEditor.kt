package uk.vojt.denis.inventario

import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import java.time.LocalDate

@OptIn(ExperimentalLayoutApi::class)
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
    val selected = ItemStatus.entries.firstOrNull { it.code == status }
    val active = selected == ItemStatus.InUse
    val priceInput = price.asAmount()
    val sale = selected == ItemStatus.Sold
    val priceField = remember { MutableInteractionSource() }
    var asked by remember { mutableStateOf<Asked?>(null) }
    val problem = shownProblem(R.string.amount_error.takeIf { sale && !price.isAmount() }, priceField, asked) {
        price.canBecome(valid = String::isAmount)
    }

    AppSheet({ if (!busy) close() }, stringResource(R.string.change_status)) {
        SheetForm(failure, actions = {
            Button(enabled = !busy && selected != null, modifier = Modifier.weight(1f), onClick = {
                if (sale && !price.isAmount()) asked = Asked("price")
                else if (selected != null) save(selected, date.takeUnless { active }, note.takeUnless { active }.orEmpty(),
                    priceInput.takeIf { sale && it.isNotBlank() })
            }) { Text(stringResource(if (busy) R.string.saving else R.string.save)) }
        }) {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                ItemStatus.entries.forEach { option ->
                    FilterChip(option == selected, { status = option.code }, { Text(stringResource(option.label)) }, enabled = !busy)
                }
            }
            if (!active && selected != null) {
                DateField(date, R.string.status_date, !busy, required = true) { date = it }
                if (sale) OutlinedTextField(
                    price, { price = it }, modifier = Modifier.fillMaxWidth().focusWhenAsked("price", asked), enabled = !busy,
                    label = { Text(stringResource(R.string.sale_price_label, currency)) }, isError = problem != null,
                    supportingText = problem?.let { { Text(stringResource(it)) } }, interactionSource = priceField,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal), singleLine = true,
                    shape = MaterialTheme.shapes.medium,
                )
                OutlinedTextField(
                    note, { note = it.takeRunes(1024) }, modifier = Modifier.fillMaxWidth(), enabled = !busy,
                    label = { Text(stringResource(R.string.notes)) },
                    shape = MaterialTheme.shapes.medium,
                )
            }
        }
    }
}
