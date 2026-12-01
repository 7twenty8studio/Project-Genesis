package com.genesis.app.supporters

import android.app.Activity
import android.content.Context
import android.util.Log
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.edit
import com.android.billingclient.api.AcknowledgePurchaseParams
import com.android.billingclient.api.BillingClient
import com.android.billingclient.api.BillingClientStateListener
import com.android.billingclient.api.BillingFlowParams
import com.android.billingclient.api.BillingResult
import com.android.billingclient.api.ConsumeParams
import com.android.billingclient.api.PendingPurchasesParams
import com.android.billingclient.api.ProductDetails
import com.android.billingclient.api.Purchase
import com.android.billingclient.api.PurchasesUpdatedListener
import com.android.billingclient.api.QueryProductDetailsParams
import com.android.billingclient.api.QueryPurchasesParams
import com.android.billingclient.api.acknowledgePurchase
import com.android.billingclient.api.consumePurchase
import com.android.billingclient.api.queryProductDetails
import com.android.billingclient.api.queryPurchasesAsync
import com.genesis.app.R
import com.genesis.app.VerselyApplication
import com.genesis.app.settings.AppIcons
import com.genesis.app.settings.Entitlements
import com.genesis.core.cloud.SupabaseError
import com.genesis.core.domain.supporters.SealChoice
import com.genesis.core.domain.supporters.SupportProduct
import com.genesis.core.domain.supporters.SupporterLevel
import com.genesis.core.domain.supporters.SupporterSyncPolicy
import java.time.Instant
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.add
import kotlinx.serialization.json.addJsonObject
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray

/** What the signed-in supporter chose to show, and since when they've supported. Both choices start off. */
data class SupporterChoices(
    val showInGroups: Boolean = false,
    val thankYou: Boolean = false,
    val thankYouName: String? = null,
    val supporterSince: Instant? = null,
    val founderSince: Instant? = null,
)

/** One name in the Founders' Thank You list. */
data class FounderName(val name: String, val since: Instant?)

/** Something the supporter chose couldn't be saved; [message] [text] is a string resource to show. */
class SupporterException(val text: Int) : Exception()

/**
 * Supporting Versely (VRS-26) on Google Play, as SupporterService on iOS: the
 * Founder's pass (a one-time product kept for good) and tips (consumable, so
 * they can be given again), and the seal they give.
 *
 * The seal is the higher of two answers: this Google account's purchases and
 * the signed-in account's (public.my_supporter(), so a Founder is one on
 * every phone they sign in on). New purchases are acknowledged here (Play
 * refunds them otherwise), a tip is consumed at once, and their tokens are
 * kept so they reach supporter-sync whenever they or the account change.
 * The last answers are kept, so Leather Bound doesn't flicker off while
 * Play loads. Being a Founder unlocks Leather Bound and the Founders' app
 * icon (`Entitlements.isFounder`); Premium never does.
 */
class Supporters(private val app: VerselyApplication) : PurchasesUpdatedListener {
    enum class Outcome { PURCHASED, PENDING, CANCELLED, FAILED, UNAVAILABLE }

    /** From this Google account's purchases (kept, since tips are consumed). */
    var storeHeld: Set<SupporterLevel> by mutableStateOf(emptySet())
        private set
    /** From the signed-in account (empty when signed out). */
    var accountHeld: Set<SupporterLevel> by mutableStateOf(emptySet())
        private set
    private var accountLevel: SupporterLevel? by mutableStateOf(null)
    var choices: SupporterChoices by mutableStateOf(SupporterChoices())
        private set
    /** Which seals show when both are held (null: not chosen, both show). */
    var sealChoice: SealChoice? by mutableStateOf(null)
        private set
    var prices: Map<SupportProduct, String> by mutableStateOf(emptyMap())
        private set
    var isPurchasing: Boolean by mutableStateOf(false)
        private set
    /** Play answered with the products (false until the Play Console has them). */
    var isAvailable: Boolean by mutableStateOf(false)
        private set

    val level: SupporterLevel? get() = SupporterLevel.best(SupporterLevel.best(storeHeld), accountLevel)
    val isFounder: Boolean get() = level == SupporterLevel.FOUNDER

