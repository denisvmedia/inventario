package uk.vojt.denis.inventario

import android.app.UiModeManager
import android.content.Context
import android.os.Build
import androidx.annotation.DrawableRes
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.core.content.edit

private val Day = lightColorScheme(
    primary = Color(0xFF974529), onPrimary = Color.White,
    primaryContainer = Color(0xFFFFDBC7), onPrimaryContainer = Color(0xFF552712),
    secondary = Color(0xFF52604A), onSecondary = Color.White,
    secondaryContainer = Color(0xFFE0E9D5), onSecondaryContainer = Color(0xFF293724),
    tertiary = Color(0xFF745634), onTertiary = Color.White,
    tertiaryContainer = Color(0xFFF4E4C6), onTertiaryContainer = Color(0xFF493215),
    background = Color(0xFFFFFAF4), onBackground = Color(0xFF241E1A),
    surface = Color(0xFFFFFAF4), onSurface = Color(0xFF241E1A),
    surfaceVariant = Color(0xFFF1E7DB), onSurfaceVariant = Color(0xFF62564C),
    surfaceContainerLowest = Color(0xFFFFFBF5), surfaceContainerLow = Color(0xFFFAF5EF),
    surfaceContainer = Color(0xFFF2E9DD), surfaceContainerHigh = Color(0xFFECE0D3),
    surfaceContainerHighest = Color(0xFFE5D7C8),
    outline = Color(0xFF817367), outlineVariant = Color(0xFFDDD0C2),
    inverseSurface = Color(0xFF3A322C), inverseOnSurface = Color(0xFFFBEFE5), inversePrimary = Color(0xFFFFB694),
)

private val Night = darkColorScheme(
    primary = Color(0xFFFFB694), onPrimary = Color(0xFF51240E),
    primaryContainer = Color(0xFF662F1C), onPrimaryContainer = Color(0xFFFFDBC7),
    secondary = Color(0xFFBCCBAA), onSecondary = Color(0xFF2A3823),
    secondaryContainer = Color(0xFF384333), onSecondaryContainer = Color(0xFFE0E9D5),
    tertiary = Color(0xFFE7C694), onTertiary = Color(0xFF3E2C14),
    tertiaryContainer = Color(0xFF514029), onTertiaryContainer = Color(0xFFFFE5B9),
    background = Color(0xFF1A1613), onBackground = Color(0xFFF4E8DE),
    surface = Color(0xFF1A1613), onSurface = Color(0xFFF4E8DE),
    surfaceVariant = Color(0xFF3F352E), onSurfaceVariant = Color(0xFFD8C9BB),
    surfaceContainerLowest = Color(0xFF14110E), surfaceContainerLow = Color(0xFF231E1A),
    surfaceContainer = Color(0xFF2A241F), surfaceContainerHigh = Color(0xFF352D27),
    surfaceContainerHighest = Color(0xFF41372F),
    outline = Color(0xFFB2A091), outlineVariant = Color(0xFF625247),
    inverseSurface = Color(0xFFF0E3D8), inverseOnSurface = Color(0xFF38302A), inversePrimary = Color(0xFF974529),
)

private val InventoryType = Typography().let { normal ->
    normal.copy(
        headlineLarge = normal.headlineLarge.copy(fontWeight = FontWeight.SemiBold),
        headlineMedium = normal.headlineMedium.copy(fontWeight = FontWeight.SemiBold),
        headlineSmall = normal.headlineSmall.copy(fontWeight = FontWeight.SemiBold),
        titleLarge = normal.titleLarge.copy(fontWeight = FontWeight.SemiBold),
    )
}

/** Look of the app on this device: the brand palette, or the colors Android derives from the wallpaper. */
internal class Appearance(context: Context) {
    private val system = context.applicationContext.getSystemService(UiModeManager::class.java)
    private val settings = context.applicationContext.getSharedPreferences("inventory-display", Context.MODE_PRIVATE)
    private val enabled = mutableStateOf(settings.getBoolean("wallpaper-colors", false))
    val available get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S
    var wallpaperColors: Boolean
        get() = available && enabled.value
        set(value) {
            enabled.value = value
            settings.edit { putBoolean("wallpaper-colors", value) }
        }

    private val chosen = mutableStateOf(settings.getString("theme", null) ?: "system")

    /** "system", "light" or "dark". */
    var theme: String
        get() = chosen.value
        set(value) {
            chosen.value = value
            settings.edit { putString("theme", value) }
            // The system then paints the start of the app in the same theme.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) system.setApplicationNightMode(when (value) {
                "light" -> UiModeManager.MODE_NIGHT_NO
                "dark" -> UiModeManager.MODE_NIGHT_YES
                else -> UiModeManager.MODE_NIGHT_AUTO
            })
        }
}

/** Whether the app is dark now. It can differ from the phone. */
internal val LocalDark = staticCompositionLocalOf { false }

internal val LocalAppearance = staticCompositionLocalOf<Appearance> { error("No appearance") }

