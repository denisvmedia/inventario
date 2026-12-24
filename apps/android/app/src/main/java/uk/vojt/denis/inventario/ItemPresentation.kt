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

internal fun areaName(area: Area, places: List<Place>): String = if (places.size < 2) area.name else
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
internal fun Modifier.pressable(open: () -> Unit, hold: (() -> Unit)?): Modifier {
    val haptics = LocalHapticFeedback.current
    return combinedClickable(
        onLongClick = hold?.let { { haptics.performHapticFeedback(HapticFeedbackType.LongPress); it() } },
        onLongClickLabel = stringResource(R.string.select), onClick = open,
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

/** The state of an item while several are being selected. */
@Composable
internal fun PickMark(on: Boolean, modifier: Modifier = Modifier) {
    val colors = MaterialTheme.colorScheme
    Surface(modifier.size(24.dp), shape = androidx.compose.foundation.shape.CircleShape, color = if (on) colors.primary else colors.surface,
        border = androidx.compose.foundation.BorderStroke(2.dp, if (on) colors.primary else colors.outline)) {
        if (on) Box(contentAlignment = Alignment.Center) { GlyphIcon(Glyph.Check, Modifier.size(16.dp), tint = colors.onPrimary) }
    }
}

@Composable
internal fun InventoryRow(
    item: Item, photo: Bitmap?, location: String?, isSelected: Boolean, activity: ItemActivity?, picked: Boolean?,
    hold: (() -> Unit)?, open: () -> Unit,
) {
    val colors = MaterialTheme.colorScheme
    Row(
        Modifier.fillMaxWidth().semantics { selected = isSelected || picked == true }
            .background(if (isSelected || picked == true) colors.secondaryContainer else colors.surface)
            .pressable(open, hold).heightIn(min = 72.dp).padding(horizontal = 16.dp, vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        Box {
            Thumbnail(photo, itemGlyph(item.type), 56.dp, key = item.cover?.let { photoKey(item.id, it.fileId) },
                tag = "inventory-row-photo")
            if (picked != null) PickMark(picked, Modifier.align(Alignment.BottomEnd).offset(4.dp, 4.dp))
        }
        Column(Modifier.weight(1f)) {
            Text(item.name, style = MaterialTheme.typography.bodyLarge, maxLines = 2, overflow = TextOverflow.Ellipsis)
            Text(listOf(location.orEmpty(), item.asset).filter(String::isNotBlank).joinToString(" · "),
                style = MaterialTheme.typography.bodyMedium, color = colors.onSurfaceVariant,
                maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        val marks = marks(item, activity)
        if (marks.isNotEmpty()) Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(4.dp)) {
            marks.take(2).forEach { (label, warning) -> TrackingBadge(label, warning, onSelected = isSelected || picked == true) }
        }
    }
}

/** An item on a wide screen: a large photo beside everything a row says, and the value. */
@Composable
internal fun InventoryCard(
    item: Item, photo: Bitmap?, location: String?, currency: String, activity: ItemActivity?, picked: Boolean?,
    hold: (() -> Unit)?, open: () -> Unit,
) {
    val colors = MaterialTheme.colorScheme
    Row(
        Modifier.fillMaxWidth().height(CardHeight).testTag("inventory-card").semantics { selected = picked == true }
            .clip(RoundedCornerShape(18.dp)).background(if (picked == true) colors.secondaryContainer else colors.surfaceContainerLow)
            .pressable(open, hold),
    ) {
        Box(Modifier.width(CardPhotoWidth).fillMaxHeight().background(colors.surfaceContainerHigh), contentAlignment = Alignment.Center) {
            if (photo != null) Image(
                photo.asImageBitmap(), null, contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize().sharedPhoto(item.cover?.let { photoKey(item.id, it.fileId) }).testTag("inventory-card-photo"),
            ) else GlyphIcon(itemGlyph(item.type), Modifier.size(44.dp), tint = colors.onSurfaceVariant)
            if (picked != null) PickMark(picked, Modifier.align(Alignment.TopEnd).padding(8.dp))
            Column(Modifier.align(Alignment.BottomStart).padding(6.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                marks(item, activity).take(2).forEach { (label, warning) -> TrackingBadge(label, warning) }
            }
        }
        Column(Modifier.weight(1f).fillMaxHeight().padding(horizontal = 14.dp, vertical = 10.dp)) {
            Text(item.name, style = MaterialTheme.typography.titleMedium, maxLines = if (lowCards) 1 else 2, overflow = TextOverflow.Ellipsis)
            if (location != null) Text(location, Modifier.padding(top = 2.dp), style = MaterialTheme.typography.bodyMedium,
                color = colors.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(item.asset, style = MaterialTheme.typography.bodySmall, color = colors.onSurfaceVariant, maxLines = 1)
            Spacer(Modifier.weight(1f))
            val value = item.worth(currency)?.takeIf { it.signum() > 0 }
            if (value != null) Text(money(value.toPlainString(), currency), style = MaterialTheme.typography.titleSmall, maxLines = 1)
        }
    }
}

@Composable
internal fun InventoryTile(
    item: Item, photo: Bitmap?, location: String?, isSelected: Boolean, activity: ItemActivity?, picked: Boolean?,
    hold: (() -> Unit)?, open: () -> Unit,
) {
    val colors = MaterialTheme.colorScheme
    val corner = 14.dp
    Column(
        Modifier.testTag("inventory-tile").semantics { selected = isSelected || picked == true }.clip(RoundedCornerShape(corner))
            .background(if (isSelected || picked == true) colors.secondaryContainer else colors.surface).pressable(open, hold)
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
            if (picked != null) PickMark(picked, Modifier.align(Alignment.TopEnd).padding(6.dp))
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
