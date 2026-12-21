package uk.vojt.denis.inventario

import androidx.annotation.DrawableRes
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

private val Day = lightColorScheme(
    primary = Color(0xFF974529), onPrimary = Color.White,
    primaryContainer = Color(0xFFFFDBC7), onPrimaryContainer = Color(0xFF552712),
    secondary = Color(0xFF52604A), onSecondary = Color.White,
    secondaryContainer = Color(0xFFE0E9D5), onSecondaryContainer = Color(0xFF293724),
    tertiary = Color(0xFF745634), onTertiary = Color.White,
    tertiaryContainer = Color(0xFFF4E4C6), onTertiaryContainer = Color(0xFF493215),
    background = Color(0xFFF8F3EB), onBackground = Color(0xFF241E1A),
    surface = Color(0xFFFFFBF5), onSurface = Color(0xFF241E1A),
    surfaceVariant = Color(0xFFF1E7DB), onSurfaceVariant = Color(0xFF62564C),
    surfaceContainerLowest = Color(0xFFFFFBF5), surfaceContainerLow = Color(0xFFFAF5EF),
    surfaceContainer = Color(0xFFF2E9DD), surfaceContainerHigh = Color(0xFFECE0D3),
    surfaceContainerHighest = Color(0xFFE5D7C8),
    outline = Color(0xFF817367), outlineVariant = Color(0xFFDDD0C2),
)

private val Night = darkColorScheme(
    primary = Color(0xFFFFB694), onPrimary = Color(0xFF51240E),
    primaryContainer = Color(0xFF662F1C), onPrimaryContainer = Color(0xFFFFDBC7),
    secondary = Color(0xFFBCCBAA), onSecondary = Color(0xFF2A3823),
    secondaryContainer = Color(0xFF384333), onSecondaryContainer = Color(0xFFE0E9D5),
    tertiary = Color(0xFFE7C694), onTertiary = Color(0xFF3E2C14),
    tertiaryContainer = Color(0xFF514029), onTertiaryContainer = Color(0xFFFFE5B9),
    background = Color(0xFF1F1A16), onBackground = Color(0xFFF4E8DE),
    surface = Color(0xFF27211D), onSurface = Color(0xFFF4E8DE),
    surfaceVariant = Color(0xFF3F352E), onSurfaceVariant = Color(0xFFD8C9BB),
    surfaceContainerLowest = Color(0xFF241E1A), surfaceContainerLow = Color(0xFF2B241F),
    surfaceContainer = Color(0xFF342B25), surfaceContainerHigh = Color(0xFF3C3029),
    surfaceContainerHighest = Color(0xFF493B31),
    outline = Color(0xFFB2A091), outlineVariant = Color(0xFF625247),
)

private val InventoryType = Typography().let { normal ->
    normal.copy(
        headlineLarge = normal.headlineLarge.copy(fontFamily = FontFamily.Serif),
        headlineMedium = normal.headlineMedium.copy(fontFamily = FontFamily.Serif),
        headlineSmall = normal.headlineSmall.copy(fontFamily = FontFamily.Serif),
        titleLarge = normal.titleLarge.copy(fontWeight = FontWeight.SemiBold),
        titleMedium = normal.titleMedium.copy(fontWeight = FontWeight.SemiBold),
    )
}

@Composable
internal fun InventarioTheme(content: @Composable () -> Unit) {
    MaterialTheme(
        colorScheme = if (androidx.compose.foundation.isSystemInDarkTheme()) Night else Day,
        typography = InventoryType,
        shapes = Shapes(
            small = RoundedCornerShape(10.dp), medium = RoundedCornerShape(16.dp),
            large = RoundedCornerShape(22.dp), extraLarge = RoundedCornerShape(28.dp),
        ),
        content = content,
    )
}

internal enum class Glyph(@get:DrawableRes val icon: Int) {
    Box(R.drawable.ic_work_box), Place(R.drawable.ic_work_place), Rooms(R.drawable.ic_work_rooms),
    Scan(R.drawable.ic_work_scan), Filter(R.drawable.ic_work_filter), Camera(R.drawable.ic_work_camera),
    Grid(R.drawable.ic_work_grid), List(R.drawable.ic_work_list),
    Appliance(R.drawable.ic_work_appliance), Electronics(R.drawable.ic_work_electronics),
    Equipment(R.drawable.ic_work_equipment), Furniture(R.drawable.ic_work_furniture),
    Clothes(R.drawable.ic_work_clothes), Receipt(R.drawable.ic_work_receipt),
    Document(R.drawable.ic_work_document), Photo(R.drawable.ic_work_photo),
    Tag(R.drawable.ic_work_tag), Link(R.drawable.ic_work_link), Server(R.drawable.ic_work_server),
    Shield(R.drawable.ic_work_shield), Attach(R.drawable.ic_work_attach),
    Arrow(R.drawable.ic_work_arrow), Chevron(R.drawable.ic_work_chevron),
}

internal fun itemGlyph(type: String) = when (type) {
    "white_goods" -> Glyph.Appliance
    "electronics" -> Glyph.Electronics
    "equipment" -> Glyph.Equipment
    "furniture" -> Glyph.Furniture
    "clothes" -> Glyph.Clothes
    else -> Glyph.Box
}

@Composable
internal fun GlyphIcon(
    glyph: Glyph,
    modifier: Modifier = Modifier,
    description: String? = null,
    tint: Color = LocalContentColor.current,
) = Icon(painterResource(glyph.icon), description, modifier, tint)

@Composable
internal fun GlyphTile(glyph: Glyph, size: Dp = 44.dp, glyphSize: Dp = 23.dp) {
    val colors = MaterialTheme.colorScheme
    val (fill, ink) = when (glyph) {
        Glyph.Equipment, Glyph.Rooms, Glyph.Place, Glyph.Shield, Glyph.Clothes ->
            colors.secondaryContainer to colors.onSecondaryContainer
        Glyph.Furniture, Glyph.Appliance, Glyph.Document, Glyph.Receipt ->
            colors.tertiaryContainer to colors.onTertiaryContainer
        else -> colors.primaryContainer to colors.onPrimaryContainer
    }
    Box(Modifier.size(size).background(fill, RoundedCornerShape(13.dp)), contentAlignment = Alignment.Center) {
        GlyphIcon(glyph, Modifier.size(glyphSize), tint = ink)
    }
}

@Composable
internal fun BrandLockup() {
    Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(
            Modifier.size(36.dp).background(MaterialTheme.colorScheme.primary, RoundedCornerShape(11.dp)),
            contentAlignment = Alignment.Center,
        ) {
            Icon(painterResource(R.drawable.ic_inventory), null, Modifier.size(28.dp),
                tint = MaterialTheme.colorScheme.onPrimary)
        }
        Text(stringResource(R.string.app_name), style = MaterialTheme.typography.titleLarge)
    }
}

@Composable
internal fun WelcomeArt(modifier: Modifier = Modifier) {
    Image(painterResource(R.drawable.inventory_welcome_photo), contentDescription = null,
        modifier = modifier.clip(MaterialTheme.shapes.extraLarge), contentScale = ContentScale.Crop)
}

@Composable
internal fun EmptyInventory(glyph: Glyph, title: String, description: String? = null) {
    Column(
        Modifier.fillMaxWidth().padding(24.dp), horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        GlyphTile(glyph, size = 68.dp, glyphSize = 34.dp)
        Text(title, style = MaterialTheme.typography.headlineSmall, textAlign = TextAlign.Center)
        if (description != null) Text(description, style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center)
    }
}
