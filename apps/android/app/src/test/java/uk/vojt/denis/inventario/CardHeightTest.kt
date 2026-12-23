package uk.vojt.denis.inventario

import androidx.compose.ui.unit.dp
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class CardHeightTest {
    @Test fun cardsKeepTheirHeightAtTheNormalTextSize() {
        assertEquals(104.dp, cardHeight(1f, low = true))
        assertEquals(132.dp, cardHeight(1f, low = false))
    }

    @Test fun cardsGrowWithTheTextInThem() {
        for (scale in listOf(1.15f, 1.2f, 1.29f, 1.3f, 1.5f, 2f)) {
            assertTrue("low at $scale", cardHeight(scale, low = true) >= 22.dp + 80.dp * scale)
            assertTrue("normal at $scale", cardHeight(scale, low = false) >= 22.dp + 104.dp * scale)
        }
    }
}
