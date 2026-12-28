package uk.vojt.denis.inventario

import androidx.compose.ui.text.input.ImeAction
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.contentType
import androidx.compose.ui.autofill.ContentType
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.interaction.InteractionSource
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyHorizontalGrid
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.saveable.mapSaver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

/**
 * [Input.Code] is a short name for machines: small letters without spaces. [Input.Decimal] can be below zero, [Input.Money] cannot.
 * [Input.NewPassword] is one that the person chooses here, and [Input.OneTime] is a code of the two-step sign-in.
 */
internal enum class Input {
    Text, Notes, Code, Email, Url, Number, Decimal, Money, Currency, Password, NewPassword, OneTime, Date, Choice, Options, Switch, Icon
}

/**
 * One line of a form. Every value is a string; [Input.Options] keeps the chosen keys one per line. [check] gives the text under a wrong
 * value, and [details] what that text and the [hint] name. [sample] is a value that fits, for a line whose [check] wants a form of its own.
 * [refused] has the answers of the server that are about this line. Their text stands under it. [limit] does not cut a password: nobody
 * would notice.
 */
internal class FormLine(
    val key: String, val label: Int, val input: Input = Input.Text, val required: Boolean = false, val limit: Int = 200,
    val choices: List<Choice> = emptyList(), val hint: Int? = null, val glyph: Glyph = Glyph.List, val title: String? = null,
    val details: List<Any> = emptyList(), val sample: String? = null, val refused: Set<Failure> = emptySet(),
    val check: (String) -> Int? = { null }, val keepSpaces: Boolean = false,
    val before: (@Composable (Boolean) -> Unit)? = null, val checkBlank: Boolean = false,
    val shown: (Map<String, String>) -> Boolean = { true },
) {
    fun submitted(value: String): String =
        if (keepSpaces || input == Input.Password || input == Input.NewPassword) value else value.trim()
}

private const val SHORTEST_PASSWORD = 8
private const val LONGEST_PASSWORD = 256

/** What is wrong with a new password before it is sent. Which passwords are too easy only the server knows. */
internal fun newPasswordProblem(password: String): Failure? = when (password.codePointCount(0, password.length)) {
    0 -> null
    in 1..<SHORTEST_PASSWORD -> Failure.PasswordShort
    in SHORTEST_PASSWORD..LONGEST_PASSWORD -> null
    else -> Failure.PasswordLong
}

internal fun newPasswordLine(key: String, label: Int) = FormLine(key, label, Input.NewPassword, required = true, hint = R.string.password_rules,
    refused = setOf(Failure.PasswordShort, Failure.PasswordLong, Failure.PasswordCommon, Failure.PasswordPersonal, Failure.PasswordPattern),
    check = { newPasswordProblem(it)?.message() })

private val secrets = setOf(Input.Password, Input.NewPassword, Input.OneTime)

/** Keeps the values of a form when the system ends the app, but not the passwords and codes. The system writes the state to the disk. */
private fun valuesSaver(lines: List<FormLine>): Saver<Map<String, String>, Any> {
    val secret = lines.filter { it.input in secrets }.map(FormLine::key).toSet()
    return mapSaver({ it - secret }, { saved -> saved.mapValues { it.value as String } })
}

private val brokenEscape = Regex("%(?![0-9A-Fa-f]{2})")
private val unsafeUser = Regex("[^-A-Za-z0-9._:~!$&'()*+,;=%@]")
private val unsafeHost = Regex("[\\\\ ^`{|}]|%[0-7]")

/**
 * Whether the server takes this as a web address. OkHttp repairs an address such as "https:/shop.example" while it reads it, and the server
 * does not. So its parts have to fit as they are written.
 */
internal fun String.isWebAddress(): Boolean {
    val text = trim()
    val address = text.substringBefore('#')
    val place = address.substringAfter("://", "").substringBefore('?')
    val server = place.substringBefore('/')
    return text.toHttpUrlOrNull() != null && address.substringBefore("://").lowercase() in setOf("http", "https") &&
        server.isNotEmpty() && unsafeUser !in server.substringBeforeLast('@', "") && unsafeHost !in server.substringAfterLast('@') &&
        text.none { it < ' ' || it == '\u007f' } &&
        brokenEscape !in place && brokenEscape !in text.substringAfter('#', "")
}
internal fun String.isEmailAddress() = trim().let { '@' in it.drop(1).dropLast(1) && ' ' !in it }

