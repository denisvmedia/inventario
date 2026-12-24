package uk.vojt.denis.inventario

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.time.LocalDate
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import kotlinx.coroutines.launch

/** A record of an item the user works with on this screen. */
private data class OpenedCare(val item: String, val step: CareStep, val pieces: Int = 1)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun ActivityScreen(
    group: Group, api: InventoryApi, photos: Photos, reload: Int, refresh: () -> Unit, message: SnackbarHostState, openItem: (String) -> Unit,
) {
    val resources = LocalResources.current
    val scope = rememberCoroutineScope()
    val tabs = TrackingKind.entries.filter { it.section !in group.hidden }.ifEmpty { listOf(TrackingKind.Loans) }
    val pager = rememberPagerState { tabs.size }
    var opened by remember { mutableStateOf<OpenedCare?>(null) }
    var adding by rememberSaveable { mutableStateOf<CareKind?>(null) }
    val kind = tabs[pager.currentPage.coerceIn(tabs.indices)]
    AppScreen(
        title = { ScreenTitle(stringResource(R.string.activity)) }, hidesOnScroll = false,
        actions = { AccountButton(Modifier.padding(end = 12.dp)) },
        fab = {
            val care = kind.care
            if (group.canWrite && care != null) ExtendedFloatingActionButton(onClick = { adding = care }, text = { Text(stringResource(care.add)) },
                icon = { GlyphIcon(Glyph.Add, description = stringResource(care.add)) })
        },
    ) { padding ->
        Column(Modifier.fillMaxSize().padding(top = padding.calculateTopPadding())) {
            PrimaryScrollableTabRow(pager.currentPage, edgePadding = 8.dp, containerColor = MaterialTheme.colorScheme.surface) {
                tabs.forEachIndexed { index, entry ->
                    Tab(pager.currentPage == index, { scope.launch { pager.animateScrollToPage(index) } },
                        text = { Text(stringResource(entry.label)) }, unselectedContentColor = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
            HorizontalPager(pager, Modifier.fillMaxSize(), key = { tabs[it].name }) { page ->
                ActivityList(tabs[page], group, api, photos, reload, refresh, padding.calculateBottomPadding(), openItem) { opened = it }
            }
        }
    }
    adding?.let { care ->
        ItemPickSheet(api, group.slug, { adding = null }, optional = false) { item ->
            adding = null
            if (item != null) opened = OpenedCare(item.id, CareStep(care), item.count)
        }
    }
    opened?.let { (item, step, pieces) ->
        CareSheet(step, group, api, item, pieces, { opened = null }) { text ->
            opened = null
            refresh()
            scope.launch { message.showSnackbar(resources.getString(text)) }
        }
    }
}

/** What a list can be limited to, by the value the server takes. The first one is chosen at first. */
internal val TrackingKind.filters: List<Pair<String, Int>> get() = when (this) {
    TrackingKind.Loans -> listOf("open" to R.string.tracking_open, "overdue" to R.string.tracking_overdue, "returned" to R.string.tracking_returned)
    TrackingKind.Service -> listOf("open" to R.string.tracking_open, "overdue" to R.string.tracking_overdue, "completed" to R.string.tracking_completed)
    TrackingKind.Maintenance -> listOf("" to R.string.all_schedules)
    TrackingKind.Warranties -> listOf(WarrantyState.Expiring, WarrantyState.Active, WarrantyState.Expired).map { it.code to it.label }
    TrackingKind.Upcoming -> listOf(30, 60, 90).map { it.toString() to R.string.tracking_days }
}

@Composable
private fun ActivityList(
    kind: TrackingKind, group: Group, api: InventoryApi, photos: Photos, reload: Int, refresh: () -> Unit,
    bottom: androidx.compose.ui.unit.Dp, openItem: (String) -> Unit, work: (OpenedCare) -> Unit,
) {
    val filters = kind.filters
    var filter by rememberSaveable { mutableStateOf(filters.first().first) }
    val list = rememberPaged(api, kind, filter, reload = reload, key = TrackingEntry::id) { page -> api.tracking(group.slug, kind, filter, page) }
    Refreshable(list.pulled, { list.pulled = true; refresh() }, 0.dp) {
        LazyVerticalGrid(RowColumns, Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = bottom + 88.dp)) {
            if (filters.size > 1) item(key = "filters", span = FullRow) {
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
                val care = entry.record?.takeIf { group.canWrite && it.open }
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
                    trailingContent = {
                        if (care != null) TextButton({ work(OpenedCare(entry.itemId, CareStep(care.kind, care.record, finishing = true))) }) {
                            Text(stringResource(when (care.kind) {
                                CareKind.Loan -> R.string.returned_action
                                CareKind.Service -> R.string.back_action
                                else -> R.string.done_action
                            }))
                        } else TrackingBadge(entry.label, entry.warning)
                    },
                    modifier = Modifier.clickable(enabled = entry.itemId.isNotBlank()) { openItem(entry.itemId) },
                )
            }
        }
    }
}

@Composable
internal fun TrackingBadge(label: Int, warning: Boolean, modifier: Modifier = Modifier, onSelected: Boolean = false) {
    val colors = MaterialTheme.colorScheme
    Surface(
        modifier = modifier,
        shape = MaterialTheme.shapes.small,
        color = if (warning) colors.errorContainer else if (onSelected) colors.surface else colors.secondaryContainer,
        contentColor = if (warning) colors.onErrorContainer else if (onSelected) colors.onSurface else colors.onSecondaryContainer,
    ) {
        Text(stringResource(label), Modifier.padding(horizontal = 7.dp, vertical = 3.dp),
            style = MaterialTheme.typography.labelSmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
internal fun TrackingDate(entry: TrackingEntry) {
    val date = trackingDate(entry.date)
    val late = entry.warning && entry.label in setOf(R.string.lent_out, R.string.in_service)
    Text(if (late) stringResource(R.string.tracking_overdue_date, date) else date,
        color = if (entry.warning) MaterialTheme.colorScheme.error else LocalContentColor.current)
}

/** The day in [value]: a date as it is, a moment as the day it falls on [where] the owner is. */
internal fun dayOf(value: String, where: ZoneId = ZoneId.systemDefault()): LocalDate =
    if (value.length == 10 || value.startsWith("T00:00:00", 10)) LocalDate.parse(value.take(10))
    else OffsetDateTime.parse(value).atZoneSameInstant(where).toLocalDate()

@Composable
internal fun trackingDate(value: String): String {
    val locale = LocalConfiguration.current.locales[0]
    return runCatching {
        dayOf(value).format(DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM).withLocale(locale))
    }.getOrDefault(value)
}
