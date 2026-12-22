package uk.vojt.denis.inventario

import androidx.annotation.StringRes
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.activity.compose.BackHandler

private enum class LicenseDocument(@get:StringRes val label: Int, val asset: String) {
    Android(R.string.polyform_license, "LICENSE"),
    ThirdParty(R.string.third_party_notices, "THIRD_PARTY_NOTICES"),
}

/** Entry for the screens before sign-in, which have no navigation of their own. */
@Composable
internal fun AboutAndLicensesButton() {
    var open by rememberSaveable { mutableStateOf(false) }
    TextButton(onClick = { open = true }) { Text(stringResource(R.string.about_and_licenses)) }
    if (open) Dialog({ open = false }, DialogProperties(usePlatformDefaultWidth = false)) {
        Surface(Modifier.fillMaxSize()) { AboutScreen { open = false } }
    }
}

@Composable
internal fun AboutScreen(back: () -> Unit) {
    val context = LocalContext.current
    var selected by rememberSaveable { mutableStateOf<LicenseDocument?>(null) }
    val document = selected
    BackHandler(enabled = document != null) { selected = null }
    AppScreen(
        title = { ScreenTitle(stringResource(document?.label ?: R.string.about_and_licenses)) },
        back = { if (document != null) selected = null else back() },
    ) { padding ->
        if (document == null) Column(Modifier.verticalScroll(rememberScrollState()).padding(padding)) {
            SettingsRow(Glyph.Info, stringResource(R.string.app_name), stringResource(R.string.app_version, BuildConfig.VERSION_NAME))
            LicenseDocument.entries.forEach { SettingsRow(Glyph.Document, stringResource(it.label)) { selected = it } }
        } else {
            val text = remember(document) {
                runCatching { context.assets.open(document.asset).bufferedReader().use { it.readText() } }.getOrNull()
            } ?: stringResource(R.string.license_text_unavailable)
            // One text of this length is slow to lay out, so it is shown by paragraph.
            SelectionContainer {
                LazyColumn(Modifier.fillMaxSize(), contentPadding = padding) {
                    items(text.split("\n\n")) {
                        Text(it, Modifier.padding(horizontal = 16.dp, vertical = 6.dp), style = MaterialTheme.typography.bodyMedium)
                    }
                }
            }
        }
    }
}
