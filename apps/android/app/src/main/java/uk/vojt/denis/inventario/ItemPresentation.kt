package uk.vojt.denis.inventario

import android.graphics.Bitmap
import android.util.LruCache
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import kotlinx.coroutines.delay

internal class CoverPhotos(private val connection: Connection, private val group: String) {
    private val cache = object : LruCache<String, Bitmap>(8 * 1024 * 1024) {
        override fun sizeOf(key: String, value: Bitmap): Int = value.byteCount
    }

    @Composable
    fun rememberCover(cover: ItemCover?, size: CoverSize): Bitmap? {
        val url = cover?.preview(size).orEmpty()
        val key = "${size.name}:$url"
        val context = LocalContext.current
        val image by produceState(cache.get(key), this, key) {
            value = cache.get(key)
            if (value == null && cover != null && url.isNotBlank()) attempt({}) {
                for (backoff in listOf(0L, 600L, 1600L, 3500L)) {
                    delay(backoff)
                    val bitmap = coverBitmap(context, connection, group, cover, size) ?: continue
                    cache.put(key, bitmap)
                    value = bitmap
                    break
                }
            }
        }
        return image
    }
}

@Composable
internal fun InventoryTile(
    item: Item, photo: Bitmap?, location: String?, width: Dp, isSelected: Boolean, activity: ItemActivity?,
    modifier: Modifier = Modifier, open: () -> Unit,
) {
    val colors = MaterialTheme.colorScheme
    val padding = 10.dp
    Surface(
        onClick = open,
        modifier = modifier.testTag("inventory-tile").semantics { selected = isSelected },
        shape = MaterialTheme.shapes.large,
        color = if (isSelected) colors.primaryContainer else colors.surface,
        border = BorderStroke(1.dp, if (isSelected) colors.primary else colors.outlineVariant),
    ) {
        Column(Modifier.padding(padding), verticalArrangement = Arrangement.SpaceBetween) {
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Box(
                    Modifier.fillMaxWidth().aspectRatio(1.3f).clip(MaterialTheme.shapes.medium)
                        .background(colors.surfaceContainer),
                    contentAlignment = Alignment.Center,
                ) {
                    if (photo != null) Image(
                        photo.asImageBitmap(), null, Modifier.fillMaxSize().testTag("inventory-tile-photo"),
                        contentScale = ContentScale.Crop,
                    ) else GlyphTile(itemGlyph(item.type), size = 58.dp, glyphSize = 28.dp)
                }
                Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    Text(item.name, style = MaterialTheme.typography.titleMedium, maxLines = 2,
                        overflow = TextOverflow.Ellipsis)
                    if (location != null) Row(
                        horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically,
                    ) {
                        GlyphIcon(Glyph.Place, Modifier.size(14.dp), tint = colors.onSurfaceVariant)
                        Text(location, Modifier.weight(1f), style = MaterialTheme.typography.bodySmall,
                            color = colors.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                    if (item.asset.isNotBlank()) Text(item.asset, style = MaterialTheme.typography.labelSmall,
                        fontFamily = FontFamily.Monospace, color = colors.onSurfaceVariant)
                }
            }
            val badgeWidth = (width - padding * 2).coerceAtLeast(1.dp)
            ItemBadges(item, activity, Modifier.padding(top = 6.dp),
                badgeModifier = Modifier.widthIn(max = badgeWidth).width(IntrinsicSize.Max))
        }
    }
}