    /** Every seal held: a Founder who also tipped holds gold and copper. */
    val held: Set<SupporterLevel> get() = storeHeld + accountHeld + listOfNotNull(level)
    val shownSeals: List<SupporterLevel> get() = SealChoice.seals(held, sealChoice)
    val canChooseSeal: Boolean get() = held.size > 1

    fun price(product: SupportProduct): String = prices[product] ?: product.fallbackPrice

    private val prefs = app.getSharedPreferences("supporters", Context.MODE_PRIVATE)
    private val json = Json { ignoreUnknownKeys = true }
    private var details: Map<String, ProductDetails> = emptyMap()
    private var waiting: CompletableDeferred<Outcome>? = null
    private var lastAccountCheck: Pair<String, Long>? = null

    private val client: BillingClient = BillingClient.newBuilder(app)
        .setListener(this)
        .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
        .enableAutoServiceReconnection()
        .build()

    init {
        storeHeld = readHeld(prefs.getString(STORE_HELD, null))
        accountHeld = readHeld(prefs.getString(ACCOUNT_HELD, null))
        accountLevel = SupporterLevel.of(prefs.getString(ACCOUNT_LEVEL, null))
        sealChoice = SealChoice.of(prefs.getString(SEAL_CHOICE, null))
        announce()
    }

    /** Connects to Play (once), loads prices and purchases, then asks the account. */
    fun start() {
        if (client.isReady) {
            app.scope.launch { refresh() }
            return
        }
        client.startConnection(object : BillingClientStateListener {
            override fun onBillingSetupFinished(result: BillingResult) {
                app.scope.launch {
                    if (result.responseCode == BillingClient.BillingResponseCode.OK) refresh() else refreshAccount()
                }
            }

            override fun onBillingServiceDisconnected() {}
        })
    }

    /** Re-reads this Google account's support purchases, tells the server when they changed, and asks for the account's seal. */
    suspend fun refresh(forceSync: Boolean = false) {
        if (client.isReady) {
            runCatching {
                val products = SupportProduct.entries.map {
                    QueryProductDetailsParams.Product.newBuilder().setProductId(it.id).setProductType(BillingClient.ProductType.INAPP).build()
                }
                val result = withContext(Dispatchers.IO) {
                    client.queryProductDetails(QueryProductDetailsParams.newBuilder().setProductList(products).build())
                }
                details = result.productDetailsList.orEmpty().associateBy { it.productId }
                prices = details.mapNotNull { (id, product) ->
                    val price = product.oneTimePurchaseOfferDetails?.formattedPrice ?: return@mapNotNull null
                    SupportProduct.of(id)?.let { it to price }
                }.toMap()
                isAvailable = details.isNotEmpty()
                val purchases = withContext(Dispatchers.IO) {
                    client.queryPurchasesAsync(QueryPurchasesParams.newBuilder().setProductType(BillingClient.ProductType.INAPP).build())
                }.purchasesList
                purchases.filter { it.purchaseState == Purchase.PurchaseState.PURCHASED }.forEach { settle(it) }
            }.onFailure { Log.w(TAG, "refresh", it) }
        }
        syncWithServer(forceSync)
        refreshAccount(force = forceSync)
    }

    /** Opens Google Play's purchase sheet for the pass or a tip. */
    suspend fun purchase(activity: Activity, product: SupportProduct): Outcome {
        val found = details[product.id] ?: return Outcome.UNAVAILABLE
        val params = BillingFlowParams.ProductDetailsParams.newBuilder().setProductDetails(found).build()
        val flow = BillingFlowParams.newBuilder().setProductDetailsParamsList(listOf(params))
        // The account it's for, as iOS's appAccountToken.
        app.account.state.value.user?.id?.lowercase()?.let(flow::setObfuscatedAccountId)
        val outcome = CompletableDeferred<Outcome>()
        waiting = outcome
        isPurchasing = true
        try {
            val launched = withContext(Dispatchers.Main) { client.launchBillingFlow(activity, flow.build()) }
            if (launched.responseCode != BillingClient.BillingResponseCode.OK) {
                waiting = null
                return if (launched.responseCode == BillingClient.BillingResponseCode.USER_CANCELED) Outcome.CANCELLED else Outcome.FAILED
            }
            return outcome.await()
        } finally {
            isPurchasing = false
        }
    }

