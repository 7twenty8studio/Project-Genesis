package com.genesis.core.domain.supporters

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class SupportersTest {
    @Test
    fun `the pass makes a Founder and any tip a Supporter`() {
        assertNull(SupporterLevel.from(emptyList()))
        assertNull(SupporterLevel.from(listOf("com.7twenty8studio.versely.premium")))
        assertEquals(SupporterLevel.SUPPORTER, SupporterLevel.from(listOf(SupportProduct.TIP_SMALL.id)))
        assertEquals(SupporterLevel.FOUNDER, SupporterLevel.from(listOf(SupportProduct.TIP_LARGE.id, SupportProduct.FOUNDER.id)))
        assertEquals(setOf(SupporterLevel.FOUNDER, SupporterLevel.SUPPORTER), SupporterLevel.held(listOf(SupportProduct.FOUNDER.id, SupportProduct.TIP_MEDIUM.id)))
        assertEquals(SupporterLevel.FOUNDER, SupporterLevel.best(SupporterLevel.SUPPORTER, SupporterLevel.FOUNDER))
        assertEquals(SupporterLevel.SUPPORTER, SupporterLevel.best(null, SupporterLevel.SUPPORTER))
    }

    @Test
    fun `both seals show, gold first, until one is chosen`() {
        val both = setOf(SupporterLevel.SUPPORTER, SupporterLevel.FOUNDER)
        assertEquals(listOf(SupporterLevel.FOUNDER, SupporterLevel.SUPPORTER), SealChoice.seals(both, null))
        assertEquals(listOf(SupporterLevel.SUPPORTER), SealChoice.seals(both, SealChoice.SUPPORTER))
        assertEquals(listOf(SupporterLevel.FOUNDER), SealChoice.seals(both, SealChoice.FOUNDER))
        // One seal held: the choice doesn't matter.
        assertEquals(listOf(SupporterLevel.SUPPORTER), SealChoice.seals(setOf(SupporterLevel.SUPPORTER), SealChoice.FOUNDER))
        assertEquals(emptyList(), SealChoice.seals(emptySet(), SealChoice.BOTH))
    }

    @Test
    fun `thank-you names`() {
        assertNull(ThankYouName.cleaned("   "))
        assertEquals("Maria", ThankYouName.cleaned("  Maria "))
        assertEquals(40, ThankYouName.cleaned("x".repeat(60))?.length)
        assertEquals("Maria G.", ThankYouName.suggestion("Maria  Gonzalez"))
        assertEquals("Maria", ThankYouName.suggestion("Maria"))
        assertEquals("", ThankYouName.suggestion(null))
    }

    @Test
    fun `purchases go to the server when they or the account change`() {
        val tokens = listOf("b", "a")
        assertFalse(SupporterSyncPolicy.shouldSync(null, tokens, null, force = true))
        assertFalse(SupporterSyncPolicy.shouldSync("u1", emptyList(), null, force = true))
        assertTrue(SupporterSyncPolicy.shouldSync("u1", tokens, null, force = false))
        val last = SupporterSyncPolicy.fingerprint("U1", listOf("a", "b"))
        assertFalse(SupporterSyncPolicy.shouldSync("u1", tokens, last, force = false))
        assertTrue(SupporterSyncPolicy.shouldSync("u2", tokens, last, force = false))
        assertTrue(SupporterSyncPolicy.shouldSync("u1", tokens, last, force = true))
    }
}