@Composable
internal fun InventarioTheme(content: @Composable () -> Unit) {
    val context = LocalContext.current
    val appearance = remember { Appearance(context) }
    val dark = when (appearance.theme) {
        "light" -> false
        "dark" -> true
        else -> isSystemInDarkTheme()
    }
    val colors = when {
        appearance.wallpaperColors && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S ->
            if (dark) dynamicDarkColorScheme(context) else dynamicLightColorScheme(context)
        dark -> Night
        else -> Day
    }
    MaterialTheme(colorScheme = colors, typography = InventoryType) {
        CompositionLocalProvider(LocalAppearance provides appearance, LocalDark provides dark, LocalDarkBars provides remember { DarkBars() }) {
            SystemBarIcons(dark)
            content()
        }
    }
}

internal enum class Glyph(@get:DrawableRes val icon: Int) {
    Box(R.drawable.ic_box), Place(R.drawable.ic_place), Rooms(R.drawable.ic_rooms), Scan(R.drawable.ic_scan),
    Filter(R.drawable.ic_filter), Camera(R.drawable.ic_camera), Grid(R.drawable.ic_grid), List(R.drawable.ic_list),
    Appliance(R.drawable.ic_appliance), Electronics(R.drawable.ic_electronics), Equipment(R.drawable.ic_equipment),
    Furniture(R.drawable.ic_furniture), Clothes(R.drawable.ic_clothes), Receipt(R.drawable.ic_receipt),
    Document(R.drawable.ic_document), Documents(R.drawable.ic_documents), Photo(R.drawable.ic_photo),
    Gallery(R.drawable.ic_gallery), Tag(R.drawable.ic_tag), Link(R.drawable.ic_link), Unlink(R.drawable.ic_unlink),
    Server(R.drawable.ic_server), Shield(R.drawable.ic_shield), Attach(R.drawable.ic_attach),
    Arrow(R.drawable.ic_arrow), Chevron(R.drawable.ic_chevron), Down(R.drawable.ic_down), Inbox(R.drawable.ic_inbox),
    Activity(R.drawable.ic_activity), Sparkle(R.drawable.ic_sparkle), Add(R.drawable.ic_add),
    Back(R.drawable.ic_back), Close(R.drawable.ic_close), Check(R.drawable.ic_check),
    CheckCircle(R.drawable.ic_check_circle), Edit(R.drawable.ic_edit), More(R.drawable.ic_more),
    Search(R.drawable.ic_search), Settings(R.drawable.ic_settings), Share(R.drawable.ic_share),
    Delete(R.drawable.ic_delete), FlashOn(R.drawable.ic_flash_on), FlashOff(R.drawable.ic_flash_off),
    Copy(R.drawable.ic_copy), Lent(R.drawable.ic_lent), Service(R.drawable.ic_service), Clock(R.drawable.ic_clock),
    Calendar(R.drawable.ic_calendar), Logout(R.drawable.ic_logout), Report(R.drawable.ic_report),
    Restore(R.drawable.ic_restore), Repeat(R.drawable.ic_repeat), Warning(R.drawable.ic_warning), Star(R.drawable.ic_star),
    Swap(R.drawable.ic_swap), Info(R.drawable.ic_info), Rename(R.drawable.ic_rename),
    Hourglass(R.drawable.ic_hourglass), Sort(R.drawable.ic_sort), Error(R.drawable.ic_error),
    Car(R.drawable.ic_car), Bike(R.drawable.ic_bike), Boat(R.drawable.ic_boat), Plane(R.drawable.ic_plane),
    Phone(R.drawable.ic_phone), Tv(R.drawable.ic_tv), Headphones(R.drawable.ic_headphones), Gamepad(R.drawable.ic_gamepad),
    Watch(R.drawable.ic_watch), Gem(R.drawable.ic_gem), Glasses(R.drawable.ic_glasses), Book(R.drawable.ic_book),
    Music(R.drawable.ic_music), Disc(R.drawable.ic_disc), Guitar(R.drawable.ic_guitar), Palette(R.drawable.ic_palette),
    Coins(R.drawable.ic_coins), Stamp(R.drawable.ic_stamp), Layers(R.drawable.ic_layers), Hammer(R.drawable.ic_hammer),
    Drill(R.drawable.ic_drill), Sofa(R.drawable.ic_sofa), Bed(R.drawable.ic_bed), Lamp(R.drawable.ic_lamp),
    Washer(R.drawable.ic_washer), Pot(R.drawable.ic_pot), Wine(R.drawable.ic_wine), Dumbbell(R.drawable.ic_dumbbell),
    Tent(R.drawable.ic_tent), Toy(R.drawable.ic_toy), Baby(R.drawable.ic_baby), Paw(R.drawable.ic_paw),
    Plant(R.drawable.ic_plant), Briefcase(R.drawable.ic_briefcase), Gift(R.drawable.ic_gift), Group(R.drawable.ic_group),
    Show(R.drawable.ic_visibility), Hide(R.drawable.ic_visibility_off), Download(R.drawable.ic_download),
    Lock(R.drawable.ic_lock), Unlock(R.drawable.ic_lock_open), Fingerprint(R.drawable.ic_fingerprint), Backspace(R.drawable.ic_backspace),
    Schedule(R.drawable.ic_schedule), Contrast(R.drawable.ic_contrast), Translate(R.drawable.ic_translate),
    Key(R.drawable.ic_key), Devices(R.drawable.ic_devices), History(R.drawable.ic_history),
    Bell(R.drawable.ic_bell), Backup(R.drawable.ic_backup), Print(R.drawable.ic_print), Store(R.drawable.ic_store),
    Category(R.drawable.ic_category), Fields(R.drawable.ic_fields), Bookmark(R.drawable.ic_bookmark),
    Mail(R.drawable.ic_mail), Exchange(R.drawable.ic_exchange), Storage(R.drawable.ic_storage), Cart(R.drawable.ic_cart),
    Maintenance(R.drawable.ic_maintenance), Upload(R.drawable.ic_upload), Help(R.drawable.ic_help),
    Theme(R.drawable.ic_theme), Qr(R.drawable.ic_qr), Select(R.drawable.ic_select), Move(R.drawable.ic_move),
    PersonAdd(R.drawable.ic_person_add), Note(R.drawable.ic_note), Archive(R.drawable.ic_archive),
}