/** The text under a line whose value does not fit, or null. */
internal fun FormLine.problem(value: String): Int? = when {
    value.isBlank() -> if (checkBlank) check(value) else null
    input == Input.Url && !value.isWebAddress() -> R.string.web_address_error
    input == Input.Email && !value.isEmailAddress() -> R.string.email_error
    input == Input.Money && !value.isAmount() -> R.string.amount_error
    input == Input.Decimal && value.asAmount().toBigDecimalOrNull() == null -> R.string.amount_error
    input == Input.Number && (value.toIntOrNull() ?: 0) < 1 -> R.string.amount_error
    input == Input.Currency && value.length != 3 -> R.string.currency_error
    else -> check(value)
}

/** Whether every line that needs a value has one. */
internal fun formIsFilled(lines: List<FormLine>, values: Map<String, String>) =
    lines.none { it.required && it.shown(values) && values[it.key].isNullOrBlank() }

/** The first line whose value does not fit. */
internal fun wrongLine(lines: List<FormLine>, values: Map<String, String>): FormLine? =
    lines.firstOrNull { it.shown(values) && it.problem(values[it.key].orEmpty()) != null }

/** Values of the kinds that people type. A part of one of them finishes a text of its kind. */
private val samples = listOf("111", "AAA", "a@a", "https://a")

/** Whether typing on can still make this text [valid]: "1 2" can become "1 200", and "1200 5" cannot become a number. */
internal fun String.canBecome(sample: String? = null, valid: (String) -> Boolean): Boolean =
    (samples + listOfNotNull(sample)).any { whole -> whole.indices.any { valid(this + whole.substring(it)) } }

internal fun FormLine.canBecomeValid(value: String): Boolean = value.canBecome(sample) { problem(it) == null }

/** The field that a form asks for after a tap on Save. A new object asks again. */
internal class Asked(val field: String)
internal val LocalAsked = compositionLocalOf<Asked?> { null }

/** Puts the cursor in this field and scrolls to it when the form asks for it. */
@Composable
internal fun Modifier.focusWhenAsked(field: String, asked: Asked? = LocalAsked.current): Modifier {
    val focus = remember { FocusRequester() }
    val view = remember { BringIntoViewRequester() }
    LaunchedEffect(asked) {
        if (asked?.field != field) return@LaunchedEffect
        withFrameNanos { }
        focus.requestFocus()
        // A field that has the focus already does not scroll by itself.
        view.bringIntoView()
    }
    return bringIntoViewRequester(view).focusRequester(focus)
}

/**
 * The [problem] of a text field once it is time to show it. While the person is in the field, a text that typing on can still make valid
 * is not wrong yet. The problem shows when they leave the field or tap Save, and then stays until the text is valid.
 */
@Composable
internal fun <T : Any> shownProblem(
    problem: T?, field: InteractionSource, asked: Asked? = LocalAsked.current, canBecomeValid: () -> Boolean,
): T? {
    val focused by field.collectIsFocusedAsState()
    var shown by remember(asked) { mutableStateOf(asked != null) }
    val show = problem != null && (shown || !focused || !canBecomeValid())
    SideEffect { shown = show }
    return problem.takeIf { show }
}

