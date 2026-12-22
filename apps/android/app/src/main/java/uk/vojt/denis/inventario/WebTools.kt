package uk.vojt.denis.inventario

import android.content.ActivityNotFoundException
import android.content.Context
import androidx.browser.customtabs.CustomTabsIntent
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.core.net.toUri

@Composable
internal fun WebTools(endpoint: Endpoint, group: Group, back: () -> Unit) {
    val context = LocalContext.current
    var failed by remember { mutableStateOf(false) }
    val routes = buildList {
        val groupPath = listOf("g", group.slug)
        add(R.string.web_loans to groupPath + "lent")
        add(R.string.web_services to groupPath + "in-service")
        add(R.string.web_maintenance to groupPath + "maintenance")
        add(R.string.report_warranty to groupPath + "warranties")
        add(R.string.web_upcoming to groupPath + "upcoming")
        add(R.string.web_tags to groupPath + "tags")
        add(R.string.web_sellers to groupPath + "sellers")
        add(R.string.web_item_types to groupPath + "item-types")
        add(R.string.web_custom_fields to groupPath + "custom-fields")
        add(R.string.web_insurance to groupPath + listOf("reports", "insurance"))
        if (group.canManagePlaces) add(R.string.web_backups to groupPath + "exports")
        add(R.string.web_members to groupPath + "members")
        if (group.canManagePlaces) add(R.string.web_group to listOf("groups", group.id, "settings"))
        add(R.string.web_profile to listOf("profile"))
        add(R.string.web_account to listOf("settings"))
    }

    AppScreen(title = { ScreenTitle(stringResource(R.string.web_tools)) }, back = back) { padding ->
        LazyColumn(Modifier.fillMaxSize(), contentPadding = padding) {
            item {
                Text(stringResource(R.string.web_tools_intro), Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                if (failed) Notice(Glyph.Error, stringResource(R.string.error_open_link))
            }
            items(routes, key = { it.first }) { (label, route) ->
                ListItem(
                    headlineContent = { Text(stringResource(label)) },
                    trailingContent = { GlyphIcon(Glyph.Arrow, tint = MaterialTheme.colorScheme.onSurfaceVariant) },
                    modifier = Modifier.clickable {
                        failed = try {
                            openWebTool(context, endpoint, *route.toTypedArray())
                            false
                        } catch (_: ActivityNotFoundException) { true }
                    },
                )
            }
        }
    }
}

internal fun openWebTool(context: Context, endpoint: Endpoint, vararg route: String) {
    CustomTabsIntent.Builder().setShowTitle(true).build().launchUrl(context, endpoint.site(*route).toString().toUri())
}