    override fun onPurchasesUpdated(result: BillingResult, purchases: MutableList<Purchase>?) {
        val ours = purchases.orEmpty().filter { purchase -> purchase.products.any { it in SupportProduct.ids } }
        val outcome = when (result.responseCode) {
            BillingClient.BillingResponseCode.OK -> when {
                ours.any { it.purchaseState == Purchase.PurchaseState.PURCHASED } -> Outcome.PURCHASED
                ours.any { it.purchaseState == Purchase.PurchaseState.PENDING } -> Outcome.PENDING
                else -> Outcome.FAILED
            }
            BillingClient.BillingResponseCode.USER_CANCELED -> Outcome.CANCELLED
            BillingClient.BillingResponseCode.ITEM_ALREADY_OWNED -> Outcome.PURCHASED
            else -> Outcome.FAILED
        }
        app.scope.launch {
            ours.filter { it.purchaseState == Purchase.PurchaseState.PURCHASED }.forEach { settle(it) }
            if (outcome == Outcome.PURCHASED) refresh(forceSync = true)
            waiting?.complete(outcome)
            waiting = null
        }
    }

    /** Restores the pass bought with this Google account; true when there's a seal. */
    suspend fun restore(): Boolean {
        refresh(forceSync = true)
        return level != null
    }

    /** Keeps a purchase's token, then acknowledges the pass or consumes a tip, so Play keeps it. */
    private suspend fun settle(purchase: Purchase) {
        val product = purchase.products.firstNotNullOfOrNull(SupportProduct::of) ?: return
        remember(product, purchase.purchaseToken)
        runCatching {
            if (product == SupportProduct.FOUNDER) {
                if (!purchase.isAcknowledged) {
                    withContext(Dispatchers.IO) {
                        client.acknowledgePurchase(AcknowledgePurchaseParams.newBuilder().setPurchaseToken(purchase.purchaseToken).build())
                    }
                }
            } else {
                withContext(Dispatchers.IO) {
                    client.consumePurchase(ConsumeParams.newBuilder().setPurchaseToken(purchase.purchaseToken).build())
                }
            }
        }.onFailure { Log.w(TAG, "settle", it) }
    }

    private fun tokens(): List<Pair<String, String>> =
        prefs.getStringSet(TOKENS, emptySet()).orEmpty().mapNotNull { entry ->
            val (id, token) = entry.split('|', limit = 2).takeIf { it.size == 2 } ?: return@mapNotNull null
            id to token
        }

    private fun remember(product: SupportProduct, token: String) {
        val all = (tokens() + (product.id to token)).distinct()
            // The pass first: the server takes 50 at most.
            .sortedBy { if (it.first == SupportProduct.FOUNDER.id) 0 else 1 }
            .take(MAX_TOKENS)
        prefs.edit { putStringSet(TOKENS, all.map { "${it.first}|${it.second}" }.toSet()) }
        storeHeld = storeHeld + SupporterLevel.held(listOf(product.id))
        prefs.edit { putString(STORE_HELD, writeHeld(storeHeld)) }
        announce()
    }

    /** Sends the purchases to supporter-sync when they or the account changed. */
    private suspend fun syncWithServer(force: Boolean) {
        val supabase = app.account.client ?: return
        val account = app.account.state.value.user?.id ?: return
        val purchases = tokens()
        if (!SupporterSyncPolicy.shouldSync(account, purchases.map { it.second }, prefs.getString(SYNCED, null), force)) return
        runCatching {
            val body = buildJsonObject {
                putJsonArray("playPurchases") {
                    purchases.forEach { (id, token) -> addJsonObject { put("productId", id); put("purchaseToken", token) } }
                }
            }
            val access = app.account.accessToken()
            val reply = withContext(Dispatchers.IO) { supabase.callFunction("supporter-sync", body.toString(), access) }
            val level = (json.parseToJsonElement(reply) as? JsonObject)?.get("level")?.let { (it as? JsonPrimitive)?.contentOrNull }
            prefs.edit { putString(SYNCED, SupporterSyncPolicy.fingerprint(account, purchases.map { it.second })) }
            setAccountLevel(SupporterLevel.of(level), account)
        }.onFailure { Log.w(TAG, "supporter-sync", it) }
    }

