package uk.vojt.denis.inventario

import android.content.ActivityNotFoundException
import android.content.Context
import androidx.browser.customtabs.CustomTabsIntent
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.core.net.toUri

@Composable
internal fun WebTools(endpoint: Endpoint, group: Group) {
    val context = LocalContext.current
    var error by remember { mutableStateOf<Failure?>(null) }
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

    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
        LazyColumn(
            Modifier.widthIn(max = 780.dp).fillMaxSize(), contentPadding = PaddingValues(20.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            item {
                Text(stringResource(R.string.web_tools_intro), style = MaterialTheme.typography.bodyLarge,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                ErrorText(error)
            }
            items(routes, key = { it.first }) { (label, route) ->
                Surface(
                    onClick = {
                        error = null
                        try {
                            openWebTool(context, endpoint, *route.toTypedArray())
                        } catch (_: ActivityNotFoundException) {
                            error = Failure.Missing
                        }
                    },
                    modifier = Modifier.fillMaxWidth(), shape = MaterialTheme.shapes.large,
                    color = MaterialTheme.colorScheme.surface,
                ) {
                    Row(Modifier.padding(13.dp), horizontalArrangement = Arrangement.spacedBy(12.dp),
                        verticalAlignment = Alignment.CenterVertically) {
                        GlyphTile(Glyph.Link, size = 40.dp, glyphSize = 21.dp)
                        Text(stringResource(label), Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
                        GlyphIcon(Glyph.Arrow, Modifier.size(19.dp))
                    }
                }
            }
        }
    }
}

internal fun openWebTool(context: Context, endpoint: Endpoint, vararg route: String) {
    CustomTabsIntent.Builder().setShowTitle(true).build().launchUrl(context, endpoint.site(*route).toString().toUri())
}
