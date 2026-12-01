package com.genesis.core.domain.supporters

/**
 * Supporting Versely (VRS-26), as SupportProduct.swift: the Founder's pass
 * and three tips. On Google Play the pass is a one-time product kept for
 * good, and tips are consumable (given as often as people like). Separate
 * from Premium both ways.
 */
enum class SupportProduct(val id: String, val fallbackPrice: String) {
    FOUNDER("com.7twenty8studio.versely.founder", "$19.99"),
    TIP_SMALL("com.7twenty8studio.versely.tip.small", "$2.99"),
    TIP_MEDIUM("com.7twenty8studio.versely.tip.medium", "$6.99"),
    TIP_LARGE("com.7twenty8studio.versely.tip.large", "$14.99"),
    ;

    val isTip: Boolean get() = this != FOUNDER

    companion object {
        val tips = listOf(TIP_SMALL, TIP_MEDIUM, TIP_LARGE)
        val ids: Set<String> = entries.map { it.id }.toSet()
        fun of(id: String): SupportProduct? = entries.firstOrNull { it.id == id }
    }
}

/** A supporter's seal: gold for Founders, copper for anyone who tipped. No numbering. */
enum class SupporterLevel(val rawValue: String) {
    SUPPORTER("supporter"), FOUNDER("founder");

    companion object {
        fun of(raw: String?): SupporterLevel? = entries.firstOrNull { it.rawValue == raw }

        /** The seal the purchases give: the pass makes a Founder, any tip a Supporter. */
        fun from(productIds: Iterable<String>): SupporterLevel? = best(held(productIds))

        /** Every seal the purchases give: a Founder who also tipped holds both. */
        fun held(productIds: Iterable<String>): Set<SupporterLevel> =
            productIds.mapNotNull(SupportProduct::of).map { if (it == SupportProduct.FOUNDER) FOUNDER else SUPPORTER }.toSet()

        fun best(held: Collection<SupporterLevel>): SupporterLevel? = held.maxByOrNull { it.ordinal }

        /** The higher of two seals (this Google account's and the Versely account's). */
        fun best(first: SupporterLevel?, second: SupporterLevel?): SupporterLevel? = best(listOfNotNull(first, second))
    }
}

/**
 * Which seals a supporter shows when they hold both: the gold, the copper,
 * or both, gold first. Until they choose, both show.
 */
enum class SealChoice(val rawValue: String) {
    FOUNDER("founder"), SUPPORTER("supporter"), BOTH("both");

    companion object {
        fun of(raw: String?): SealChoice? = entries.firstOrNull { it.rawValue == raw }

        /** The seals shown, gold first: the choice among those held, or every seal held until one is chosen. */
        fun seals(held: Set<SupporterLevel>, choice: SealChoice?): List<SupporterLevel> {
            val ordered = listOf(SupporterLevel.FOUNDER, SupporterLevel.SUPPORTER).filter { it in held }
            if (ordered.size < 2) return ordered
            return when (choice) {
                FOUNDER -> listOf(SupporterLevel.FOUNDER)
                SUPPORTER -> listOf(SupporterLevel.SUPPORTER)
                BOTH, null -> ordered
            }
        }
    }
}

/** The name a Founder gives for the Thank You list: trimmed, at most 40 characters, null when empty. */
object ThankYouName {
    const val MAX_LENGTH = 40

    fun cleaned(text: String): String? = text.trim().takeIf { it.isNotEmpty() }?.take(MAX_LENGTH)

    /** The first name and the last name's initial ("Maria G."), or the one name there is. */
    fun suggestion(fullName: String?): String {
        val parts = fullName.orEmpty().split(Regex("\\s+")).filter { it.isNotEmpty() }
        val first = parts.firstOrNull() ?: return ""
        if (parts.size < 2) return first
        return "$first ${parts.last().first()}."
    }
}

/** When the server is told about this Google account's support purchases: whenever they or the account change. */
object SupporterSyncPolicy {
    fun fingerprint(account: String, tokens: Collection<String>): String =
        "${account.lowercase()}|${tokens.sorted().joinToString(",")}"

    fun shouldSync(account: String?, tokens: Collection<String>, last: String?, force: Boolean): Boolean {
        if (account == null || tokens.isEmpty()) return false
        return force || last != fingerprint(account, tokens)
    }
}
