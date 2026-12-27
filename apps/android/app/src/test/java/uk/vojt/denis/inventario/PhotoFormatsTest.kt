package uk.vojt.denis.inventario

import org.junit.Assert.assertEquals
import org.junit.Test

class PhotoFormatsTest {
    /** The first bytes of a file. A character is a byte. */
    private fun refused(head: String, mime: String) = isRefusedPicture(head.toByteArray(Charsets.ISO_8859_1).copyOf(12), mime)

    @Test fun theServerTakesFourFormatsOfPictures() {
        val taken = mapOf("JPEG" to "\u00FF\u00D8\u00FF\u00E1", "PNG" to "\u0089PNG\r\n\u001A\n", "GIF" to "GIF89a", "WebP" to "RIFF\u0001\u0002\u0003\u0004WEBP")
        assertEquals(taken.mapValues { false }, taken.mapValues { (_, head) -> refused(head, "image/heic") })
        val others = mapOf("HEIC" to "\u0000\u0000\u0000\u0024ftypheic", "HEIF" to "\u0000\u0000\u0000\u0018ftypmif1", "AVIF" to "\u0000\u0000\u0000\u0020ftypavif",
            "BMP" to "BM\u0036\u0012", "DNG" to "II*\u0000", "SVG" to "<svg xmlns=", "a sound in RIFF" to "RIFF\u0001\u0002\u0003\u0004WAVE")
        assertEquals(others.mapValues { true }, others.mapValues { (_, head) -> refused(head, "image/jpeg") })
    }

    @Test fun aHeicIsKnownWithoutItsType() {
        assertEquals(true, refused("\u0000\u0000\u0000\u0024ftypheic", "application/octet-stream"))
        assertEquals(true, refused("\u0000\u0000\u0000\u0020ftypavif", "application/octet-stream"))
        assertEquals("a BMP", true, refused("BM\u0036\u0012\u0000\u0000\u0000\u0000\u0000\u0000", "application/octet-stream"))
    }

    @Test fun whatIsNoPictureStaysAsItIs() {
        assertEquals(false, refused("%PDF-1.7", "application/pdf"))
        assertEquals("another app calls it a photo", false, refused("%PDF-1.7", "image/jpeg"))
        assertEquals("another app calls it a photo", false, refused("PK\u0003\u0004", "image/jpeg"))
        assertEquals(false, refused("\u0000\u0000\u0000\u0018ftypmp42", "video/mp4"))
        assertEquals(false, refused("BMW manual", "text/plain"))
        assertEquals(false, refused("", "application/octet-stream"))
    }

    @Test fun aPhotoIsOnlyAsLargeAsTheMemoryAllows() {
        fun divisor(megapixels: Long, megabytes: Long) = shrinking(megapixels * 1_000_000, megabytes * 1_000_000)
        assertEquals("the photo of a usual camera always keeps its size", 1, divisor(12, -10))
        assertEquals(2, divisor(50, -10))
        assertEquals(1, divisor(50, 400))
        assertEquals(2, divisor(50, 399))
        assertEquals(1, divisor(200, 1600))
        assertEquals(2, divisor(200, 1000))
        assertEquals(4, divisor(200, 850))
        assertEquals(null, divisor(200, 849))
    }

    @Test fun aConvertedPhotoGetsTheNameOfAJpeg() {
        assertEquals("IMG_1.jpg", jpegName("IMG_1.HEIC"))
        assertEquals("Receipt.of.May.jpg", jpegName("Receipt.of.May.heic"))
        assertEquals("Photo.jpg", jpegName("Photo"))
        assertEquals("Wrong name.jpg", jpegName("Wrong name.jpg"))
        assertEquals("x".repeat(196) + ".jpg", jpegName("x".repeat(200)))
    }
}
