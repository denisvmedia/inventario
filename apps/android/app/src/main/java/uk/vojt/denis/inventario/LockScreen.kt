package uk.vojt.denis.inventario

import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.key.*
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleResumeEffect
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * Asks for the PIN. It is an activity of its own so that it covers the sheets and dialogs that were open,
 * and so that they, and the files the owner was choosing, are still there afterwards.
 */
class LockActivity : ComponentActivity() {
    private val lock get() = (application as InventarioApplication).lock

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        drawBehindSystemBars()
        val edition = (application as InventarioApplication).edition
        setContent {
            InventarioTheme {
                BackHandler { moveTaskToBack(true) }
                LockScreen(lock, edition, this)
                LaunchedEffect(lock.locked) { if (!lock.locked) leave() }
            }
        }
    }

    private fun leave() {
        finish()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
            overrideActivityTransition(OVERRIDE_TRANSITION_CLOSE, 0, android.R.anim.fade_out)
        else @Suppress("DEPRECATION") overridePendingTransition(0, android.R.anim.fade_out)
    }
}

@Composable
private fun LockScreen(lock: AppLock, edition: Edition, activity: ComponentActivity) {
    val state = lock.state
    var note by remember { mutableStateOf<String?>(null) }
    var forgotten by rememberSaveable { mutableStateOf(false) }
    var asking by remember { mutableStateOf<CancellationSignal?>(null) }
    val context = LocalContext.current
    val mutation = rememberMutation()
    val wrong = stringResource(R.string.lock_wrong)
    val changed = stringResource(R.string.lock_fingerprints_changed)
    val wait = rememberWait(lock)
    fun ask() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P || lock.state?.fingerprint != true || asking != null) return
        val cipher = runCatching { Fingerprint.cipher() }.getOrElse { return }
        if (cipher == null) {
            lock.change(fingerprint = false)
            note = changed
            return
        }
        val cancel = CancellationSignal().also { asking = it }
        Fingerprint.ask(activity, cipher, cancel, { asking = null; lock.unlock() }) { reason -> asking = null; if (reason != null) note = reason }
    }
    LifecycleResumeEffect(Unit) {
        ask()
        onPauseOrDispose { }
    }
        Surface(Modifier.fillMaxSize()) {
        PinEntry(
            stringResource(R.string.lock_enter), null, wait ?: note, state?.digits, wait == null, Modifier.safeDrawingPadding(),
            fingerprint = if (state?.fingerprint == true) ::ask else null, brand = true,
            footer = { TextButton({ mutation.reset(); forgotten = true }) { Text(stringResource(R.string.lock_forgot)) } },
        ) { pin ->
            if (lock.check(pin)) { asking?.cancel(); lock.unlock(); true } else { note = wrong; false }
        }
    }
    if (forgotten) ConfirmInventoryAction(R.string.lock_forgot_action, stringResource(R.string.lock_forgot_text) + unsentText(context.uploads), mutation.busy, mutation.failure,
        close = { forgotten = false }) {
        mutation.run({ lock.remove() }) { edition.signOut() }
    }
}

/** The text about too many attempts, or null when the next one is accepted. */
@Composable
private fun rememberWait(lock: AppLock): String? {
    var wait by remember { mutableLongStateOf(lock.wait()) }
    LaunchedEffect(lock.state?.until) {
        while (lock.wait() > 0) { wait = lock.wait(); delay(250) }
        wait = 0
    }
    val seconds = (wait + 999) / 1000
    return if (wait > 0) stringResource(R.string.lock_wait, "%d:%02d".format(seconds / 60, seconds % 60)) else null
}

