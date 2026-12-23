package uk.vojt.denis.inventario

import androidx.compose.ui.unit.Density
import org.junit.Assert.assertEquals
import org.junit.Test

class PhotoColumnsTest {
    @Test fun phonesShowThreePhotosInARowAndTwoWithLargeText() {
        for (window in listOf(384, 411)) {
            assertEquals("$window dp", 3, columns(window, fontScale = 1f))
            assertEquals("$window dp, large text", 2, columns(window, fontScale = 1.3f))
        }
    }

    @Test fun aNarrowPhoneWithLargeTextKeepsTwoColumns() {
        for (fontScale in listOf(1f, 1.3f, 2f)) assertEquals("text size $fontScale", 2, columns(320, fontScale))
    }

    @Test fun aWideScreenFitsMorePhotos() = assertEquals(4, columns(800, fontScale = 2f))

    @Test fun aPhoneOnItsSideKeepsItsPhotosSmall() {
        assertEquals(3, columns(670, fontScale = 1f))
        assertEquals(5, columns(670, fontScale = 1f, low = true))
    }

    @Test fun aGridWithoutRoomStillHasAColumn() = assertEquals(listOf(0), sizes(0, fontScale = 2f))

    /** The columns of a window this wide, which has 16 dp of padding on both sides. */
    private fun columns(window: Int, fontScale: Float, low: Boolean = false) = sizes(window - 32, fontScale, low).size

    private fun sizes(width: Int, fontScale: Float, low: Boolean = false) = with(PhotoGrid(low)) {
        with(Density(DENSITY, fontScale)) { calculateCrossAxisCellSizes((width * DENSITY).toInt(), (10 * DENSITY).toInt()) }
    }

    private companion object {
        const val DENSITY = 2.8125f
    }
}