@Composable
internal fun InventoryRow(
    item: Item, photo: Bitmap?, location: String?, selected: Boolean, activity: ItemActivity?, open: () -> Unit,
) {
    val colors = MaterialTheme.colorScheme
    Surface(
        onClick = open, modifier = Modifier.fillMaxWidth(),
        shape = MaterialTheme.shapes.large,
        color = if (selected) colors.primaryContainer else colors.surface,
        border = BorderStroke(1.dp, if (selected) colors.primary else colors.outlineVariant),
    ) {
        Row(
            Modifier.heightIn(min = 88.dp).padding(horizontal = 10.dp, vertical = 10.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically,
        ) {
            if (photo != null) Image(
                photo.asImageBitmap(), null, Modifier.size(66.dp).clip(RoundedCornerShape(14.dp))
                    .testTag("inventory-row-photo"), contentScale = ContentScale.Crop,
            ) else GlyphTile(itemGlyph(item.type), size = 66.dp, glyphSize = 30.dp)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(item.name, style = MaterialTheme.typography.titleMedium, maxLines = 2,
                    overflow = TextOverflow.Ellipsis)
                if (location != null) {
                    Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
                        GlyphIcon(Glyph.Place, Modifier.size(14.dp), tint = colors.onSurfaceVariant)
                        Text(location, style = MaterialTheme.typography.bodySmall, color = colors.onSurfaceVariant,
                            maxLines = 2, overflow = TextOverflow.Ellipsis)
                    }
                }
                if (item.asset.isNotBlank()) Text(item.asset, style = MaterialTheme.typography.labelSmall,
                    fontFamily = FontFamily.Monospace, color = colors.onSurfaceVariant)
                ItemBadges(item, activity)
            }
            GlyphIcon(Glyph.Chevron, Modifier.size(17.dp),
                tint = if (selected) colors.primary else colors.onSurfaceVariant)
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ItemBadges(
    item: Item, activity: ItemActivity?, modifier: Modifier = Modifier, badgeModifier: Modifier = Modifier,
) {
    val lifecycle = ItemStatus.entries.firstOrNull { it.code == item.status && it != ItemStatus.InUse }
    val warranty = warrantyState(item)
    if (activity?.onLoan != true && activity?.inService != true && lifecycle == null && warranty == null) return
    FlowRow(modifier, horizontalArrangement = Arrangement.spacedBy(4.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        if (activity?.onLoan == true) TrackingBadge(R.string.lent_out, modifier = badgeModifier)
        if (activity?.inService == true) TrackingBadge(R.string.in_service, modifier = badgeModifier)
        if (lifecycle != null) TrackingBadge(lifecycle.label, modifier = badgeModifier)
        if (warranty != null) TrackingBadge(warranty.label, warranty.warning, badgeModifier)
    }
}

@Composable
internal fun ItemPicture(photo: Bitmap?, type: String, title: String) {
    val shape = MaterialTheme.shapes.extraLarge
    var viewing by remember(photo) { mutableStateOf(false) }
    if (photo != null) {
        BoxWithConstraints(Modifier.fillMaxWidth()) {
            val height = (maxWidth * 0.6f).coerceIn(150.dp, 320.dp)
            Surface(
                onClick = { viewing = true },
                modifier = Modifier.fillMaxWidth().height(height),
                shape = shape, color = MaterialTheme.colorScheme.surfaceContainer,
            ) {
                Box(contentAlignment = Alignment.BottomEnd) {
                    Image(photo.asImageBitmap(), null, Modifier.fillMaxSize().testTag("inventory-detail-photo"),
                        contentScale = ContentScale.Crop)
                    Surface(Modifier.padding(12.dp), color = MaterialTheme.colorScheme.surface, shape = MaterialTheme.shapes.medium) {
                        GlyphIcon(Glyph.Photo, Modifier.padding(9.dp).size(20.dp),
                            description = stringResource(R.string.open_photo))
                    }
                }
            }
        }
        if (viewing) Dialog(
            onDismissRequest = { viewing = false },
            properties = DialogProperties(usePlatformDefaultWidth = false),
        ) {
            Surface(
                modifier = Modifier.widthIn(max = 1100.dp).fillMaxWidth(.96f).fillMaxHeight(.87f),
                shape = MaterialTheme.shapes.extraLarge, color = MaterialTheme.colorScheme.surface,
            ) {
                Column(Modifier.fillMaxSize()) {
                    Row(Modifier.fillMaxWidth().padding(start = 16.dp, end = 5.dp, top = 5.dp),
                        verticalAlignment = Alignment.CenterVertically) {
                        Text(title, Modifier.weight(1f), style = MaterialTheme.typography.titleMedium, maxLines = 2,
                            overflow = TextOverflow.Ellipsis)
                        IconButton(onClick = { viewing = false }) {
                            Icon(Icons.Filled.Close, stringResource(R.string.close))
                        }
                    }
                    Image(photo.asImageBitmap(), title,
                        Modifier.fillMaxWidth().weight(1f).padding(10.dp), contentScale = ContentScale.Fit)
                }
            }
        }
    } else {
        val colors = MaterialTheme.colorScheme
        Box(
            Modifier.fillMaxWidth().height(116.dp).clip(shape).background(colors.tertiaryContainer),
            contentAlignment = Alignment.Center,
        ) {
            Canvas(Modifier.matchParentSize()) {
                val ink = colors.onTertiaryContainer.copy(alpha = 0.18f)
                val rounded = CornerRadius(14.dp.toPx())
                drawRoundRect(ink, Offset(size.width * 0.11f, size.height * 0.22f),
                    Size(size.width * 0.20f, size.height * 0.68f), rounded, style = Stroke(1.3.dp.toPx()))
                drawRoundRect(ink, Offset(size.width * 0.73f, -size.height * 0.10f),
                    Size(size.width * 0.24f, size.height * 0.78f), rounded, style = Stroke(1.3.dp.toPx()))
                drawLine(ink, Offset(size.width * 0.76f, size.height * 0.78f),
                    Offset(size.width * 0.93f, size.height * 0.78f), strokeWidth = 1.3.dp.toPx())
            }
            GlyphTile(itemGlyph(type), size = 69.dp, glyphSize = 36.dp)
        }
    }
}

@Composable
internal fun LocationCard(location: String) {
    Surface(Modifier.fillMaxWidth(), shape = MaterialTheme.shapes.large,
        color = MaterialTheme.colorScheme.secondaryContainer) {
        Row(Modifier.padding(14.dp), horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.CenterVertically) {
            GlyphIcon(Glyph.Place, Modifier.size(27.dp), tint = MaterialTheme.colorScheme.onSecondaryContainer)
            Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Text(stringResource(R.string.storage_location), style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSecondaryContainer)
                Text(location, style = MaterialTheme.typography.titleMedium,
                    color = MaterialTheme.colorScheme.onSecondaryContainer)
            }
        }
    }
}
