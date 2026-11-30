package com.genesis.core.domain.review

/**
 * When Versely may show the store's rating prompt (VRS-23), as
 * ReviewPromptRule on iOS (shared cases: fixtures/review_prompt.json). Only
 * Google's own in-app review, never a question of ours first (no "review
 * gating"), after real use: a week in, five days of reading. Once per app
 * version on this device, at least 30 days apart; a new phone or a
 * reinstall starts fresh. Google limits how often it really shows, too.
 */
object ReviewPromptRule {
    const val MINIMUM_DAYS_IN_USE = 7
    const val MINIMUM_READING_DAYS = 5
    const val DAYS_BETWEEN_ASKS = 30
    /** After the good moment, so its ribbon or banner is seen first. */
    const val DELAY_MILLIS = 1_500L

    fun shouldAsk(version: String, lastAskedVersion: String?, daysInUse: Int, readingDays: Int, lastAskedDaysAgo: Int?): Boolean {
        if (lastAskedVersion == version) return false
        if (daysInUse < MINIMUM_DAYS_IN_USE || readingDays < MINIMUM_READING_DAYS) return false
        if (lastAskedDaysAgo != null && lastAskedDaysAgo < DAYS_BETWEEN_ASKS) return false
        return true
    }
}
