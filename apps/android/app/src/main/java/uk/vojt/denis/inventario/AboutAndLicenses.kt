package uk.vojt.denis.inventario

import androidx.annotation.StringRes
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp

private enum class LicenseDocument(@get:StringRes val label: Int, val asset: String) {
    Android(R.string.polyform_license, "LICENSE"),
    ThirdParty(R.string.third_party_notices, "THIRD_PARTY_NOTICES"),
}

@Composable
internal fun AboutAndLicensesButton() {
    var open by rememberSaveable { mutableStateOf(false) }
    TextButton(onClick = { open = true }) { Text(stringResource(R.string.about_and_licenses)) }
    if (open) AboutAndLicensesDialog(close = { open = false })
}

@Composable
private fun AboutAndLicensesDialog(close: () -> Unit) {
    val context = LocalContext.current
    var selected by rememberSaveable { mutableStateOf<LicenseDocument?>(null) }
    val license = remember(context, selected) {
        selected?.let { document ->
            runCatching { context.assets.open(document.asset).bufferedReader().use { it.readText() } }.getOrNull()
        }
    }

    AlertDialog(
        onDismissRequest = close,
        title = { Text(stringResource(R.string.about_and_licenses)) },
        text = {
            Column(
                Modifier.verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Text(stringResource(R.string.app_version, BuildConfig.VERSION_NAME))
                for (document in LicenseDocument.entries) {
                    val expanded = selected == document
                    TextButton(onClick = { selected = if (expanded) null else document }) {
                        Text(
                            if (expanded) stringResource(R.string.hide_license_text)
                            else stringResource(document.label),
                        )
                    }
                    if (expanded) {
                        SelectionContainer {
                            Text(
                                license ?: stringResource(R.string.license_text_unavailable),
                                style = MaterialTheme.typography.bodyMedium,
                            )
                        }
                    }
                }
            }
        },
        confirmButton = { TextButton(onClick = close) { Text(stringResource(R.string.close)) } },
    )
}