/** Dots and a number pad. With [length] the PIN is checked at the last digit, without it the owner confirms it. */
@Composable
internal fun PinEntry(
    title: String, hint: String?, message: String?, length: Int?, enabled: Boolean, modifier: Modifier = Modifier,
    fingerprint: (() -> Unit)? = null, brand: Boolean = false, footer: @Composable () -> Unit = {}, enter: (String) -> Boolean,
) {
    var pin by remember(title) { mutableStateOf("") }
    val shake = remember { Animatable(0f) }
    val haptics = LocalHapticFeedback.current
    val scope = rememberCoroutineScope()
    val focus = remember { FocusRequester() }
    LaunchedEffect(Unit) { runCatching { focus.requestFocus() } }
    fun submit() {
        val right = enter(pin)
        pin = ""
        haptics.performHapticFeedback(if (right) HapticFeedbackType.Confirm else HapticFeedbackType.Reject)
        if (!right) scope.launch { listOf(18f, -14f, 9f, -5f, 0f).forEach { shake.animateTo(it, tween(55)) } }
    }
    fun type(digit: Char) {
        if (!enabled || pin.length >= (length ?: AppLock.LONGEST)) return
        haptics.performHapticFeedback(HapticFeedbackType.VirtualKey)
        pin += digit
        if (pin.length == length) submit()
    }
    fun erase() { pin = pin.dropLast(1) }
    val finish: @Composable () -> Unit = {
        if (length == null) Button(::submit, Modifier.width(256.dp), enabled = pin.length >= AppLock.SHORTEST) {
            Text(stringResource(R.string.lock_continue))
        }
        footer()
    }
    val head: @Composable () -> Unit = {
        Column(Modifier.widthIn(max = 340.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
            if (brand) GlyphTile(Glyph.Lock, 56.dp, 28.dp)
            Text(title, Modifier.semantics { heading() }, style = MaterialTheme.typography.headlineSmall, textAlign = TextAlign.Center)
            if (hint != null) Text(hint, color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center)
            val typed = pluralStringResource(R.plurals.lock_typed, pin.length, pin.length)
            Row(Modifier.padding(top = 8.dp).offset { IntOffset(shake.value.dp.roundToPx(), 0) }.clearAndSetSemantics {
                contentDescription = typed
                liveRegion = LiveRegionMode.Polite
            }, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                // A new PIN shows a place for every digit it can have. The small ones may stay empty.
                repeat(length ?: AppLock.LONGEST) { index ->
                    val color = MaterialTheme.colorScheme.primary
                    val needed = length != null || index < maxOf(pin.length, AppLock.SHORTEST)
                    Box(Modifier.align(Alignment.CenterVertically).size(if (needed) 14.dp else 8.dp).clip(CircleShape).then(if (index < pin.length) Modifier.background(color)
                        else Modifier.border(2.dp, MaterialTheme.colorScheme.outline, CircleShape)))
                }
            }
            Text(message.orEmpty(), Modifier.heightIn(min = 40.dp).semantics { liveRegion = LiveRegionMode.Assertive },
                color = MaterialTheme.colorScheme.error, textAlign = TextAlign.Center, style = MaterialTheme.typography.bodyMedium)
        }
    }
    val pad: @Composable (Dp) -> Unit = { size ->
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
            listOf("123", "456", "789").forEach { row ->
                Row(horizontalArrangement = Arrangement.spacedBy(20.dp)) { row.forEach { digit -> DigitKey(digit, size, enabled) { type(digit) } } }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(20.dp)) {
                Box(Modifier.size(size), contentAlignment = Alignment.Center) {
                    if (fingerprint != null) IconButton(fingerprint, Modifier.fillMaxSize()) {
                        GlyphIcon(Glyph.Fingerprint, Modifier.size(32.dp), stringResource(R.string.lock_fingerprint), MaterialTheme.colorScheme.primary)
                    }
                }
                DigitKey('0', size, enabled) { type('0') }
                Box(Modifier.size(size), contentAlignment = Alignment.Center) {
                    if (pin.isNotEmpty()) IconButton(::erase, Modifier.fillMaxSize()) {
                        GlyphIcon(Glyph.Backspace, Modifier.size(28.dp), stringResource(R.string.lock_erase))
                    }
                }
            }
        }
    }
    BoxWithConstraints(modifier.fillMaxSize().focusRequester(focus).onKeyEvent { event ->
        if (event.type != KeyEventType.KeyDown) return@onKeyEvent false
        val typed = event.utf16CodePoint.toChar()
        when {
            typed in '0'..'9' -> type(typed)
            event.key == Key.Backspace -> erase()
            event.key == Key.Enter && length == null && pin.length >= AppLock.SHORTEST -> submit()
            else -> return@onKeyEvent false
        }
        true
    }.focusable(), contentAlignment = Alignment.Center) {
        // On a low screen the keys stand beside the title and shrink until all four rows fit.
        val key = ((maxHeight - 52.dp) / 4).coerceIn(48.dp, 72.dp)
        if (maxHeight < 560.dp && maxWidth > maxHeight) Row(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 24.dp, vertical = 8.dp),
            horizontalArrangement = Arrangement.SpaceEvenly, verticalAlignment = Alignment.CenterVertically) {
            Column(horizontalAlignment = Alignment.CenterHorizontally) { head(); finish() }
            pad(key)
        } else Column(Modifier.verticalScroll(rememberScrollState()).padding(24.dp), horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(12.dp)) { head(); pad(72.dp); finish() }
    }
}

@Composable
private fun DigitKey(digit: Char, size: Dp, enabled: Boolean, press: () -> Unit) = FilledTonalButton(
    press, Modifier.size(size), enabled = enabled, shape = CircleShape, contentPadding = PaddingValues(0.dp),
    colors = ButtonDefaults.filledTonalButtonColors(containerColor = MaterialTheme.colorScheme.surfaceContainerHigh,
        contentColor = MaterialTheme.colorScheme.onSurface),
) { Text(digit.toString(), style = MaterialTheme.typography.headlineMedium) }

private enum class PinStep(val title: Int) { None(0), Prove(R.string.lock_enter), Choose(R.string.lock_new), Repeat(R.string.lock_repeat) }

