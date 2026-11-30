package com.genesis.app.review

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.platform.LocalContext
import androidx.core.content.edit
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.genesis.app.BuildConfig
import com.genesis.app.VerselyApplication
import com.genesis.core.domain.review.ReviewPromptRule
import com.google.android.play.core.review.ReviewManagerFactory
import com.google.android.play.core.ktx.launchReview
import com.google.android.play.core.ktx.requestReview
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.ChronoUnit

/**
 * Good moments call [goodMoment]; [ReviewPromptPresenter] shows Google's
 * in-app review when the rule allows it, as ReviewPrompter on iOS. What's
 * remembered stays on this device. Settings › Rate Versely counts as an
 * answer for this version. Only copies from Google Play keep the real record;
 * debug builds and copies installed another way keep their own, so testing
 * never uses up Play's ask (VRS-27).
 */
object ReviewPrompter {
    private const val PREFS = "review"
    private const val TEST_PREFS = "review.test"
    private const val PLAY_STORE = "com.android.vending"
    private const val FIRST_SEEN = "firstSeen"
    private const val LAST_ASKED_AT = "lastAskedAt"
    private const val LAST_ASKED_VERSION = "lastAskedVersion"

    private val _request = MutableStateFlow<Long?>(null)
    val request: StateFlow<Long?> = _request.asStateFlow()

    /** A chapter or plan day finished, a milestone, a prayer answered. */
    fun goodMoment() {
        _request.value = System.currentTimeMillis()
    }

    fun noteLaunch(context: Context) {
        val prefs = prefs(context)
        if (!prefs.contains(FIRST_SEEN)) prefs.edit { putLong(FIRST_SEEN, System.currentTimeMillis()) }
    }

    fun shouldAsk(context: Context, readingDays: Set<LocalDate>, today: LocalDate = LocalDate.now()): Boolean {
        val version = version(context) ?: return false
        val prefs = prefs(context)
        val firstSeen = prefs.getLong(FIRST_SEEN, 0L).takeIf { it > 0 }?.let(::day)
        val start = listOfNotNull(firstSeen, readingDays.minOrNull()).minOrNull() ?: today
        val lastAsked = prefs.getLong(LAST_ASKED_AT, 0L).takeIf { it > 0 }?.let(::day)
        return ReviewPromptRule.shouldAsk(
            version = version,
            lastAskedVersion = prefs.getString(LAST_ASKED_VERSION, null),
            daysInUse = ChronoUnit.DAYS.between(start, today).toInt(),
            readingDays = readingDays.size,
            lastAskedDaysAgo = lastAsked?.let { ChronoUnit.DAYS.between(it, today).toInt() },
        )
    }

    /** The prompt was asked for, or the person rated from Settings. */
    fun didAsk(context: Context) {
        val version = version(context) ?: return
        prefs(context).edit {
            putLong(LAST_ASKED_AT, System.currentTimeMillis())
            putString(LAST_ASKED_VERSION, version)
        }
        _request.value = null
    }

    /** The store page, for Settings › Rate Versely. */
    fun storeUrl(context: Context) = "https://play.google.com/store/apps/details?id=${context.packageName}"

    /** Settings › Developer: forget this copy's asks (test copies only). */
    fun resetTestRecord(context: Context) {
        if (!isTestBuild(context)) return
        prefs(context).edit { clear() }
        _request.value = null
    }

    /** A debug build, or a copy that didn't come from Google Play. */
    fun isTestBuild(context: Context): Boolean {
        if (BuildConfig.DEBUG) return true
        val installer = runCatching {
            context.packageManager.getInstallSourceInfo(context.packageName).installingPackageName
        }.getOrNull()
        return installer != PLAY_STORE
    }

    private fun prefs(context: Context) =
        context.getSharedPreferences(if (isTestBuild(context)) TEST_PREFS else PREFS, Context.MODE_PRIVATE)
    private fun day(millis: Long) = Instant.ofEpochMilli(millis).atZone(ZoneId.systemDefault()).toLocalDate()
    private fun version(context: Context): String? =
        runCatching { context.packageManager.getPackageInfo(context.packageName, 0).versionName }.getOrNull()?.takeIf { it.isNotBlank() }
}

/**
 * Shows Google's in-app review a moment after a good moment, when the rule
 * allows it and nothing else is going on: never during setup, in the
 * background or while the Bible is read aloud (VRS-23).
 */
@Composable
fun ReviewPromptPresenter(isReady: Boolean) {
    val context = LocalContext.current
    val app = context.applicationContext as VerselyApplication
    val request by ReviewPrompter.request.collectAsStateWithLifecycle()
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val ready by rememberUpdatedState(isReady)
    LaunchedEffect(Unit) { ReviewPrompter.noteLaunch(context) }
    LaunchedEffect(request) {
        if (request == null) return@LaunchedEffect
        delay(ReviewPromptRule.DELAY_MILLIS)
        if (!ready || !lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)) return@LaunchedEffect
        if (app.listening.state.value.isPlaying) return@LaunchedEffect
        if (!ReviewPrompter.shouldAsk(context, app.progress.readingDays)) return@LaunchedEffect
        val activity = context.findActivity() ?: return@LaunchedEffect
        ReviewPrompter.didAsk(context)
        // Google decides whether it really shows; failures are silent.
        runCatching {
            val manager = ReviewManagerFactory.create(context)
            manager.launchReview(activity, manager.requestReview())
        }
    }
}

private tailrec fun Context.findActivity(): Activity? = when (this) {
    is Activity -> this
    is ContextWrapper -> baseContext.findActivity()
    else -> null
}
