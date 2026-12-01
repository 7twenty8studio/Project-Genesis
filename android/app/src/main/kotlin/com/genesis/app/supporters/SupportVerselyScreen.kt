package com.genesis.app.supporters

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.genesis.app.R
import com.genesis.app.VerselyApplication
import com.genesis.app.settings.Divider_
import com.genesis.app.settings.Footer
import com.genesis.app.settings.Group
import com.genesis.app.settings.Header
import com.genesis.app.settings.Row_
import com.genesis.app.settings.SettingSwitch
import com.genesis.core.design.LocalReaderColors
import com.genesis.core.domain.supporters.SealChoice
import com.genesis.core.domain.supporters.SupportProduct
import com.genesis.core.domain.supporters.SupporterLevel
import com.genesis.core.domain.supporters.ThankYouName
import com.genesis.core.domain.theme.ReaderTheme
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import kotlinx.coroutines.launch

/** Anywhere the Founder's pass is asked for (Leather Bound, the Founders' icon) opens Support Versely here; AppShell shows it. */
object SupportPage {
    var isShown: Boolean by mutableStateOf(false)
        private set

    fun open() {
        isShown = true
    }

    fun close() {
        isShown = false
    }
}

/** A supporter's seal: gold for Founders, copper for Supporters. */
@Composable
fun SupporterSeal(level: SupporterLevel, size: Dp = 20.dp, modifier: Modifier = Modifier) {
    val label = stringResource(level.title)
    Image(
        painterResource(if (level == SupporterLevel.FOUNDER) R.drawable.supporter_seal_founder else R.drawable.supporter_seal_supporter),
        contentDescription = label,
        modifier = modifier.size(size),
    )
}

/** The seals a supporter shows, side by side, gold first. */
@Composable
fun SupporterSeals(levels: List<SupporterLevel>, size: Dp = 20.dp, modifier: Modifier = Modifier) {
    Row(modifier, horizontalArrangement = Arrangement.spacedBy(maxOf(2.dp, size * 0.15f))) {
        levels.forEach { SupporterSeal(it, size) }
    }
}

/** The small gold seal on something that comes with the Founder's pass, not Premium. */
@Composable
fun FounderTag() {
    val label = stringResource(R.string.for_founders)
    Image(
        painterResource(R.drawable.supporter_seal_founder),
        contentDescription = label,
        modifier = Modifier.padding(top = 2.dp).size(18.dp),
    )
}

internal val SupporterLevel.title: Int
    get() = if (this == SupporterLevel.FOUNDER) R.string.supporter_founder else R.string.supporter_supporter

private val SupportProduct.title: Int
    get() = when (this) {
        SupportProduct.FOUNDER -> R.string.founders_pass
        SupportProduct.TIP_SMALL -> R.string.tip_small
        SupportProduct.TIP_MEDIUM -> R.string.tip_medium
        SupportProduct.TIP_LARGE -> R.string.tip_large
    }

private val SupportProduct.symbol: String
    get() = when (this) {
        SupportProduct.FOUNDER -> "✦"
        SupportProduct.TIP_SMALL -> "☕"
        SupportProduct.TIP_MEDIUM -> "🎁"
        SupportProduct.TIP_LARGE -> "♥"
    }

private val SealChoice.title: Int
    get() = when (this) {
        SealChoice.FOUNDER -> R.string.seal_gold
        SealChoice.SUPPORTER -> R.string.seal_copper
        SealChoice.BOTH -> R.string.seal_both
    }

private val dateFormat = DateTimeFormatter.ofLocalizedDate(FormatStyle.LONG)

/**
 * Settings › Support Versely, as SupportVerselyView on iOS (VRS-26): the
 * Founder's pass, three tips, which seal to show, the supporter's choices,
 * the Founders' Thank You list and Restore Purchases. Bought through Google
 * Play; separate from Premium both ways.
 */
