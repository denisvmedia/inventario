package uk.vojt.denis.inventario

import android.graphics.Bitmap
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

internal fun areaName(area: Area, places: List<Place>): String =
    places.firstOrNull { it.id == area.locationId }?.name?.let { "$it / ${area.name}" } ?: area.name

/** What needs attention on an item, most urgent first. */
private fun marks(item: Item, activity: ItemActivity?): List<Pair<Int, Boolean>> = buildList {
    ItemStatus.entries.firstOrNull { it.code == item.status && it != ItemStatus.InUse }?.let { add(it.label to false) }
    if (activity?.onLoan == true) add(R.string.lent_out to false)
    if (activity?.inService == true) add(R.string.in_service to false)
    warrantyState(item)?.takeIf { it.warning }?.let { add(it.label to true) }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun Modifier.pressable(open: () -> Unit, hold: (() -> Unit)?): Modifier {
    val haptics = LocalHapticFeedback.current
    return combinedClickable(
        onLongClick = hold?.let { { haptics.performHapticFeedback(HapticFeedbackType.LongPress); it() } },
        onLongClickLabel = stringResource(R.string.item_actions), onClick = open,
    )
}

@Composable
internal fun Thumbnail(
    photo: Bitmap?, glyph: Glyph, size: Dp, modifier: Modifier = Modifier, key: String? = null, tag: String = "",
) {
    if (photo == null) GlyphTile(glyph, size, size * 0.5f, modifier)
    else Image(photo.asImageBitmap(), null, modifier.size(size).sharedPhoto(key, size / 4).testTag(tag),
        contentScale = ContentScale.Crop)
}

@Composable
internal fun InventoryRow(
    item: Item, photo: Bitmap?, location: String?, isSelected: Boolean, activity: ItemActivity?,
    hold: (() -> Unit)?, open: () -> Unit,
) {
    val colors = MaterialTheme.colorScheme
    Row(
        Modifier.fillMaxWidth().semantics { selected = isSelected }
            .background(if (isSelected) colors.secondaryContainer else colors.surface)
            .pressable(open, hold).heightIn(min = 72.dp).padding(horizontal = 16.dp, vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        Thumbnail(photo, itemGlyph(item.type), 56.dp, key = item.cover?.let { photoKey(item.id, it.fileId) },
            tag = "inventory-row-photo")
        Column(Modifier.weight(1f)) {
            Text(item.name, style = MaterialTheme.typography.bodyLarge, maxLines = 2, overflow = TextOverflow.Ellipsis)
            Text(listOf(location.orEmpty(), item.asset).filter(String::isNotBlank).joinToString(" · "),
                style = MaterialTheme.typography.bodyMedium, color = colors.onSurfaceVariant,
                maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        val marks = marks(item, activity)
        if (marks.isNotEmpty()) Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(4.dp)) {
            marks.take(2).forEach { (label, warning) -> TrackingBadge(label, warning) }
        }
    }
}

@Composable
internal fun InventoryTile(
    item: Item, photo: Bitmap?, location: String?, isSelected: Boolean, activity: ItemActivity?,
    hold: (() -> Unit)?, open: () -> Unit,
) {
    val colors = MaterialTheme.colorScheme
    val corner = 14.dp
    Column(
        Modifier.testTag("inventory-tile").semantics { selected = isSelected }.clip(RoundedCornerShape(corner))
            .background(if (isSelected) colors.secondaryContainer else colors.surface).pressable(open, hold)
            .padding(bottom = 6.dp),
    ) {
        Box(
            Modifier.fillMaxWidth().aspectRatio(1f).clip(RoundedCornerShape(corner)).background(colors.surfaceContainer),
            contentAlignment = Alignment.Center,
        ) {
            if (photo != null) Image(
                photo.asImageBitmap(), null, contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize().sharedPhoto(item.cover?.let { photoKey(item.id, it.fileId) }, corner)
                    .testTag("inventory-tile-photo"),
            ) else GlyphIcon(itemGlyph(item.type), Modifier.size(40.dp), tint = colors.onSurfaceVariant)
            marks(item, activity).firstOrNull()?.let { (label, warning) ->
                TrackingBadge(label, warning, Modifier.align(Alignment.BottomStart).padding(6.dp))
            }
        }
        Text(item.name, Modifier.padding(start = 4.dp, end = 4.dp, top = 6.dp), style = MaterialTheme.typography.labelLarge,
            maxLines = 1, overflow = TextOverflow.Ellipsis)
        Text(location ?: item.asset, Modifier.padding(horizontal = 4.dp), style = MaterialTheme.typography.bodySmall,
            color = colors.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}