/** The lines of a form. The form can ask for one of them with [asked]. A [failure] that is about a line stands under it. */
@Composable
internal fun FormLines(
    lines: List<FormLine>, values: Map<String, String>, enabled: Boolean, asked: Asked?, failure: Failure? = null,
    change: (Map<String, String>) -> Unit,
) = CompositionLocalProvider(LocalAsked provides asked) {
    var picking by rememberSaveable { mutableStateOf("") }
    lines.filter { it.shown(values) }.forEach { line ->
        line.before?.invoke(enabled)
        val value = values[line.key].orEmpty()
        fun set(next: String) = change(values + (line.key to next))
        val name = line.title ?: stringResource(line.label)
        // The text about a code on the page for signing in speaks of that page.
        val refusal = failure?.takeIf { it in line.refused }?.let { if (it == Failure.WrongCode) R.string.error_code_refused else it.message() }
        when (line.input) {
            Input.Date -> DateField(value, line.label, enabled, required = line.required, name = line.title) { set(it) }
            Input.Choice -> PickField(line.choices.firstOrNull { it.key == value }?.label.orEmpty(), name,
                line.choices.firstOrNull { it.key == value }?.glyph ?: line.glyph, enabled, Modifier.fillMaxWidth().focusWhenAsked(line.key),
                problem = refusal?.let { stringResource(it) }) { picking = line.key }
            Input.Icon -> IconPicker(line.choices.map(Choice::key), value, enabled, ::set)
            Input.Options -> OptionChips(line, name, value, enabled, ::set)
            Input.Switch -> Row(
                Modifier.fillMaxWidth().heightIn(min = 56.dp)
                    .toggleable(value == "true", enabled, Role.Switch) { set(it.toString()) },
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp),
            ) {
                Column(Modifier.weight(1f)) {
                    Text(name, style = MaterialTheme.typography.bodyLarge)
                    if (line.hint != null) Text(stringResource(line.hint), style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                Switch(value == "true", null, enabled = enabled)
            }
            Input.Password, Input.NewPassword -> {
                val field = remember { MutableInteractionSource() }
                val problem = shownProblem(line.problem(value), field) { line.canBecomeValid(value) } ?: refusal
                PasswordField(value, ::set, name, Modifier.focusWhenAsked(line.key), enabled = enabled, new = line.input == Input.NewPassword,
                    isError = problem != null, support = (problem ?: line.hint)?.let { stringResource(it) }, field = field)
            }
            else -> {
                val field = remember { MutableInteractionSource() }
                val problem = shownProblem(line.problem(value), field) { line.canBecomeValid(value) } ?: refusal
                val support = problem ?: line.hint
                OutlinedTextField(
                    value, { typed ->
                        set(when (line.input) {
                            Input.Number -> typed.filter(Char::isDigit).take(5)
                            Input.Currency -> typed.filter(Char::isLetter).uppercase().take(3)
                            Input.Money -> typed.take(20)
                            Input.Code -> typed.lowercase().filterNot(Char::isWhitespace).takeRunes(line.limit)
                            else -> typed.takeRunes(line.limit)
                        })
                    },
                    Modifier.fillMaxWidth().focusWhenAsked(line.key)
                        .semantics { if (line.input == Input.OneTime) contentType = ContentType.SmsOtpCode },
                    enabled = enabled, label = { Text(name) },
                    singleLine = line.input != Input.Notes, minLines = if (line.input == Input.Notes) 3 else 1,
                    isError = problem != null, supportingText = support?.let { { Text(stringResource(it, *line.details.toTypedArray())) } },
                    interactionSource = field, shape = MaterialTheme.shapes.medium,
                    keyboardOptions = KeyboardOptions(
                        capitalization = if (line.input in setOf(Input.Text, Input.Notes) && line.sample == null) KeyboardCapitalization.Sentences
                        else KeyboardCapitalization.None,
                        keyboardType = when (line.input) {
                            Input.Email -> KeyboardType.Email
                            Input.Url -> KeyboardType.Uri
                            Input.Number -> KeyboardType.Number
                            // The letters of a backup code are not for the dictionary of the keyboard.
                            Input.OneTime -> KeyboardType.Password
                            Input.Decimal, Input.Money -> KeyboardType.Decimal
                            else -> KeyboardType.Text
                        },
                    ),
                )
            }
        }
        if (picking == line.key) ChoiceSheet(name, line.choices, value, { picking = "" }) { set(it); picking = "" }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun OptionChips(line: FormLine, name: String, value: String, enabled: Boolean, set: (String) -> Unit) {
    val chosen = value.lines().filter(String::isNotEmpty)
    Column {
        Text(name, style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.onSurfaceVariant)
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            line.choices.forEach { choice ->
                val on = choice.key in chosen
                FilterChip(on, { set((if (on) chosen - choice.key else chosen + choice.key).joinToString("\n")) },
                    { Text(choice.label) }, enabled = enabled,
                    leadingIcon = if (on) { { GlyphIcon(Glyph.Check, Modifier.size(18.dp)) } } else null)
            }
        }
    }
}

/** The small pictures that mark a place or an inventory. A second tap on the chosen one takes it off. */
@Composable
internal fun IconPicker(icons: List<String>, value: String, enabled: Boolean, change: (String) -> Unit) {
    // Another app may have set a picture that is not on the list.
    val shown = remember(icons) { if (value.isBlank() || value in icons) icons else listOf(value) + icons }
    val grid = rememberLazyGridState((shown.indexOf(value) - 4).coerceAtLeast(0))
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(stringResource(R.string.icon), style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.onSurfaceVariant)
        LazyHorizontalGrid(GridCells.Fixed(2), Modifier.fillMaxWidth().height(104.dp), grid,
            horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            items(shown.size, key = { shown[it] }) { index ->
                val icon = shown[index]
                val on = icon == value
                Surface(checked = on, { change(if (on) "" else icon) }, Modifier.size(48.dp), enabled, MaterialTheme.shapes.medium,
                    if (on) MaterialTheme.colorScheme.primaryContainer else MaterialTheme.colorScheme.surfaceContainerHigh,
                    border = if (on) BorderStroke(2.dp, MaterialTheme.colorScheme.primary) else null) {
                    Box(contentAlignment = Alignment.Center) { Text(icon, style = MaterialTheme.typography.titleLarge) }
                }
            }
        }
    }
}

internal val placeIcons = listOf("🏠", "🏡", "🏢", "🏗️", "🏚️", "🚗", "🌿", "🌊", "⛺", "🏕️", "🔑", "📦")
internal val areaIcons = listOf("🍳", "🛋️", "💼", "🧺", "🪣", "🛏️", "🚿", "🎮", "📚", "🔧", "🪴", "🍷", "🎨", "🏋️", "🧹", "📦", "🚗", "🌿", "🔑", "⚡")

/** The server accepts only these for an inventory (`go/models/group_icons.go`). */
internal val groupIcons = listOf(
    "🏠", "🏡", "🏘️", "🏰", "🛏️", "🛋️", "🏢", "🏛️", "💼", "💻", "🖨️", "📇", "📦", "🗄️", "🗃️", "🗂️", "📁", "🧰", "🌳", "🌲", "🌵", "🌷", "🍀",
    "⛰️", "🚗", "🚚", "🚲", "✈️", "🧳", "⛵", "🎨", "🎸", "🎮", "📚", "📷", "⚽", "🎲", "🧩", "⭐", "💎", "🔥", "⚙️", "🛠️", "🎯", "🏷️",
)

/** A form in a sheet. It stays open, with the reason, when the server refuses the values. */
@Composable
internal fun FormSheet(
    title: String, lines: List<FormLine>, initial: Map<String, String>, mutation: Mutation, close: () -> Unit,
    action: Int = R.string.save, intro: String? = null, remove: (() -> Unit)? = null, removeLabel: Int = R.string.delete, danger: Boolean = false,
    save: (Map<String, String>) -> Unit,
) {
    var values by rememberSaveable(stateSaver = valuesSaver(lines)) { mutableStateOf(initial) }
    var asked by remember { mutableStateOf<Asked?>(null) }
    val refused = lines.firstOrNull { it.shown(values) && it.refused.any { failure -> failure == mutation.failure } }
    // The line can also appear because of the refusal.
    LaunchedEffect(mutation.failure, refused?.key) { if (refused != null) asked = Asked(refused.key) }
    AppSheet(close, title, mutation.busy) {
        SheetForm(mutation.failure.takeIf { refused == null }, actions = {
            if (remove != null) OutlinedButton(remove, enabled = !mutation.busy,
                colors = ButtonDefaults.outlinedButtonColors(contentColor = MaterialTheme.colorScheme.error)) {
                Text(stringResource(removeLabel))
            }
            Button({
                val wrong = wrongLine(lines, values)
                if (wrong != null) asked = Asked(wrong.key) else save(values.mapValues { (key, value) ->
                    lines.firstOrNull { it.key == key }?.submitted(value) ?: value.trim()
                })
            }, Modifier.weight(1f),
                enabled = !mutation.busy && formIsFilled(lines, values), colors = if (danger) ButtonDefaults.buttonColors(
                    MaterialTheme.colorScheme.error, MaterialTheme.colorScheme.onError) else ButtonDefaults.buttonColors()) {
                Text(stringResource(if (mutation.busy) R.string.saving else action))
            }
        }) {
            if (intro != null) Text(intro, color = MaterialTheme.colorScheme.onSurfaceVariant)
            FormLines(lines, values, !mutation.busy, asked, mutation.failure) { values = it; mutation.reset() }
        }
    }
}

/** A list row that opens something. */
@Composable
internal fun LinkRow(glyph: Glyph, title: String, description: String? = null, open: () -> Unit) =
    SettingsRow(glyph, title, description, open)

/** A password with a button to see it. [new] is for one that is being chosen, so that a password manager can suggest it. */
@Composable
internal fun PasswordField(
    value: String, change: (String) -> Unit, label: String, modifier: Modifier = Modifier, enabled: Boolean = true, new: Boolean = false,
    isError: Boolean = false, support: String? = null, field: MutableInteractionSource? = null, done: (() -> Unit)? = null,
) {
    var shown by remember { mutableStateOf(false) }
    OutlinedTextField(
        value, change, modifier.fillMaxWidth().semantics { contentType = if (new) ContentType.NewPassword else ContentType.Password },
        enabled = enabled, label = { Text(label) }, singleLine = true, isError = isError, supportingText = support?.let { { Text(it) } },
        visualTransformation = if (shown) VisualTransformation.None else PasswordVisualTransformation(), shape = MaterialTheme.shapes.medium,
        trailingIcon = {
            IconButton({ shown = !shown }) {
                GlyphIcon(if (shown) Glyph.Hide else Glyph.Show, description = stringResource(if (shown) R.string.hide_password else R.string.show_password))
            }
        },
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password, imeAction = if (done == null) ImeAction.Default else ImeAction.Go),
        keyboardActions = KeyboardActions(onGo = { done?.invoke() }), interactionSource = field,
    )
}
