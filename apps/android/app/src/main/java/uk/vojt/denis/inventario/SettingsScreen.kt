package uk.vojt.denis.inventario

import android.content.ActivityNotFoundException
import android.content.Intent
import android.os.Build
import android.provider.Settings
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
import androidx.compose.ui.platform.LocalLocale
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import androidx.core.net.toUri
import java.util.Locale
import kotlinx.coroutines.launch

@Composable
internal fun SettingsScreen(
    current: Active, group: Group, api: InventoryApi, message: SnackbarHostState, back: (() -> Unit)?, changeServer: () -> Unit, chooseGroup: () -> Unit,
    refreshGroups: () -> Unit, signOut: suspend () -> Unit, open: (String) -> Unit,
) {
    val user = current.account ?: return
    val resources = LocalResources.current
    val scope = rememberCoroutineScope()
    var writing by rememberSaveable { mutableStateOf(false) }
    var deleting by rememberSaveable { mutableStateOf(false) }
    var leaving by rememberSaveable { mutableStateOf(false) }
    AppScreen(title = { ScreenTitle(stringResource(R.string.settings)) }, back = back, hidesOnScroll = false, fill = false) { padding ->
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(padding)) {
            Surface({ open("account") }, Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp), shape = MaterialTheme.shapes.large,
                color = MaterialTheme.colorScheme.surfaceContainer) {
                Row(Modifier.padding(16.dp), horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
                    Avatar(user.title(), 52.dp, stringResource(R.string.profile_photo))
                    Column(Modifier.weight(1f)) {
                        Text(user.title(), style = MaterialTheme.typography.titleMedium)
                        Text(stringResource(R.string.account_hint), style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    GlyphIcon(Glyph.Chevron, tint = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
            SectionLabel(stringResource(R.string.settings_inventory))
            SettingsRow(Glyph.Box, group.title, stringResource(if (group.canWrite) R.string.current_inventory else R.string.read_only), chooseGroup)
            SettingsRow(Glyph.Settings, stringResource(R.string.inventory_settings), stringResource(R.string.inventory_settings_hint)) { open("inventory") }
            SettingsRow(Glyph.Group, stringResource(R.string.members), stringResource(R.string.members_hint)) { open("members") }
            SettingsRow(Glyph.Bell, stringResource(R.string.notifications), stringResource(R.string.notifications_hint)) { open("notifications") }
            SectionLabel(stringResource(R.string.organize))
            SettingsRow(Glyph.Tag, stringResource(R.string.web_tags)) { open("tags") }
            SettingsRow(Glyph.Category, stringResource(R.string.web_item_types)) { open("types") }
            SettingsRow(Glyph.Store, stringResource(R.string.web_sellers)) { open("sellers") }
            SettingsRow(Glyph.Fields, stringResource(R.string.web_custom_fields)) { open("fields") }
            SettingsRow(Glyph.Bookmark, stringResource(R.string.saved_views)) { open("views") }
            SectionLabel(stringResource(R.string.settings_data))
            SettingsRow(Glyph.Report, stringResource(R.string.reports), stringResource(R.string.reports_hint)) { open("reports") }
            SettingsRow(Glyph.Qr, stringResource(R.string.area_labels), stringResource(R.string.area_labels_hint)) { open("labels") }
            if (group.canManagePlaces) SettingsRow(Glyph.Backup, stringResource(R.string.web_backups), stringResource(R.string.backups_hint)) { open("backups") }
            if (group.canWrite) SettingsRow(Glyph.Delete, stringResource(R.string.trash), stringResource(R.string.trash_description)) { open("trash") }
            SectionLabel(stringResource(R.string.settings_app))
            AppSettings(current, changeServer.takeUnless { current.borrowed }, open) {
                SettingsRow(Glyph.Mail, stringResource(R.string.feedback), stringResource(R.string.feedback_hint)) { writing = true }
            }
            // An operator who uses the app as somebody else ends that in the strip above.
            if (!current.borrowed) {
                SectionLabel(stringResource(R.string.settings_account))
                SettingsRow(Glyph.Logout, stringResource(R.string.sign_out)) { leaving = true }
                SheetAction(Glyph.Delete, stringResource(R.string.delete_account), danger = true, edge = 16.dp) { deleting = true }
            }
        }
    }
    if (writing) FeedbackSheet(api, { writing = false }) {
        writing = false
        scope.launch { message.showSnackbar(resources.getString(R.string.feedback_sent)) }
    }
    if (leaving) ConfirmSignOut({ leaving = false }, signOut)
    // A refused deletion can already have taken inventories away.
    if (deleting) DeleteAccountSheet(api, { deleting = false; refreshGroups() }, copy = { deleting = false; open("personal-export") }, signOut)
}

/**
 * The last question before the server deletes the account. An account that signs in with another service can have no password, and the
 * server asks only the others for one. Until the app knows, nothing can be deleted.
 */
@Composable
internal fun DeleteAccountSheet(api: InventoryApi, close: () -> Unit, copy: () -> Unit, signOut: suspend () -> Unit) {
    val mutation = rememberMutation()
    val (me, failure, reload) = rememberLoaded { Record.of(api.call("auth", "me")) }
    val needsPassword = me?.hasPassword
    var password by remember { mutableStateOf("") }
    val wrong = mutation.failure == Failure.WrongPassword
    val asked = remember(wrong, needsPassword) { if (needsPassword == true && mutation.failure != null) Asked("password") else null }
    AppSheet(close, stringResource(R.string.delete_account), mutation.busy) {
        SheetForm(mutation.failure.takeUnless { wrong }, actions = {
            Button({
                mutation.run(close) {
                    try { api.deleteAccount(password.takeIf { needsPassword == true }) } catch (error: AppError) {
                        // The server wants a password that the account has got since the profile was loaded.
                        if (needsPassword == false && error.status == 400) reload()
                        throw error
                    }
                    signOut()
                }
            }, Modifier.weight(1f), enabled = !mutation.busy && (needsPassword == false || needsPassword == true && password.isNotBlank()),
                colors = ButtonDefaults.buttonColors(MaterialTheme.colorScheme.error, MaterialTheme.colorScheme.onError)) {
                Text(stringResource(R.string.delete_confirm))
            }
        }) {
            Text(stringResource(R.string.delete_intro) + unsentText(LocalContext.current.uploads.size), color = MaterialTheme.colorScheme.onSurfaceVariant)
            Column {
                Text(stringResource(R.string.delete_copy_hint), color = MaterialTheme.colorScheme.onSurfaceVariant)
                TextButton(copy, enabled = !mutation.busy, contentPadding = PaddingValues(0.dp)) { Text(stringResource(R.string.personal_export)) }
            }
            FailureRow(failure, reload)
            when (needsPassword) {
                null -> if (failure == null) LinearProgressIndicator(Modifier.fillMaxWidth())
                true -> PasswordField(password, { password = it; mutation.reset() }, stringResource(R.string.password),
                    Modifier.focusWhenAsked("password", asked), enabled = !mutation.busy, isError = wrong,
                    support = stringResource(R.string.error_wrong_password).takeIf { wrong })
                false -> Text(stringResource(R.string.delete_no_password), color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}

@Composable
internal fun ConfirmSignOut(close: () -> Unit, signOut: suspend () -> Unit) {
    val mutation = rememberMutation()
    ConfirmInventoryAction(R.string.sign_out, stringResource(R.string.sign_out_confirmation) + unsentText(LocalContext.current.uploads.size),
        mutation.busy, mutation.failure, close) { mutation.run(close, signOut) }
}

/** The settings of the app itself. [changeServer] is null where the server cannot be changed, and [support] comes before the version. */
@Composable
internal fun AppSettings(current: Active, changeServer: (() -> Unit)?, open: (String) -> Unit, support: @Composable () -> Unit = {}) {
    val context = LocalContext.current
    val appearance = LocalAppearance.current
    var theming by rememberSaveable { mutableStateOf(false) }
    var linkFailed by remember { mutableStateOf(false) }
    val guide = stringResource(R.string.guide_page)
    val themes = listOf(Choice("system", stringResource(R.string.theme_system)), Choice("light", stringResource(R.string.theme_light)),
        Choice("dark", stringResource(R.string.theme_dark)))
    SettingsRow(Glyph.Lock, stringResource(R.string.app_lock), lockSummary(context.appLock.state)) { open("app-lock") }
    SettingsRow(Glyph.Contrast, stringResource(R.string.theme), themes.first { it.key == appearance.theme }.label) { theming = true }
    // The system keeps the language of one app since Android 13.
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) SettingsRow(Glyph.Translate, stringResource(R.string.language),
        LocalLocale.current.platformLocale.run { getDisplayLanguage(this).replaceFirstChar { it.titlecase(this) } }) {
        runCatching { context.startActivity(Intent(Settings.ACTION_APP_LOCALE_SETTINGS, "package:${context.packageName}".toUri())) }
    }
    if (appearance.available) ListItem(
        headlineContent = { Text(stringResource(R.string.wallpaper_colors)) },
        supportingContent = { Text(stringResource(R.string.wallpaper_colors_hint)) },
        leadingContent = { GlyphIcon(Glyph.Photo) },
        trailingContent = { Switch(appearance.wallpaperColors, null) },
        modifier = Modifier.toggleable(appearance.wallpaperColors, role = Role.Switch) { appearance.wallpaperColors = it },
    )
    if (changeServer != null) SettingsRow(Glyph.Server, stringResource(R.string.server), current.connection.endpoint.label, changeServer)
    SettingsRow(Glyph.Shield, stringResource(R.string.privacy), if (linkFailed) stringResource(R.string.error_open_link) else null) {
        val language = Locale.getDefault().language
        val localePath = if (language in setOf("cs", "ru")) "$language/" else ""
        linkFailed = try {
            context.startActivity(Intent(Intent.ACTION_VIEW,
                "https://denisvmedia.github.io/inventario/edge/$localePath$guide/#privacy".toUri()))
            false
        } catch (_: ActivityNotFoundException) { true }
    }
    support()
    SettingsRow(Glyph.Info, stringResource(R.string.about_and_licenses),
        stringResource(R.string.app_version, BuildConfig.VERSION_NAME)) { open("about") }
    if (theming) ChoiceSheet(stringResource(R.string.theme), themes, appearance.theme, { theming = false }) { appearance.theme = it; theming = false }
}

@Composable
internal fun SettingsRow(glyph: Glyph, title: String, description: String? = null, open: (() -> Unit)? = null) = ListItem(
    headlineContent = { Text(title) }, supportingContent = description?.let { { Text(it) } }, leadingContent = { GlyphIcon(glyph) },
    trailingContent = if (open != null) { { GlyphIcon(Glyph.Chevron, tint = MaterialTheme.colorScheme.onSurfaceVariant) } } else null,
    modifier = if (open != null) Modifier.clickable(onClick = open) else Modifier,
)