@Composable
fun SupportVerselyScreen(
    onDone: () -> Unit,
    onAccount: () -> Unit,
    onReadInLeather: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = LocalReaderColors.current
    val context = LocalContext.current
    val app = context.applicationContext as VerselyApplication
    val supporters = app.supporters
    val scope = rememberCoroutineScope()
    var message by remember { mutableStateOf<Int?>(null) }
    var thanks by rememberSaveable { mutableStateOf<String?>(null) }
    var thankYouOpen by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(Unit) { supporters.start() }

    val thanked = thanks?.let(SupportProduct::of)
    if (thanked != null) {
        BackHandler { thanks = null }
        SupportThanksScreen(thanked, onDone = { thanks = null }, onReadInLeather = { thanks = null; onReadInLeather() }, modifier = modifier)
        return
    }
    if (thankYouOpen) {
        BackHandler { thankYouOpen = false }
        FoundersThankYouScreen(onDone = { thankYouOpen = false }, modifier = modifier)
        return
    }

    fun buy(product: SupportProduct) {
        val activity = context.findActivity() ?: return
        message = null
        scope.launch {
            when (supporters.purchase(activity, product)) {
                Supporters.Outcome.PURCHASED -> thanks = product.id
                Supporters.Outcome.PENDING -> message = R.string.support_pending
                Supporters.Outcome.UNAVAILABLE -> message = R.string.support_unavailable
                Supporters.Outcome.FAILED -> message = R.string.purchase_failed_android
                Supporters.Outcome.CANCELLED -> Unit
            }
        }
    }

    Column(modifier.fillMaxSize().background(colors.background).statusBarsPadding()) {
        Row(Modifier.padding(start = 20.dp, end = 8.dp, top = 16.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(
                stringResource(R.string.support_versely),
                style = MaterialTheme.typography.headlineSmall.copy(fontFamily = FontFamily.Serif, fontWeight = FontWeight.SemiBold),
                color = colors.text,
                modifier = Modifier.weight(1f).semantics { heading() },
            )
            TextButton(onClick = onDone) { Text(stringResource(R.string.done), color = colors.accent, fontWeight = FontWeight.SemiBold) }
        }
        Column(
            Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 8.dp).navigationBarsPadding().widthIn(max = 640.dp),
        ) {
            SupportHero(supporters.level, supporters.shownSeals, supporters.choices)
            message?.let {
                Text(stringResource(it), color = colors.accent, style = MaterialTheme.typography.bodyMedium, modifier = Modifier.padding(vertical = 8.dp))
            }

            Group { FounderPassCard(supporters.isFounder, supporters.price(SupportProduct.FOUNDER), supporters.isPurchasing) { buy(SupportProduct.FOUNDER) } }
            Footer(stringResource(R.string.founder_pass_footer))

            Header(stringResource(R.string.leave_a_tip))
            Group {
                SupportProduct.tips.forEachIndexed { index, tip ->
                    if (index > 0) Divider_()
                    TipRow(tip, supporters.price(tip), supporters.isPurchasing) { buy(tip) }
                }
            }
            Footer(stringResource(R.string.tips_footer))

            if (supporters.canChooseSeal) SealChoiceSection(supporters)
            if (supporters.level != null) SupporterChoicesSection(supporters, onAccount)

            Spacer(Modifier.height(20.dp))
            Group {
                Row_(stringResource(R.string.founders_thank_you), onClick = { thankYouOpen = true }, trailing = "›", icon = "✦")
                Divider_()
                Row_(stringResource(R.string.restore_purchases), onClick = {
                    message = null
                    scope.launch { message = if (supporters.restore()) R.string.support_restored else R.string.support_nothing_to_restore }
                }, icon = "↺")
            }
            Footer(stringResource(R.string.support_payments_footer))
            Spacer(Modifier.height(32.dp))
        }
    }
}