    /** Asks for the signed-in account's seal and choices (at most every six hours unless forced); signed out, forgets them. */
    suspend fun refreshAccount(force: Boolean = false) {
        val supabase = app.account.client
        val account = app.account.state.value.user?.id
        if (supabase == null || account == null) {
            setAccountLevel(null, null)
            choices = SupporterChoices()
            return
        }
        if (prefs.getString(ACCOUNT_OWNER, null) != account) setAccountLevel(null, account)
        val now = System.currentTimeMillis()
        val last = lastAccountCheck
        if (!force && last != null && last.first == account && now - last.second < ACCOUNT_INTERVAL_MS) return
        val token = runCatching { app.account.accessToken() }.getOrNull() ?: return
        runCatching {
            val text = withContext(Dispatchers.IO) { supabase.rpc("my_supporter", "{}", token) }
            val row = (json.parseToJsonElement(text.ifEmpty { "[]" }) as? JsonArray)?.firstOrNull() as? JsonObject
            lastAccountCheck = account to now
            setAccountLevel(SupporterLevel.of(row?.string("level")), account)
            choices = SupporterChoices(
                showInGroups = row?.bool("show_in_groups") ?: false,
                thankYou = row?.bool("thank_you") ?: false,
                thankYouName = row?.string("thank_you_name"),
                supporterSince = row?.string("supporter_since")?.let(::instant),
                founderSince = row?.string("founder_since")?.let(::instant),
            )
        }
        runCatching {
            val text = withContext(Dispatchers.IO) { supabase.rpc("my_supporter_seals", "{}", token) }
            val row = (json.parseToJsonElement(text.ifEmpty { "[]" }) as? JsonArray)?.firstOrNull() as? JsonObject ?: return@runCatching
            val seals = buildSet {
                if (row.bool("founder") == true) add(SupporterLevel.FOUNDER)
                if (row.bool("supporter") == true) add(SupporterLevel.SUPPORTER)
            }
            saveAccountHeld(seals)
            // The account's choice wins, so every phone and group agrees.
            SealChoice.of(row.string("shown_seal"))?.let(::setSealChoiceLocally)
        }
    }

    /** Chooses which seals show when both are held: here at once, and on the account (for its groups) when signed in. */
    suspend fun chooseSeal(choice: SealChoice) {
        setSealChoiceLocally(choice)
        val supabase = app.account.client ?: return
        if (app.account.state.value.user == null) return
        try {
            val token = app.account.accessToken()
            withContext(Dispatchers.IO) { supabase.rpc("set_supporter_seal", buildJsonObject { put("p_seal", choice.rawValue) }.toString(), token) }
        } catch (_: Throwable) {
            throw SupporterException(R.string.supporter_not_saved)
        }
    }

    /** Saves what the supporter chose to show. */
    suspend fun setChoices(showInGroups: Boolean, thankYou: Boolean, thankYouName: String?) {
        val supabase = app.account.client
        if (supabase == null || app.account.state.value.user == null) throw SupporterException(R.string.supporter_sign_in_first)
        try {
            val token = app.account.accessToken()
            val body = buildJsonObject {
                put("p_show_in_groups", showInGroups)
                put("p_thank_you", thankYou)
                if (thankYouName != null) put("p_thank_you_name", thankYouName) else put("p_thank_you_name", JsonNull)
            }
            withContext(Dispatchers.IO) { supabase.rpc("set_supporter_preferences", body.toString(), token) }
        } catch (error: SupabaseError) {
            throw SupporterException(if (error.message?.contains("another name") == true) R.string.supporter_other_name else R.string.supporter_not_saved)
        } catch (_: Throwable) {
            throw SupporterException(R.string.supporter_not_saved)
        }
        choices = choices.copy(showInGroups = showInGroups, thankYou = thankYou, thankYouName = thankYouName)
    }

