package com.genesis.core.domain.theme

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class LeatherBoundTest {
    @Test
    fun `a phone shows one page with the gilt fore-edge on the right`() {
        val book = LeatherBound.book(SceneSize(412.0, 915.0), safeTop = 24.0, safeBottom = 24.0)
        assertEquals(LeatherBound.Art.TALL, book.picture.art)
        assertEquals(0.0, book.paper.x)
        assertEquals(412.0 - LeatherBound.FORE_EDGE, book.paper.width)
        // The page starts under the status bar and ends above the gesture bar.
        assertEquals(29.0, book.paper.y)
        assertTrue(book.paper.maxY < 915.0)
        // The picture reaches past the page into the fore-edge, never short of the area.
        assertTrue(book.picture.slices.last().xEnd >= 412.0 - 0.5)
        assertTrue(book.picture.slices.zipWithNext().all { (a, b) -> kotlin.math.abs(a.xEnd - b.x) < 0.001 })
    }

    @Test
    fun `a wide area shows gilt on both sides, mirrored, with the paper between`() {
        val book = LeatherBound.book(SceneSize(1280.0, 800.0), safeTop = 24.0, safeBottom = 0.0)
        assertEquals(LeatherBound.Art.WIDE, book.picture.art)
        assertTrue(book.paper.x > 0)
        assertEquals(1280.0, book.paper.x * 2 + book.paper.width, 0.001)
        assertTrue(book.outerRoom > 0)
        assertTrue(book.picture.slices.any { it.isMirrored })
        assertFalse(book.picture.slices.first().isMirrored)
    }

    @Test
    fun `nothing to fill gives no slices`() {
        assertEquals(emptyList(), LeatherBound.strip(0.0..0.1, 0.1..0.5, 0.5..1.0, x = 0.0, width = 0.0, unit = 100.0))
        assertEquals(emptyList(), LeatherBound.strip(0.0..0.1, 0.1..0.5, 0.5..1.0, x = 0.0, width = 100.0, unit = Double.NaN))
    }
}