/** The top of the screen: the person's seal and a thank-you, or a few words on why support helps. */
@Composable
private fun SupportHero(level: SupporterLevel?, seals: List<SupporterLevel>, choices: SupporterChoices) {
    val colors = LocalReaderColors.current
    Column(
        Modifier.fillMaxWidth().padding(vertical = 16.dp).semantics(mergeDescendants = true) {},
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        if (level != null) {
            val shown = seals.ifEmpty { listOf(level) }
            SupporterSeals(shown, size = if (shown.size > 1) 72.dp else 88.dp)
            Text(
                stringResource(if (level == SupporterLevel.FOUNDER) R.string.support_thanks_founder else R.string.support_thanks_supporter),
                style = MaterialTheme.typography.titleLarge.copy(fontWeight = FontWeight.SemiBold),
                color = colors.text,
                textAlign = TextAlign.Center,
            )
            val since = if (level == SupporterLevel.FOUNDER) choices.founderSince else choices.supporterSince
            if (since != null) {
                Text(
                    stringResource(R.string.supporter_since, since.atZone(ZoneId.systemDefault()).toLocalDate().format(dateFormat)),
                    style = MaterialTheme.typography.bodySmall,
                    color = colors.secondaryText,
                )
            }
        } else {
            Row(verticalAlignment = Alignment.CenterVertically) {
                SupporterSeal(SupporterLevel.SUPPORTER, 52.dp)
                SupporterSeal(SupporterLevel.FOUNDER, 64.dp, Modifier.offset(x = (-10).dp))
            }
            Text(
                stringResource(R.string.support_hero_title),
                style = MaterialTheme.typography.titleLarge.copy(fontWeight = FontWeight.SemiBold),
                color = colors.text,
                textAlign = TextAlign.Center,
            )
            Text(stringResource(R.string.support_hero_body), style = MaterialTheme.typography.bodyMedium, color = colors.secondaryText, textAlign = TextAlign.Center)
        }
    }
}

/** The Founder's pass: what it gives, Leather Bound's picture, and the button. */
@Composable
private fun FounderPassCard(isFounder: Boolean, price: String, isPurchasing: Boolean, buy: () -> Unit) {
    val colors = LocalReaderColors.current
    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            SupporterSeal(SupporterLevel.FOUNDER, 52.dp)
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                listOf(R.string.founder_perk_seal, R.string.founder_perk_leather, R.string.founder_perk_icon, R.string.founder_perk_name).forEach { perk ->
                    Row {
                        Text("✓", color = colors.accent, fontWeight = FontWeight.Bold, modifier = Modifier.padding(end = 8.dp))
                        Text(stringResource(perk), style = MaterialTheme.typography.bodyMedium, color = colors.text)
                    }
                }
            }
        }
        LeatherPreview()
        if (isFounder) {
            Text(
                "✓ " + stringResource(R.string.founder_owned),
                style = MaterialTheme.typography.titleSmall,
                color = colors.accent,
                textAlign = TextAlign.Center,
                modifier = Modifier.fillMaxWidth(),
            )
        } else {
            Button(
                onClick = buy,
                enabled = !isPurchasing,
                colors = ButtonDefaults.buttonColors(containerColor = colors.accent, contentColor = colors.background),
                modifier = Modifier.fillMaxWidth(),
            ) {
                Text(stringResource(R.string.become_founder_for, price), style = MaterialTheme.typography.titleSmall, modifier = Modifier.padding(vertical = 4.dp))
            }
        }
    }
}

/** A glimpse of Leather Bound: the page's top with its gilt edge. */
@Composable
private fun LeatherPreview() {
    val description = stringResource(R.string.leather_preview)
    Box(
        Modifier.fillMaxWidth().height(120.dp).clip(RoundedCornerShape(12.dp)).semantics { contentDescription = description },
    ) {
        Image(
            painterResource(R.drawable.theme_scene_leather),
            contentDescription = null,
            contentScale = ContentScale.Crop,
            alignment = Alignment.TopEnd,
            modifier = Modifier.fillMaxSize(),
        )
        Text(
            stringResource(R.string.theme_leather),
            style = MaterialTheme.typography.labelMedium.copy(fontWeight = FontWeight.SemiBold),
            color = Color(0xFF2B2117),
            modifier = Modifier.align(Alignment.BottomStart).padding(10.dp)
                .background(Color(0xCCF4E6CC), RoundedCornerShape(50)).padding(horizontal = 10.dp, vertical = 4.dp),
        )
    }
}