    /** The seals a group's members chose to show there, gold first (empty offline). */
    suspend fun seals(group: String): Map<String, List<SupporterLevel>> {
        val supabase = app.account.client ?: return emptyMap()
        if (app.account.state.value.user == null) return emptyMap()
        return runCatching {
            val token = app.account.accessToken()
            val text = withContext(Dispatchers.IO) { supabase.rpc("group_member_seals", buildJsonObject { put("p_group", group.lowercase()) }.toString(), token) }
            val held = mutableMapOf<String, MutableSet<SupporterLevel>>()
            (json.parseToJsonElement(text.ifEmpty { "[]" }) as? JsonArray).orEmpty().forEach { element ->
                val row = element as? JsonObject ?: return@forEach
                val user = row.string("user_id")?.lowercase() ?: return@forEach
                SupporterLevel.of(row.string("level"))?.let { held.getOrPut(user) { mutableSetOf() }.add(it) }
            }
            held.mapValues { SealChoice.seals(it.value, SealChoice.BOTH) }
        }.getOrDefault(emptyMap())
    }

    /** The Founders' Thank You list (anyone may read it); null when it couldn't be loaded. */
    suspend fun thankYouList(): List<FounderName>? {
        val supabase = app.account.client ?: return null
        return runCatching {
            val token = if (app.account.state.value.user != null) runCatching { app.account.accessToken() }.getOrNull() else null
            val text = withContext(Dispatchers.IO) { supabase.rpc("founders_thank_you", "{}", token) }
            (json.parseToJsonElement(text.ifEmpty { "[]" }) as? JsonArray).orEmpty().mapNotNull { element ->
                val row = element as? JsonObject ?: return@mapNotNull null
                FounderName(row.string("name") ?: return@mapNotNull null, row.string("founder_since")?.let(::instant))
            }
        }.getOrNull()
    }

    private fun setSealChoiceLocally(choice: SealChoice) {
        sealChoice = choice
        prefs.edit { putString(SEAL_CHOICE, choice.rawValue) }
    }

    private fun saveAccountHeld(held: Set<SupporterLevel>) {
        accountHeld = held
        prefs.edit { putString(ACCOUNT_HELD, writeHeld(held)) }
        announce()
    }

    private fun setAccountLevel(level: SupporterLevel?, account: String?) {
        // Signed out, or another account: not the last one's seals.
        if (account == null || prefs.getString(ACCOUNT_OWNER, null) != account) saveAccountHeld(emptySet())
        accountLevel = level
        prefs.edit {
            putString(ACCOUNT_LEVEL, level?.rawValue)
            putString(ACCOUNT_OWNER, account)
        }
        announce()
    }

    /** Leather Bound and the Founders' icon follow the seal. */
    private fun announce() {
        val founder = isFounder
        if (Entitlements.isFounder != founder) {
            Entitlements.updateFounder(founder)
            AppIcons.apply(app)
        }
    }

    private fun JsonObject.string(key: String): String? = (this[key] as? JsonPrimitive)?.takeIf { it.isString }?.content
    private fun JsonObject.bool(key: String): Boolean? = (this[key] as? JsonPrimitive)?.booleanOrNull

    companion object {
        private const val TAG = "Supporters"
        private const val TOKENS = "tokens"
        private const val STORE_HELD = "storeHeld"
        private const val ACCOUNT_HELD = "accountHeld"
        private const val ACCOUNT_LEVEL = "accountLevel"
        private const val ACCOUNT_OWNER = "accountOwner"
        private const val SEAL_CHOICE = "sealChoice"
        private const val SYNCED = "serverSync"
        private const val MAX_TOKENS = 50
        private const val ACCOUNT_INTERVAL_MS = 6L * 60 * 60 * 1000

        private fun readHeld(text: String?): Set<SupporterLevel> = text.orEmpty().split(',').mapNotNull(SupporterLevel::of).toSet()
        private fun writeHeld(held: Set<SupporterLevel>): String = held.map { it.rawValue }.sorted().joinToString(",")
        private fun instant(text: String): Instant? = runCatching { java.time.OffsetDateTime.parse(text).toInstant() }.getOrNull()
    }
}
