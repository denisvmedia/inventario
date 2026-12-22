package uk.vojt.denis.inventario

import android.content.ActivityNotFoundException
import android.content.Intent
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.core.net.toUri
import java.util.Locale

@Composable
internal fun SettingsScreen(
    current: Active, group: Group, api: InventoryApi, back: () -> Unit, changeServer: () -> Unit, chooseGroup: (() -> Unit)?,
    signOut: suspend () -> Unit, open: (String) -> Unit,
) {
    val user = current.account ?: return
    val context = LocalContext.current
    val appearance = LocalAppearance.current
    var deleting by rememberSaveable { mutableStateOf(false) }
    var leaving by rememberSaveable { mutableStateOf(false) }
    var password by remember { mutableStateOf("") }
    var linkFailed by remember { mutableStateOf(false) }
    val mutation = rememberMutation()
    AppScreen(title = { ScreenTitle(stringResource(R.string.settings)) }, back = back) { padding ->
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(padding)) {
            Row(Modifier.padding(horizontal = 16.dp, vertical = 12.dp), horizontalArrangement = Arrangement.spacedBy(16.dp),
                verticalAlignment = Alignment.CenterVertically) {
                GlyphTile(Glyph.Person, 56.dp, 30.dp)
                Column {
                    Text(user.name.ifBlank { user.email }, style = MaterialTheme.typography.titleLarge)
                    if (user.name.isNotBlank()) Text(user.email, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
            SectionLabel(stringResource(R.string.settings_inventory))
            SettingsRow(Glyph.Box, group.name, stringResource(if (group.canWrite) R.string.current_inventory else R.string.read_only),
                chooseGroup)
            SettingsRow(Glyph.Report, stringResource(R.string.reports), stringResource(R.string.reports_hint)) { open("reports") }
            if (group.canWrite) SettingsRow(Glyph.Delete, stringResource(R.string.trash), stringResource(R.string.trash_description)) { open("trash") }
            SettingsRow(Glyph.Arrow, stringResource(R.string.web_tools), stringResource(R.string.web_tools_hint)) { open("web-tools") }
            SectionLabel(stringResource(R.string.settings_app))
            if (appearance.available) ListItem(
                headlineContent = { Text(stringResource(R.string.wallpaper_colors)) },
                supportingContent = { Text(stringResource(R.string.wallpaper_colors_hint)) },
                leadingContent = { GlyphIcon(Glyph.Photo) },
                trailingContent = { Switch(appearance.wallpaperColors, null) },
                modifier = Modifier.toggleable(appearance.wallpaperColors, role = Role.Switch) { appearance.wallpaperColors = it },
            )
            SettingsRow(Glyph.Server, stringResource(R.string.server), current.connection.endpoint.display, changeServer)
            SettingsRow(Glyph.Shield, stringResource(R.string.privacy), if (linkFailed) stringResource(R.string.error_open_link) else null) {
                val language = Locale.getDefault().language
                val localePath = if (language in setOf("cs", "ru")) "$language/" else ""
                linkFailed = try {
                    context.startActivity(Intent(Intent.ACTION_VIEW,
                        "https://denisvmedia.github.io/inventario/edge/${localePath}android/#privacy".toUri()))
                    false
                } catch (_: ActivityNotFoundException) { true }
            }
            SettingsRow(Glyph.Info, stringResource(R.string.about_and_licenses),
                stringResource(R.string.app_version, BuildConfig.VERSION_NAME)) { open("about") }
            SectionLabel(stringResource(R.string.settings_account))
            SettingsRow(Glyph.Logout, stringResource(R.string.sign_out)) { mutation.reset(); leaving = true }
            SheetAction(Glyph.Delete, stringResource(R.string.delete_account), danger = true) { mutation.reset(); deleting = true }
        }
    }
    if (leaving) ConfirmInventoryAction(R.string.sign_out, stringResource(R.string.sign_out_confirmation), mutation.busy, mutation.failure,
        close = { leaving = false }) { mutation.run({ leaving = false }, signOut) }
    if (deleting) {
        fun close() { deleting = false; password = ""; mutation.reset() }
        AlertDialog(
            onDismissRequest = { if (!mutation.busy) close() },
            title = { Text(stringResource(R.string.delete_account)) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Text(stringResource(R.string.delete_intro))
                    OutlinedTextField(
                        password, { password = it }, enabled = !mutation.busy, singleLine = true,
                        label = { Text(stringResource(R.string.password)) }, visualTransformation = PasswordVisualTransformation(),
                    )
                    if (mutation.failure != null) Text(stringResource(R.string.deletion_error), color = MaterialTheme.colorScheme.error)
                }
            },
            confirmButton = {
                TextButton(enabled = !mutation.busy && password.isNotBlank(),
                    colors = ButtonDefaults.textButtonColors(contentColor = MaterialTheme.colorScheme.error), onClick = {
                        mutation.run(::close) {
                            api.deleteAccount(password)
                            signOut()
                        }
                    }) { Text(stringResource(R.string.delete_confirm)) }
            },
            dismissButton = { TextButton(enabled = !mutation.busy, onClick = ::close) { Text(stringResource(R.string.cancel)) } },
        )
    }
}

@Composable
internal fun SettingsRow(glyph: Glyph, title: String, description: String? = null, open: (() -> Unit)? = null) = ListItem(
    headlineContent = { Text(title) }, supportingContent = description?.let { { Text(it) } }, leadingContent = { GlyphIcon(glyph) },
    trailingContent = if (open != null) { { GlyphIcon(Glyph.Chevron, tint = MaterialTheme.colorScheme.onSurfaceVariant) } } else null,
    modifier = if (open != null) Modifier.clickable(onClick = open) else Modifier,
)