@Composable
private fun TipRow(tip: SupportProduct, price: String, isPurchasing: Boolean, buy: () -> Unit) {
    val colors = LocalReaderColors.current
    Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(tip.symbol, color = colors.accent, textAlign = TextAlign.Center, modifier = Modifier.padding(end = 10.dp).size(28.dp))
        Text(stringResource(tip.title), style = MaterialTheme.typography.bodyLarge, color = colors.text, modifier = Modifier.weight(1f))
        OutlinedButton(onClick = buy, enabled = !isPurchasing, border = BorderStroke(1.dp, colors.accent)) {
            Text(price, color = colors.accent)
        }
    }
}

/** For a Founder who also tipped: which seal shows beside their name. */
@Composable
private fun SealChoiceSection(supporters: Supporters) {
    val colors = LocalReaderColors.current
    val scope = rememberCoroutineScope()
    var error by remember { mutableStateOf<Int?>(null) }
    val selected = supporters.sealChoice ?: SealChoice.BOTH
    Header(stringResource(R.string.seal_to_show))
    Group {
        Row(Modifier.padding(12.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            SealChoice.entries.forEach { choice ->
                val isSelected = choice == selected
                Column(
                    Modifier.weight(1f)
                        .clip(RoundedCornerShape(14.dp))
                        .background(if (isSelected) colors.accent.copy(alpha = 0.12f) else Color.Transparent)
                        .border(if (isSelected) 2.dp else 1.dp, if (isSelected) colors.accent else colors.secondaryText.copy(alpha = 0.25f), RoundedCornerShape(14.dp))
                        .clickable {
                            if (choice != supporters.sealChoice) {
                                error = null
                                scope.launch { runCatching { supporters.chooseSeal(choice) }.onFailure { error = (it as? SupporterException)?.text ?: R.string.supporter_not_saved } }
                            }
                        }
                        .semantics { role = Role.RadioButton; this.selected = isSelected }
                        .padding(vertical = 12.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Box(Modifier.height(44.dp), contentAlignment = Alignment.Center) {
                        SupporterSeals(SealChoice.seals(setOf(SupporterLevel.FOUNDER, SupporterLevel.SUPPORTER), choice), size = if (choice == SealChoice.BOTH) 30.dp else 40.dp)
                    }
                    Spacer(Modifier.height(8.dp))
                    Text(stringResource(choice.title), style = MaterialTheme.typography.bodyMedium.copy(fontWeight = if (isSelected) FontWeight.SemiBold else FontWeight.Normal), color = colors.text)
                }
            }
        }
    }
    error?.let { Footer(stringResource(it)) }
    Footer(stringResource(R.string.seal_choice_footer))
}

/** What a supporter chooses to show: their seal in their groups and, for Founders, their name in the Thank You list. Both off by default. */
@Composable
private fun SupporterChoicesSection(supporters: Supporters, onAccount: () -> Unit) {
    val colors = LocalReaderColors.current
    val app = LocalContext.current.applicationContext as VerselyApplication
    val signedIn = app.account.state.value.user != null
    val scope = rememberCoroutineScope()
    var name by rememberSaveable { mutableStateOf(supporters.choices.thankYouName ?: ThankYouName.suggestion(app.account.state.value.user?.name)) }
    var error by remember { mutableStateOf<Int?>(null) }
    var saving by remember { mutableStateOf(false) }

    fun save(showInGroups: Boolean, thankYou: Boolean, thankYouName: String?) {
        saving = true
        error = null
        scope.launch {
            runCatching { supporters.setChoices(showInGroups, thankYou, thankYouName) }
                .onFailure { error = (it as? SupporterException)?.text ?: R.string.supporter_not_saved }
            saving = false
        }
    }

    Header(stringResource(R.string.your_seal))
    Group {
        if (signedIn) {
            Box(Modifier.alpha(if (saving) 0.6f else 1f)) {
                SettingSwitch(stringResource(R.string.show_seal_in_groups), supporters.choices.showInGroups) { on ->
                    if (!saving) save(on, supporters.choices.thankYou, supporters.choices.thankYouName)
                }
            }
            if (supporters.isFounder) {
                Divider_()
                Box(Modifier.alpha(if (saving) 0.6f else 1f)) {
                    SettingSwitch(stringResource(R.string.thank_me_by_name), supporters.choices.thankYou) { on ->
                        if (saving) return@SettingSwitch
                        if (on && ThankYouName.cleaned(name) == null) error = R.string.type_name_first
                        else save(supporters.choices.showInGroups, on, ThankYouName.cleaned(name))
                    }
                }
                OutlinedTextField(
                    value = name,
                    onValueChange = { name = it.take(ThankYouName.MAX_LENGTH) },
                    placeholder = { Text(stringResource(R.string.thank_you_name_placeholder)) },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Words, imeAction = ImeAction.Done),
                    keyboardActions = KeyboardActions(onDone = {
                        if (supporters.choices.thankYou) save(supporters.choices.showInGroups, true, ThankYouName.cleaned(name))
                    }),
                    colors = OutlinedTextFieldDefaults.colors(focusedTextColor = colors.text, unfocusedTextColor = colors.text, focusedBorderColor = colors.accent),
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp),
                )
            }
        } else {
            Row_(stringResource(R.string.sign_in_to_choose), onClick = onAccount, trailing = "›", icon = "👤")
        }
    }
    error?.let { Text(stringResource(it), color = Color(0xFFB3261E), style = MaterialTheme.typography.bodySmall, modifier = Modifier.padding(start = 16.dp, top = 8.dp)) }
    Footer(stringResource(if (supporters.isFounder) R.string.supporter_choices_footer_founder else R.string.supporter_choices_footer))
}