/** Turns the lock on and off. An open app is not enough to get here: whoever holds the phone needs the present PIN. */
@Composable
internal fun AppLockScreen(lock: AppLock, message: SnackbarHostState, back: () -> Unit) {
    val context = LocalContext.current
    val resources = LocalResources.current
    val scope = rememberCoroutineScope()
    val first = remember { if (lock.enabled) PinStep.Prove else PinStep.None }
    var step by remember { mutableStateOf(first) }
    var chosen by remember { mutableStateOf("") }
    var note by remember { mutableStateOf<String?>(null) }
    var picking by rememberSaveable { mutableStateOf(false) }
    var enrolling by rememberSaveable { mutableStateOf(false) }
    val state = lock.state
    val wait = rememberWait(lock).takeIf { step == PinStep.Prove }
    fun go(next: PinStep) { note = null; step = next }
    fun tell(text: Int) { scope.launch { message.showSnackbar(resources.getString(text)) } }
    val leave = { if (step == PinStep.None || step == PinStep.Prove) back() else go(PinStep.None) }
    BackHandler(step == PinStep.Choose || step == PinStep.Repeat) { go(PinStep.None) }
    AppScreen({ ScreenTitle(stringResource(R.string.app_lock)) }, back = leave) { padding ->
        if (step != PinStep.None) {
            PinEntry(stringResource(step.title), if (step == PinStep.Choose) stringResource(R.string.lock_new_hint) else null, wait ?: note,
                when (step) { PinStep.Prove -> state?.digits; PinStep.Repeat -> chosen.length; else -> null }, wait == null, Modifier.padding(padding)) { pin ->
                when (step) {
                    PinStep.Prove -> lock.check(pin).also { right ->
                        if (right) go(PinStep.None) else note = resources.getString(R.string.lock_wrong)
                    }
                    PinStep.Choose -> (!AppLock.isEasy(pin)).also { good ->
                        if (good) { chosen = pin; go(PinStep.Repeat) } else note = resources.getString(R.string.lock_easy)
                    }
                    else -> (pin == chosen).also { same ->
                        if (same) { lock.choose(pin); go(PinStep.None); tell(R.string.lock_is_on) }
                        else { go(PinStep.Choose); note = resources.getString(R.string.lock_differs) }
                        chosen = ""
                    }
                }
            }
            return@AppScreen
        }
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(padding)) {
            Text(stringResource(R.string.lock_about), Modifier.padding(16.dp), color = MaterialTheme.colorScheme.onSurfaceVariant)
            if (state == null) {
                Button({ go(PinStep.Choose) }, Modifier.fillMaxWidth().padding(horizontal = 16.dp)) { Text(stringResource(R.string.lock_set)) }
                return@Column
            }
            SettingsRow(Glyph.Schedule, stringResource(R.string.lock_after), delayText(state.minutes)) { picking = true }
            val biometric = remember {
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.P && listOf(PackageManager.FEATURE_FINGERPRINT, "android.hardware.biometrics.face")
                    .any(context.packageManager::hasSystemFeature)
            }
            if (biometric) ToggleRow(Glyph.Fingerprint, R.string.lock_fingerprint, R.string.lock_fingerprint_hint, state.fingerprint) { on ->
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    if (on && !Fingerprint.prepare()) enrolling = true else lock.change(fingerprint = on)
                }
            }
            SettingsRow(Glyph.Key, stringResource(R.string.lock_change)) { go(PinStep.Choose) }
            SheetAction(Glyph.Unlock, stringResource(R.string.lock_off), danger = true, edge = 16.dp) { lock.remove(); tell(R.string.lock_is_off) }
        }
    }
    if (picking && state != null) ChoiceSheet(stringResource(R.string.lock_after), listOf(0, 1, 5, 15).map { Choice(it.toString(), delayText(it)) },
        state.minutes.toString(), { picking = false }) { lock.change(minutes = it.toInt()); picking = false }
    if (enrolling) AlertDialog({ enrolling = false }, {
        TextButton({ enrolling = false; runCatching { context.startActivity(Intent(Settings.ACTION_SECURITY_SETTINGS)) } }) {
            Text(stringResource(R.string.lock_open_settings))
        }
    }, dismissButton = { TextButton({ enrolling = false }) { Text(stringResource(R.string.cancel)) } },
        icon = { GlyphIcon(Glyph.Fingerprint) }, title = { Text(stringResource(R.string.lock_no_fingerprint)) },
        text = { Text(stringResource(R.string.lock_no_fingerprint_text)) })
}

@Composable
private fun delayText(minutes: Int): String =
    if (minutes == 0) stringResource(R.string.lock_at_once) else pluralStringResource(R.plurals.minutes, minutes, minutes)

/** One line for the list of settings. */
@Composable
internal fun lockSummary(state: LockState?): String = stringResource(when {
    state == null -> R.string.lock_summary_off
    state.fingerprint -> R.string.lock_summary_both
    else -> R.string.lock_summary_pin
})
