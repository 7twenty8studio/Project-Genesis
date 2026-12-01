package com.genesis.core.domain.theme

import java.time.LocalDate

/**
 * Settings › App Icon (AppIconChoice on iOS): the standard icon, Night, the
 * four seasons, Seasons to change with the calendar, or the Founders' icon
 * (gold on leather). The standard icon is free; the Founders' icon comes with
 * the Founder's pass; the rest come with Premium (`.premiumThemes`).
 */
enum class AppIconChoice(val rawValue: String) {
    STANDARD("standard"), NIGHT("night"), AUTUMN("autumn"), WINTER("winter"), SPRING("spring"), SUMMER("summer"), SEASONS("seasons"), FOUNDERS("founders");

    val isPremium: Boolean get() = this != STANDARD && this != FOUNDERS

    /** Only for Founders (the Founder's pass), never part of Premium. */
    val isFoundersOnly: Boolean get() = this == FOUNDERS

    /** The icon shown on a date (Seasons follows the calendar and where the person lives). */
    fun icon(date: LocalDate = LocalDate.now(), region: String? = java.util.Locale.getDefault().country): AppIconChoice = when (this) {
        SEASONS -> when (Season.current(date, region)) {
            Season.AUTUMN -> AUTUMN
            Season.WINTER -> WINTER
            Season.SPRING -> SPRING
            Season.SUMMER -> SUMMER
        }
        else -> this
    }

    /** What's shown without Premium (or, for the Founders' icon, the pass): the standard icon. */
    fun shown(premium: Boolean, founder: Boolean = false): AppIconChoice = when {
        isFoundersOnly -> if (founder) this else STANDARD
        isPremium && !premium -> STANDARD
        else -> this
    }

    companion object {
        fun of(raw: String?): AppIconChoice = entries.firstOrNull { it.rawValue == raw } ?: STANDARD
    }
}