/** The moment after a purchase: the seal and a thank-you; a new Founder can open Leather Bound at once and is asked, once, about the Thank You list. */
@Composable
private fun SupportThanksScreen(product: SupportProduct, onDone: () -> Unit, onReadInLeather: () -> Unit, modifier: Modifier) {
    val colors = LocalReaderColors.current
    val app = LocalContext.current.applicationContext as VerselyApplication
    val supporters = app.supporters
    val scope = rememberCoroutineScope()
    var name by rememberSaveable { mutableStateOf(ThankYouName.suggestion(app.account.state.value.user?.name)) }
    var saved by rememberSaveable { mutableStateOf(false) }
    var error by remember { mutableStateOf<Int?>(null) }
    val founder = product == SupportProduct.FOUNDER
    Column(modifier.fillMaxSize().background(colors.background).statusBarsPadding()) {
        Row(Modifier.fillMaxWidth().padding(end = 8.dp, top = 16.dp), horizontalArrangement = Arrangement.End) {
            TextButton(onClick = onDone) { Text(stringResource(R.string.done), color = colors.accent, fontWeight = FontWeight.SemiBold) }
        }
        Column(
            Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 24.dp).navigationBarsPadding().fillMaxWidth(),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(18.dp),
        ) {
            SupporterSeal(if (founder) SupporterLevel.FOUNDER else SupporterLevel.SUPPORTER, 140.dp, Modifier.padding(top = 24.dp))
            Text(
                stringResource(if (founder) R.string.welcome_founder else R.string.thank_you_exclaim),
                style = MaterialTheme.typography.headlineSmall.copy(fontWeight = FontWeight.SemiBold),
                color = colors.text,
            )
            Text(
                stringResource(if (founder) R.string.founder_thanks_body else R.string.tip_thanks_body),
                style = MaterialTheme.typography.bodyLarge,
                color = colors.secondaryText,
                textAlign = TextAlign.Center,
            )
            if (founder) {
                Button(
                    onClick = onReadInLeather,
                    colors = ButtonDefaults.buttonColors(containerColor = colors.accent, contentColor = colors.background),
                    modifier = Modifier.fillMaxWidth(),
                ) { Text(stringResource(R.string.read_in_leather), modifier = Modifier.padding(vertical = 4.dp)) }
                if (app.account.state.value.user != null && !supporters.choices.thankYou) {
                    Column(
                        Modifier.fillMaxWidth().background(colors.surface, RoundedCornerShape(14.dp)).padding(16.dp),
                        verticalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        Text(stringResource(R.string.thank_you_list_ask), style = MaterialTheme.typography.titleSmall, color = colors.text)
                        Text(stringResource(R.string.thank_you_list_ask_footer), style = MaterialTheme.typography.bodySmall, color = colors.secondaryText)
                        if (saved) {
                            Text("✓ " + stringResource(R.string.thank_you_list_added), color = colors.accent)
                        } else {
                            OutlinedTextField(
                                value = name,
                                onValueChange = { name = it.take(ThankYouName.MAX_LENGTH) },
                                placeholder = { Text(stringResource(R.string.thank_you_name_placeholder)) },
                                singleLine = true,
                                colors = OutlinedTextFieldDefaults.colors(focusedTextColor = colors.text, unfocusedTextColor = colors.text, focusedBorderColor = colors.accent),
                                modifier = Modifier.fillMaxWidth(),
                            )
                            error?.let { Text(stringResource(it), color = Color(0xFFB3261E), style = MaterialTheme.typography.bodySmall) }
                            OutlinedButton(
                                onClick = {
                                    val cleaned = ThankYouName.cleaned(name) ?: return@OutlinedButton
                                    error = null
                                    scope.launch {
                                        runCatching { supporters.setChoices(supporters.choices.showInGroups, true, cleaned) }
                                            .onSuccess { saved = true }
                                            .onFailure { error = (it as? SupporterException)?.text ?: R.string.supporter_not_saved }
                                    }
                                },
                                enabled = ThankYouName.cleaned(name) != null,
                                border = BorderStroke(1.dp, colors.accent),
                            ) { Text(stringResource(R.string.add_my_name), color = colors.accent) }
                        }
                    }
                }
            }
            Spacer(Modifier.height(24.dp))
        }
    }
}

