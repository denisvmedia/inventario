package uk.vojt.denis.inventario

import android.content.ActivityNotFoundException
import androidx.compose.foundation.Image
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

@Composable
internal fun TrackingScreen(
    group: Group, endpoint: Endpoint, api: InventoryApi, kind: TrackingKind,
    photos: CoverPhotos, reload: Int, openItem: (String) -> Unit,
) {
    val context = LocalContext.current
    val filters = when (kind) {
        TrackingKind.Loans -> listOf("open" to R.string.tracking_open, "overdue" to R.string.tracking_overdue,
            "returned" to R.string.tracking_returned)
        TrackingKind.Service -> listOf("open" to R.string.tracking_open, "overdue" to R.string.tracking_overdue,
            "completed" to R.string.tracking_completed)
        TrackingKind.Warranties -> listOf(WarrantyState.Expiring, WarrantyState.Active, WarrantyState.Expired)
            .map { it.code to it.label }
        TrackingKind.Upcoming -> listOf(30, 60, 90).map { it.toString() to R.string.tracking_days }
    }
    var filter by rememberSaveable(group.slug, kind) { mutableStateOf(filters.first().first) }
    var refresh by remember { mutableIntStateOf(0) }
    var awaitingBrowser by rememberSaveable { mutableStateOf(false) }
    var result by remember(api, kind, filter, reload, refresh) { mutableStateOf<Page<TrackingEntry>?>(null) }
    var page by remember(api, kind, filter, reload, refresh) { mutableIntStateOf(1) }
    var retry by remember { mutableIntStateOf(0) }
    var failure by remember { mutableStateOf<Failure?>(null) }
    var browserError by remember { mutableStateOf<Failure?>(null) }
    var loading by remember { mutableStateOf(false) }
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) {
        if (awaitingBrowser) {
            awaitingBrowser = false
            refresh++
        }
    }
    LaunchedEffect(api, kind, filter, page, reload, retry, refresh) {
        failure = null
        loading = true
        try {
            attempt({ failure = it }) {
                val next = api.tracking(group.slug, kind, filter, page)
                result = next.copy(entries = (result?.entries.orEmpty() + next.entries).distinctBy(TrackingEntry::id))
            }
        } finally { loading = false }
    }
    val colors = MaterialTheme.colorScheme
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
        Column(Modifier.widthIn(max = 780.dp).fillMaxSize()) {
            Column(
                Modifier.fillMaxWidth().padding(horizontal = 18.dp, vertical = 6.dp),
                verticalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                CatalogSelect(
                    if (kind == TrackingKind.Upcoming) R.string.tracking_period else R.string.filter_status,
                    filter,
                    filters.map { (value, label) ->
                        value to if (kind == TrackingKind.Upcoming) stringResource(label, value.toInt())
                        else stringResource(label)
                    },
                ) { filter = it }
                ErrorText(failure)
                if (failure != null) TextButton(onClick = { retry++ }) { Text(stringResource(R.string.retry)) }
                ErrorText(browserError)
                TextButton(onClick = {
                    browserError = null
                    try {
                        openWebTool(context, endpoint, "g", group.slug, kind.webPath)
                        awaitingBrowser = true
                    } catch (_: ActivityNotFoundException) {
                        browserError = Failure.Missing
                    }
                }) {
                    GlyphIcon(Glyph.Arrow, Modifier.size(16.dp))
                    Spacer(Modifier.width(6.dp))
                    Text(stringResource(R.string.open_in_browser))
                }
            }
            if (loading) LinearProgressIndicator(Modifier.fillMaxWidth())
            key(filter, refresh) {
                LazyColumn(
                    modifier = Modifier.fillMaxWidth().weight(1f),
                    contentPadding = PaddingValues(start = 18.dp, end = 18.dp, top = 8.dp, bottom = 22.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    if (result?.entries?.isEmpty() == true && failure == null) item {
                        EmptyInventory(kind.glyph, stringResource(R.string.tracking_empty))
                    }
                    items(result?.entries.orEmpty(), key = TrackingEntry::id) { entry ->
                        val shape = MaterialTheme.shapes.large
                        val card = Modifier.fillMaxWidth().border(1.dp, colors.outlineVariant, shape)
                        val content: @Composable () -> Unit = {
                            Row(
                                Modifier.padding(12.dp), horizontalArrangement = Arrangement.spacedBy(12.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                val photo = photos.rememberCover(entry.cover, CoverSize.Row)
                                if (photo == null) GlyphTile(entry.glyph, size = 56.dp)
                                else Image(photo.asImageBitmap(), null, Modifier.size(56.dp).clip(MaterialTheme.shapes.medium),
                                    contentScale = ContentScale.Crop)
                                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                    Text(entry.name.ifBlank { entry.detail.ifBlank { stringResource(entry.label) } },
                                        style = MaterialTheme.typography.titleMedium)
                                    if (entry.name.isNotBlank() && entry.detail.isNotBlank()) {
                                        Text(entry.detail, style = MaterialTheme.typography.bodyMedium)
                                    }
                                    TrackingEntryStatus(entry)
                                }
                                if (entry.itemId.isNotBlank()) GlyphIcon(Glyph.Chevron, Modifier.size(18.dp))
                            }
                        }
                        if (entry.itemId.isBlank()) Surface(modifier = card, shape = shape, color = colors.surface,
                            content = content)
                        else Surface(onClick = { openItem(entry.itemId) }, modifier = card, shape = shape,
                            color = colors.surface, content = content)
                    }
                    if (result?.hasMore == true && failure == null) item {
                        TextButton(onClick = { page++ }, enabled = !loading) { Text(stringResource(R.string.load_more)) }
                    }
                }
            }
        }
    }
}

@Composable
internal fun TrackingBadge(label: Int, warning: Boolean = false, modifier: Modifier = Modifier) {
    val colors = MaterialTheme.colorScheme
    Surface(
        modifier = modifier,
        shape = MaterialTheme.shapes.small,
        color = if (warning) colors.errorContainer else colors.secondaryContainer,
        contentColor = if (warning) colors.onErrorContainer else colors.onSecondaryContainer,
    ) {
        Text(stringResource(label), Modifier.padding(horizontal = 7.dp, vertical = 3.dp),
            style = MaterialTheme.typography.labelSmall)
    }
}

@Composable
internal fun TrackingEntryStatus(entry: TrackingEntry) {
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        TrackingBadge(entry.label, entry.warning)
        if (entry.date.isNotBlank()) {
            val date = trackingDate(entry.date)
            Text(
                if (entry.warning && entry.label in setOf(R.string.lent_out, R.string.in_service)) {
                    stringResource(R.string.tracking_overdue_date, date)
                } else date,
                style = MaterialTheme.typography.bodySmall,
                color = if (entry.warning) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}

@Composable
internal fun trackingDate(value: String): String {
    val locale = LocalConfiguration.current.locales[0]
    return runCatching {
        LocalDate.parse(value).format(DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM).withLocale(locale))
    }.getOrDefault(value)
}
