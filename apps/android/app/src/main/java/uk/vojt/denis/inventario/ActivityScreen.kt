package uk.vojt.denis.inventario

import android.content.ActivityNotFoundException
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleResumeEffect
import kotlinx.coroutines.launch
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

private val activityTabs = listOf(TrackingKind.Upcoming, TrackingKind.Loans, TrackingKind.Service, TrackingKind.Warranties)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun ActivityScreen(
    group: Group, endpoint: Endpoint, api: InventoryApi, photos: Photos, reload: Int, openItem: (String) -> Unit,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val pager = rememberPagerState { activityTabs.size }
    var refresh by remember { mutableIntStateOf(0) }
    var awaitingBrowser by rememberSaveable { mutableStateOf(false) }
    LifecycleResumeEffect(Unit) {
        // Records may have changed in the browser tab.
        if (awaitingBrowser) {
            awaitingBrowser = false
            refresh++
        }
        onPauseOrDispose {}
    }
    AppScreen(
        title = { ScreenTitle(stringResource(R.string.activity)) }, hidesOnScroll = false,
        actions = {
            IconButton(onClick = {
                try {
                    openWebTool(context, endpoint, "g", group.slug, activityTabs[pager.currentPage].webPath)
                    awaitingBrowser = true
                } catch (_: ActivityNotFoundException) {
                    awaitingBrowser = false
                }
            }) { GlyphIcon(Glyph.Arrow, description = stringResource(R.string.open_in_browser)) }
        },
    ) { padding ->
        Column(Modifier.fillMaxSize().padding(top = padding.calculateTopPadding())) {
            PrimaryScrollableTabRow(pager.currentPage, edgePadding = 8.dp, containerColor = MaterialTheme.colorScheme.surface) {
                activityTabs.forEachIndexed { index, kind ->
                    Tab(pager.currentPage == index, { scope.launch { pager.animateScrollToPage(index) } },
                        text = { Text(stringResource(kind.label)) })
                }
            }
            HorizontalPager(pager, Modifier.fillMaxSize(), key = { activityTabs[it].name }) { page ->
                ActivityList(activityTabs[page], group, api, photos, reload + refresh, { refresh++ },
                    padding.calculateBottomPadding(), openItem)
            }
        }
    }
}

@Composable
private fun ActivityList(
    kind: TrackingKind, group: Group, api: InventoryApi, photos: Photos, reload: Int, refresh: () -> Unit,
    bottom: androidx.compose.ui.unit.Dp, openItem: (String) -> Unit,
) {
    val filters = when (kind) {
        TrackingKind.Loans -> listOf("open" to R.string.tracking_open, "overdue" to R.string.tracking_overdue,
            "returned" to R.string.tracking_returned)
        TrackingKind.Service -> listOf("open" to R.string.tracking_open, "overdue" to R.string.tracking_overdue,
            "completed" to R.string.tracking_completed)
        TrackingKind.Warranties -> listOf(WarrantyState.Expiring, WarrantyState.Active, WarrantyState.Expired)
            .map { it.code to it.label }
        TrackingKind.Upcoming -> listOf(30, 60, 90).map { it.toString() to R.string.tracking_days }
    }
    var filter by rememberSaveable { mutableStateOf(filters.first().first) }
    val list = rememberPaged(api, kind, filter, reload = reload) { page -> api.tracking(group.slug, kind, filter, page) }
    Refreshable(list.pulled, { list.pulled = true; refresh() }, 0.dp) {
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = bottom + 16.dp)) {
            item(key = "filters") {
                LazyRow(contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    items(filters, key = { it.first }) { (key, label) ->
                        FilterChip(filter == key, { filter = key }, {
                            Text(if (kind == TrackingKind.Upcoming) stringResource(label, key.toInt()) else stringResource(label))
                        })
                    }
                }
            }
            paged(list, TrackingEntry::id, { EmptyInventory(kind.glyph, stringResource(R.string.tracking_empty)) }) { entry ->
                val photo = photos.rememberCover(entry.cover, CoverSize.Row)
                val date = entry.date.takeIf(String::isNotBlank)
                ListItem(
                    headlineContent = {
                        Text(entry.name.ifBlank { entry.detail.ifBlank { stringResource(entry.label) } }, maxLines = 2,
                            overflow = TextOverflow.Ellipsis)
                    },
                    supportingContent = {
                        Column {
                            if (entry.name.isNotBlank() && entry.detail.isNotBlank()) Text(entry.detail)
                            if (date != null) TrackingDate(entry)
                        }
                    },
                    leadingContent = { Thumbnail(photo, entry.glyph, 56.dp) },
                    trailingContent = { TrackingBadge(entry.label, entry.warning) },
                    modifier = Modifier.clickable(enabled = entry.itemId.isNotBlank()) { openItem(entry.itemId) },
                )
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
            style = MaterialTheme.typography.labelSmall, maxLines = 1)
    }
}

@Composable
internal fun TrackingDate(entry: TrackingEntry) {
    val date = trackingDate(entry.date)
    val late = entry.warning && entry.label in setOf(R.string.lent_out, R.string.in_service)
    Text(if (late) stringResource(R.string.tracking_overdue_date, date) else date,
        color = if (entry.warning) MaterialTheme.colorScheme.error else LocalContentColor.current)
}

@Composable
internal fun trackingDate(value: String): String {
    val locale = LocalConfiguration.current.locales[0]
    return runCatching {
        LocalDate.parse(value.take(10)).format(DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM).withLocale(locale))
    }.getOrDefault(value)
}