/** The icon keys the server keeps for item types, in the order the picker shows them. */
internal val typeIcons = linkedMapOf(
    "package" to Glyph.Box, "laptop" to Glyph.Electronics, "smartphone" to Glyph.Phone, "tv" to Glyph.Tv, "camera" to Glyph.Camera,
    "headphones" to Glyph.Headphones, "gamepad-2" to Glyph.Gamepad, "watch" to Glyph.Watch, "refrigerator" to Glyph.Appliance,
    "washing-machine" to Glyph.Washer, "cooking-pot" to Glyph.Pot, "wine" to Glyph.Wine, "armchair" to Glyph.Furniture,
    "sofa" to Glyph.Sofa, "bed" to Glyph.Bed, "lamp" to Glyph.Lamp, "sprout" to Glyph.Plant, "wrench" to Glyph.Equipment,
    "hammer" to Glyph.Hammer, "drill" to Glyph.Drill, "car" to Glyph.Car, "bike" to Glyph.Bike, "sailboat" to Glyph.Boat,
    "plane" to Glyph.Plane, "tent" to Glyph.Tent, "dumbbell" to Glyph.Dumbbell, "shirt" to Glyph.Clothes, "gem" to Glyph.Gem,
    "glasses" to Glyph.Glasses, "book-open" to Glyph.Book, "music" to Glyph.Music, "disc-3" to Glyph.Disc, "guitar" to Glyph.Guitar,
    "palette" to Glyph.Palette, "coins" to Glyph.Coins, "stamp" to Glyph.Stamp, "layers" to Glyph.Layers, "toy-brick" to Glyph.Toy,
    "baby" to Glyph.Baby, "paw-print" to Glyph.Paw, "briefcase" to Glyph.Briefcase, "gift" to Glyph.Gift,
)

/** Icons of the item types of the open inventory, by slug. */
internal val typeGlyphs = mutableStateMapOf<String, Glyph>()

internal fun itemGlyph(type: String): Glyph = typeGlyphs[type] ?: when (type) {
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

/** The picture the user chose, in the place where others have a symbol. */
@Composable
internal fun IconTile(icon: String, size: Dp = 40.dp) = Box(
    Modifier.size(size).background(MaterialTheme.colorScheme.secondaryContainer, RoundedCornerShape(size / 4)), contentAlignment = Alignment.Center,
) { Text(icon, style = if (size > 48.dp) MaterialTheme.typography.headlineMedium else MaterialTheme.typography.titleLarge) }

/** The icon of a location or an area, or a pin when it has none. */
@Composable
internal fun PlaceIcon(icon: String, size: Dp = 56.dp) = if (icon.isBlank()) GlyphTile(Glyph.Place, size, size / 2) else IconTile(icon, size)

@Composable
internal fun GlyphTile(glyph: Glyph, size: Dp = 40.dp, glyphSize: Dp = 22.dp, modifier: Modifier = Modifier) {
    val colors = MaterialTheme.colorScheme
    val (fill, ink) = when (glyph) {
        Glyph.Equipment, Glyph.Rooms, Glyph.Place, Glyph.Shield, Glyph.Clothes ->
            colors.secondaryContainer to colors.onSecondaryContainer
        Glyph.Furniture, Glyph.Appliance, Glyph.Document, Glyph.Receipt, Glyph.Clock ->
            colors.tertiaryContainer to colors.onTertiaryContainer
        else -> colors.primaryContainer to colors.onPrimaryContainer
    }
    Box(modifier.size(size).background(fill, RoundedCornerShape(size / 4)), contentAlignment = Alignment.Center) {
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
        Modifier.fillMaxWidth().padding(horizontal = 32.dp, vertical = 48.dp), horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        GlyphTile(glyph, size = 72.dp, glyphSize = 36.dp)
        Text(title, style = MaterialTheme.typography.titleMedium, textAlign = TextAlign.Center)
        if (description != null) Text(description, style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center)
    }
}