/** The Founders' Thank You list: the names Founders chose to show, earliest first. */
@Composable
private fun FoundersThankYouScreen(onDone: () -> Unit, modifier: Modifier) {
    val colors = LocalReaderColors.current
    val supporters = (LocalContext.current.applicationContext as VerselyApplication).supporters
    var names by remember { mutableStateOf<List<FounderName>?>(null) }
    var failed by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) {
        val list = supporters.thankYouList()
        if (list == null) failed = true else names = list
    }
    val monthYear = remember { DateTimeFormatter.ofPattern("MMM yyyy") }
    Column(modifier.fillMaxSize().background(colors.background).statusBarsPadding()) {
        Row(Modifier.padding(start = 20.dp, end = 8.dp, top = 16.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(
                stringResource(R.string.founders_thank_you),
                style = MaterialTheme.typography.headlineSmall.copy(fontFamily = FontFamily.Serif, fontWeight = FontWeight.SemiBold),
                color = colors.text,
                modifier = Modifier.weight(1f).semantics { heading() },
            )
            TextButton(onClick = onDone) { Text(stringResource(R.string.done), color = colors.accent, fontWeight = FontWeight.SemiBold) }
        }
        Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 12.dp).navigationBarsPadding()) {
            Group {
                val shown = names
                when {
                    shown != null && shown.isNotEmpty() -> shown.forEachIndexed { index, founder ->
                        if (index > 0) Divider_()
                        Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                            SupporterSeal(SupporterLevel.FOUNDER, 22.dp)
                            Spacer(Modifier.size(10.dp))
                            Text(founder.name, style = MaterialTheme.typography.bodyLarge, color = colors.text, modifier = Modifier.weight(1f))
                            founder.since?.let {
                                Text(it.atZone(ZoneId.systemDefault()).format(monthYear), style = MaterialTheme.typography.bodySmall, color = colors.secondaryText)
                            }
                        }
                    }
                    shown != null -> Text(stringResource(R.string.thank_you_list_empty), color = colors.secondaryText, modifier = Modifier.padding(16.dp))
                    failed -> Text(stringResource(R.string.thank_you_list_failed), color = colors.secondaryText, modifier = Modifier.padding(16.dp))
                    else -> Box(Modifier.fillMaxWidth().padding(16.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = colors.accent) }
                }
            }
            Footer(stringResource(R.string.thank_you_list_footer))
        }
    }
}

/** Leather Bound is the Founder's pass's own: everyone else's pick shows Paper, keeping the choice. */
fun ReaderTheme.forFounder(founder: Boolean): ReaderTheme = if (isFoundersOnly && !founder) ReaderTheme.PAPER else this

private tailrec fun Context.findActivity(): Activity? = when (this) {
    is Activity -> this
    is ContextWrapper -> baseContext.findActivity()
    else -> null
}
