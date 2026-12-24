package uk.vojt.denis.inventario

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.dp

/** What the picture of the [account] opens. [inventory] is the open one if there are others to choose from. */
internal class AccountMenu(val account: Account, val inventory: String?, val open: () -> Unit)

/** Null on a wide screen, where the picture stands in the side column and not on each tab. */
internal val LocalAccountMenu = compositionLocalOf<AccountMenu?> { null }

internal fun Account.title(): String = name.ifBlank { email }

/** The same button on every tab: the other inventories and the settings, or only the settings if there is one inventory. */
@Composable
internal fun AccountButton(modifier: Modifier = Modifier, menu: AccountMenu? = LocalAccountMenu.current) {
    if (menu == null) return
    val label = stringResource(if (menu.inventory == null) R.string.settings else R.string.inventories_and_settings)
    Box(modifier.size(48.dp).clip(CircleShape).clickable(role = Role.Button, onClick = menu.open)
        .semantics { menu.inventory?.let { stateDescription = it } }.testTag("account"), contentAlignment = Alignment.Center) {
        Avatar(menu.account.title(), 36.dp, label)
    }
}

/** The inventories of the [account]. [settings] is null where the settings are already open. */
@Composable
internal fun InventorySheet(
    groups: List<Group>, open: String, account: Account?, failure: Failure?, retry: () -> Unit, dismiss: () -> Unit,
    choose: (String) -> Unit, create: () -> Unit, join: () -> Unit, settings: (() -> Unit)?,
) = AppSheet(dismiss, if (settings == null || account == null) stringResource(R.string.choose_group) else null, busy = false) {
    Column(Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState())) {
        if (settings != null && account != null) {
            Row(Modifier.fillMaxWidth().padding(start = 24.dp, end = 24.dp, bottom = 8.dp),
                horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
                Avatar(account.title(), 44.dp, stringResource(R.string.profile_photo))
                Column(Modifier.weight(1f)) {
                    Text(account.title(), style = MaterialTheme.typography.titleMedium)
                    if (account.name.isNotBlank()) Text(account.email, style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
            SectionLabel(stringResource(R.string.choose_group), 24.dp)
        }
        val readOnly = stringResource(R.string.read_only)
        groups.forEach { group ->
            val hint = listOfNotNull(group.currency, readOnly.takeUnless { group.canWrite }).joinToString(" · ")
            ChoiceRow(Choice(group.slug, group.title, Glyph.Box, hint), group.slug == open) { choose(group.slug) }
        }
        FailureRow(failure, retry, Modifier.padding(horizontal = 8.dp))
        HorizontalDivider()
        SheetAction(Glyph.Add, stringResource(R.string.new_inventory), click = create)
        SheetAction(Glyph.PersonAdd, stringResource(R.string.join_inventory), click = join)
        if (settings != null) {
            HorizontalDivider()
            SheetAction(Glyph.Settings, stringResource(R.string.settings), click = settings)
        }
    }
}
