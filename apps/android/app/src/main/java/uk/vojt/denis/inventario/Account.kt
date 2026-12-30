package uk.vojt.denis.inventario

import android.app.Activity
import android.content.ClipData
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.annotation.StringRes
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.ClipEntry
import androidx.compose.ui.platform.LocalClipboard
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.core.net.toUri
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import com.google.zxing.BarcodeFormat
import com.google.zxing.EncodeHintType
import com.google.zxing.qrcode.QRCodeWriter
import java.io.File
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

/** The account as the profile endpoint gives it, with fields the session does not keep. */
@Composable
internal fun AccountScreen(
    api: InventoryApi, groups: List<Group>, message: SnackbarHostState, borrowed: Boolean, back: () -> Unit, open: (String) -> Unit,
) {
    val context = LocalContext.current
    val resources = LocalResources.current
    val scope = rememberCoroutineScope()
    val mutation = rememberMutation()
    val (me, failure, reload) = rememberLoaded { Record.of(api.call("auth", "me")) }
    val (mfa, _, reloadMfa) = rememberLoaded { api.call("auth", "mfa", "status") }
    // Null on a server without other ways to sign in.
    val (connected) = rememberLoaded {
        val accounts = api.connectedAccounts()
        accounts.linked.joinToString { it.first.label }.takeIf { it.isNotBlank() || accounts.free.isNotEmpty() }
    }
    var picture by LocalPortrait.current
    var step by rememberSaveable { mutableStateOf("") }
    LaunchedEffect(me) { if (me != null) attempt({}) { picture = loadPortrait(api) } }
    fun close() { step = ""; mutation.reset() }
    fun finish(text: Int) { close(); reload(); reloadMfa(); scope.launch { message.showSnackbar(resources.getString(text)) } }
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri != null) mutation.run({ finish(R.string.changes_saved) }) { sendAvatar(context, api, uri) }
    }
    AppScreen({ ScreenTitle(stringResource(R.string.account)) }, back = back) { padding ->
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(padding)) {
            FailureRow(failure, reload)
            if (me == null && failure == null) SkeletonRows(6)
            if (me != null) {
                Column(Modifier.fillMaxWidth().padding(vertical = 16.dp), horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Avatar(me.text("name").ifBlank { me.text("email") }, 96.dp, stringResource(R.string.profile_photo),
                        Modifier.clip(CircleShape).clickable { step = "photo" })
                    Text(me.text("name"), style = MaterialTheme.typography.headlineSmall)
                    Text(me.text("email"), color = MaterialTheme.colorScheme.onSurfaceVariant)
                    if (mutation.busy) LinearProgressIndicator()
                    if (step.isEmpty()) ErrorText(mutation.failure)
                }
                SettingsRow(Glyph.Edit, stringResource(R.string.edit_profile), stringResource(R.string.edit_profile_hint)) { step = "profile" }
                SettingsRow(Glyph.Lock, stringResource(R.string.change_password), null) { step = "password" }
                SettingsRow(Glyph.Shield, stringResource(R.string.two_step), mfa?.let { twoStepState(it) }) { open("two-step") }
                if (connected != null) SettingsRow(Glyph.Link, stringResource(R.string.connected_accounts),
                    connected.ifBlank { stringResource(R.string.connected_none) }) { open("connected") }
                SettingsRow(Glyph.Devices, stringResource(R.string.sessions), stringResource(R.string.sessions_hint)) { open("sessions") }
                SettingsRow(Glyph.History, stringResource(R.string.login_history), stringResource(R.string.login_history_hint)) { open("login-history") }
                // The server keeps both from an operator who is signed in as the user.
                if (!borrowed) {
                    SettingsRow(Glyph.Key, stringResource(R.string.api_tokens), stringResource(R.string.api_tokens_hint)) { open("api-tokens") }
                    SettingsRow(Glyph.Backup, stringResource(R.string.personal_export), stringResource(R.string.personal_export_hint)) { open("personal-export") }
                }
            }
        }
    }
    when (step) {
        "photo" -> AppSheet(::close, stringResource(R.string.profile_photo), busy = false) {
            SheetAction(Glyph.Photo, stringResource(R.string.choose_photo)) {
                step = ""
                picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
            }
            if (picture != null) SheetAction(Glyph.Delete, stringResource(R.string.remove_photo), danger = true) {
                step = ""
                mutation.run({ finish(R.string.deleted) }) { api.remove("auth", "me", "avatar") }
            }
        }
        // The step outlives the activity, and the profile is loaded again.
        "profile" -> if (me != null) FormSheet(stringResource(R.string.edit_profile), listOf(
            FormLine("name", R.string.your_name, required = true, limit = 100),
            FormLine("default_group_id", R.string.default_inventory, Input.Choice, glyph = Glyph.Box,
                choices = groups.map { Choice(it.id, it.name, Glyph.Box) }, shown = { groups.isNotEmpty() }),
        ), mapOf("name" to me.text("name"),
            "default_group_id" to groups.firstOrNull { it.id == me.text("default_group_id") }?.id.orEmpty()), mutation, ::close) { values ->
            mutation.run({ finish(R.string.changes_saved) }) { saveProfile(api, values) }
        }
        "password" -> if (me != null) PasswordSheet(api, me, mfa, mutation, reload, ::close) { finish(R.string.password_changed) }
    }
}

/** Sets a new password for the account in [me]. [mfa] is null while the app does not know whether two-step sign-in is on. */
@Composable
internal fun PasswordSheet(
    api: InventoryApi, me: Record, mfa: org.json.JSONObject?, mutation: Mutation, reload: () -> Unit, close: () -> Unit, done: () -> Unit,
) {
    val present = me.hasPassword
    FormSheet(stringResource(R.string.change_password), listOfNotNull(
        // An account that signs in with another service can have no password yet.
        FormLine("current_password", R.string.current_password, Input.Password, required = true, refused = setOf(Failure.WrongPassword))
            .takeIf { present },
        newPasswordLine("new_password", R.string.new_password),
    ), emptyMap(), mutation, close, R.string.change_password, stringResource(when (mfa?.text("state")) {
        null -> R.string.change_password_either_hint
        "active" -> R.string.change_password_code_hint
        else -> R.string.change_password_hint
    })) { values ->
        mutation.run(done) {
            try { changePassword(api, me.text("email"), values) } catch (error: AppError) {
                // The server wants the present password, which the account has got since the profile was loaded.
                if (!present && error.failure == Failure.InvalidFields) reload()
                throw error
            }
        }
    }
}

/** An account that signs in with another service can have no password. */
internal val Record.hasPassword get() = values.optBoolean("has_password", true)

/** Saves the profile. The server refuses to forget the inventory to open first, so a choice that was never made is left out. */
internal suspend fun saveProfile(api: InventoryApi, values: Map<String, String>) {
    api.call("auth", "me", method = "PUT",
        body = org.json.JSONObject(values.filter { (key, value) -> key != "default_group_id" || value.isNotBlank() }))
}

internal suspend fun changePassword(api: InventoryApi, email: String, values: Map<String, String>) =
    signingInAgain(api, email, values["new_password"].orEmpty()) {
        try {
            api.call("auth", "change-password", method = "POST", body = org.json.JSONObject(values))
        } catch (error: AppError) {
            // The server refuses a new password with 400, and only the current one with 422.
            throw if (error.status == 422) AppError(Failure.WrongPassword, error.status) else error
        }
    }

internal suspend fun turnTwoStepOff(api: InventoryApi, email: String, password: String, code: String) = signingInAgain(api, email, password) {
    api.call("auth", "mfa", "disable", method = "POST", body = obj("password" to password, secondStepField(code) to code))
}

/**
 * Does [work] that makes the server end every session of the account, and signs in again. Both go to their end when the screen goes away,
 * because it does so as soon as the server refuses the session before.
 */
private suspend fun signingInAgain(api: InventoryApi, email: String, password: String, work: suspend () -> Unit) = withContext(NonCancellable) {
    api.connection.inOneSignIn {
        work()
        // With a second step the session ends here, and the sign-in screen asks for the code.
        attempt({}) { api.connection.login(email, password) }
    }
}

internal const val SECOND_STEP = "second_step"

/** A line for a code from the authenticator app or a backup code. */
internal fun secondStepLine() = FormLine(SECOND_STEP, R.string.verification_code, Input.OneTime, required = true, hint = R.string.code_or_backup,
    refused = setOf(Failure.WrongCode))

/** The field of a request for [code]. Six digits are from an authenticator app, and the server ignores what stands between them. */
internal fun secondStepField(code: String): String {
    val typed = code.filter(Char::isLetterOrDigit)
    return if (typed.length == CODE_LENGTH && typed.all(Char::isDigit)) "totp_code" else "backup_code"
}

/** The profile photo of the signed-in user, or null while there is none. */
internal val LocalPortrait = compositionLocalOf<MutableState<Bitmap?>> { mutableStateOf(null) }

internal suspend fun loadPortrait(api: InventoryApi): Bitmap? {
    if (api.call("auth", "me").text("avatar_path").isBlank()) return null
    // parity-ops: GET /auth/me/avatar
    return api.connection.fetch("auth", "me", "avatar") { BitmapFactory.decodeStream(it.body.byteStream()) }
}

/** The photo of the signed-in user, or the initials of [name]. Of other people the server shows no photo. */
@Composable
internal fun Avatar(name: String, size: Dp, label: String, modifier: Modifier = Modifier, own: Boolean = true) {
    val colors = MaterialTheme.colorScheme
    val picture = LocalPortrait.current.value.takeIf { own }
    val initials = name.split(' ', '.', '@').filter(String::isNotBlank).take(2).joinToString("") { it.take(1).uppercase() }
    Box(modifier.size(size).clip(CircleShape).background(colors.primary), contentAlignment = Alignment.Center) {
        if (picture != null) Image(picture.asImageBitmap(), label, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
        else {
            val style = if (size > 64.dp) MaterialTheme.typography.headlineLarge else MaterialTheme.typography.labelLarge
            // The circle does not grow with the phone's text size.
            val letters = with(LocalDensity.current) { minOf(style.fontSize.toPx(), size.toPx() * 0.45f).toSp() }
            Text(initials, Modifier.clearAndSetSemantics { contentDescription = label }, color = colors.onPrimary, fontSize = letters,
                maxLines = 1, softWrap = false, style = style)
        }
    }
}

/** The server takes a small picture, so a photo from the camera is scaled down first. */
private suspend fun sendAvatar(context: Context, api: InventoryApi, uri: Uri) = withContext(Dispatchers.IO) {
    val source = File.createTempFile("avatar-", ".source", context.cacheDir)
    val ready = File.createTempFile("avatar-", ".jpg", context.cacheDir)
    try {
        val stream = context.contentResolver.openInputStream(uri) ?: throw AppError(Failure.Storage)
        stream.use { input -> source.outputStream().use { input.copyTo(it) } }
        val picture = decodePhoto(source, 512) ?: throw AppError(Failure.PhotoUnreadable)
        ready.outputStream().use { picture.compress(Bitmap.CompressFormat.JPEG, 88, it) }
        api.connection.send(ready, "avatar.jpg", "image/jpeg", "avatar", "auth", "me", "avatar")
    } finally {
        source.delete()
        ready.delete()
    }
}

@Composable
private fun twoStepState(status: org.json.JSONObject): String =
    if (status.text("state") == "active") status.optInt("backup_codes_remaining").let {
        pluralStringResource(R.plurals.two_step_on, it, it)
    } else stringResource(R.string.two_step_off)

/**
 * What the page of the two-step sign-in is in the middle of. The server shows the key and the backup codes once, so they and the request that
 * brings them stay when the system builds the screen again. They are secrets, so they are only in memory.
 */
internal class TwoStep : ViewModel() {
    val mutation = Mutation(viewModelScope)
    var setup by mutableStateOf<org.json.JSONObject?>(null)
    var code by mutableStateOf("")
    var codes by mutableStateOf(emptyList<String>())
    var step by mutableStateOf("")
    /** Whether the page asks if the codes are saved. */
    var leaving by mutableStateOf(false)
    /** Counts the changes on the server. */
    var changes by mutableIntStateOf(0)

    fun close() { step = ""; mutation.reset() }

    fun turnOn(api: InventoryApi) = mutation.run({ setup = null; code = ""; changes++ }) {
        codes = api.call("auth", "mfa", "verify", method = "POST", body = obj("code" to code)).strings("backup_codes")
    }

    fun renewCodes(api: InventoryApi, code: String) = mutation.run(::close) {
        codes = api.call("auth", "mfa", "regenerate-backup-codes", method = "POST", body = obj("code" to code)).strings("backup_codes")
    }
}

/** [hold] says whether the page has something that the person would lose with it. The rail of a wide screen goes away then. */
@Composable
internal fun TwoStepScreen(api: InventoryApi, email: String, message: SnackbarHostState, hold: (Boolean) -> Unit, back: () -> Unit) {
    val context = LocalContext.current
    val resources = LocalResources.current
    val scope = rememberCoroutineScope()
    val page = viewModel { TwoStep() }
    val mutation = page.mutation
    val (status, failure, reload) = rememberLoaded(page.changes) { api.call("auth", "mfa", "status") }
    val (me, meFailure, reloadMe) = rememberLoaded(page.changes) { Record.of(api.call("auth", "me")) }
    val codes = page.codes
    val on = status?.text("state") == "active"
    val turningOn = page.setup != null && mutation.busy
    fun saved() { page.leaving = false; page.codes = emptyList(); page.changes++ }
    fun leave() { if (codes.isNotEmpty()) page.leaving = true else if (!turningOn) back() }
    val holding = page.setup != null || codes.isNotEmpty()
    DisposableEffect(holding) { hold(holding); onDispose { hold(false) } }
    BackHandler(enabled = turningOn || codes.isNotEmpty(), onBack = ::leave)
    AppScreen({ ScreenTitle(stringResource(R.string.two_step)) }, back = ::leave) { padding ->
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(padding).padding(horizontal = 16.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp)) {
            FailureRow(failure ?: meFailure, { reload(); reloadMe() })
            val prepared = page.setup
            when {
                codes.isNotEmpty() -> {
                    Text(stringResource(R.string.backup_codes), style = MaterialTheme.typography.titleLarge)
                    Text(stringResource(R.string.backup_codes_hint), color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Surface(Modifier.fillMaxWidth(), shape = MaterialTheme.shapes.large, color = MaterialTheme.colorScheme.surfaceContainer) {
                        SelectionContainer {
                            Text(codes.joinToString("\n"), Modifier.padding(20.dp), fontFamily = FontFamily.Monospace,
                                style = MaterialTheme.typography.titleMedium)
                        }
                    }
                    FieldRow {
                        OutlinedButton({ shareText(context, codes.joinToString("\n")) }, Modifier.weight(1f)) { Text(stringResource(R.string.share)) }
                        Button(::saved, Modifier.weight(1f)) { Text(stringResource(R.string.codes_saved)) }
                    }
                }
                prepared != null -> {
                    val link = prepared.text("qr_code_url")
                    Text(stringResource(R.string.two_step_scan))
                    Button({
                        val intent = android.content.Intent(android.content.Intent.ACTION_VIEW, link.toUri())
                        try { context.startActivity(intent) } catch (_: android.content.ActivityNotFoundException) {
                            scope.launch { message.showSnackbar(resources.getString(R.string.no_authenticator)) }
                        }
                    }, Modifier.fillMaxWidth()) { Text(stringResource(R.string.open_authenticator)) }
                    QrPicture(link, Modifier.align(Alignment.CenterHorizontally).size(200.dp))
                    SecretRow(stringResource(R.string.setup_key), prepared.text("secret"), message)
                    val wrong = mutation.failure == Failure.WrongCode
                    OutlinedTextField(page.code, { page.code = it.filter(Char::isDigit).take(CODE_LENGTH); mutation.reset() }, Modifier.fillMaxWidth(),
                        singleLine = true, label = { Text(stringResource(R.string.verification_code)) }, shape = MaterialTheme.shapes.medium,
                        isError = wrong, supportingText = if (wrong) { { Text(stringResource(R.string.error_code_refused)) } } else null,
                        keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(
                            keyboardType = androidx.compose.ui.text.input.KeyboardType.NumberPassword))
                    ErrorText(mutation.failure.takeUnless { wrong })
                    if (mutation.busy) LinearProgressIndicator(Modifier.fillMaxWidth())
                    Button({ page.turnOn(api) }, Modifier.fillMaxWidth(), enabled = !mutation.busy && page.code.length == CODE_LENGTH) {
                        Text(stringResource(R.string.turn_on))
                    }
                }
                status != null -> {
                    Notice(if (on) Glyph.Check else Glyph.Lock, twoStepState(status))
                    Text(stringResource(R.string.two_step_intro), color = MaterialTheme.colorScheme.onSurfaceVariant)
                    if (page.step.isEmpty()) ErrorText(mutation.failure)
                    if (on) {
                        OutlinedButton({ page.step = "codes" }, Modifier.fillMaxWidth()) { Text(stringResource(R.string.new_backup_codes)) }
                        if (me?.hasPassword == false) {
                            Text(stringResource(R.string.turn_off_needs_password), color = MaterialTheme.colorScheme.onSurfaceVariant)
                            OutlinedButton({ page.step = "password" }, Modifier.fillMaxWidth()) { Text(stringResource(R.string.change_password)) }
                        } else OutlinedButton({ page.step = "off" }, Modifier.fillMaxWidth(), enabled = me != null || meFailure != null,
                            colors = ButtonDefaults.outlinedButtonColors(contentColor = MaterialTheme.colorScheme.error)) {
                            Text(stringResource(R.string.turn_off))
                        }
                    } else Button({
                        mutation.run({}) { page.setup = api.call("auth", "mfa", "setup", method = "POST") }
                    }, Modifier.fillMaxWidth(), enabled = !mutation.busy) { Text(stringResource(R.string.set_up)) }
                }
            }
        }
    }
    if (page.leaving) AlertDialog(
        onDismissRequest = { page.leaving = false },
        title = { Text(stringResource(R.string.leave_codes)) },
        text = { Text(stringResource(R.string.leave_codes_hint)) },
        confirmButton = { TextButton({ saved(); back() }) { Text(stringResource(R.string.codes_saved)) } },
        dismissButton = { TextButton({ page.leaving = false }) { Text(stringResource(R.string.cancel)) } },
    )
    when (page.step) {
        "codes" -> FormSheet(stringResource(R.string.new_backup_codes), listOf(
            FormLine("code", R.string.verification_code, Input.OneTime, required = true, refused = setOf(Failure.WrongCode))),
            emptyMap(), mutation, page::close, R.string.create, stringResource(R.string.new_backup_codes_hint)) { values ->
            page.renewCodes(api, values["code"].orEmpty())
        }
        "off" -> FormSheet(stringResource(R.string.turn_off), listOf(
            FormLine("password", R.string.password, Input.Password, required = true, refused = setOf(Failure.WrongPassword)), secondStepLine()),
            emptyMap(), mutation, page::close, R.string.turn_off, stringResource(R.string.turn_off_hint), danger = true) { values ->
            mutation.run({ page.close(); page.changes++ }) {
                turnTwoStepOff(api, email, values["password"].orEmpty(), values[SECOND_STEP].orEmpty())
            }
        }
        "password" -> if (me != null) PasswordSheet(api, me, status, mutation, reloadMe, page::close) {
            page.close()
            page.changes++
            scope.launch { message.showSnackbar(resources.getString(R.string.password_changed)) }
        }
    }
}

internal fun qrBitmap(text: String, margin: Int = 1): Bitmap {
    val cells = QRCodeWriter().encode(text, BarcodeFormat.QR_CODE, 0, 0, mapOf(EncodeHintType.MARGIN to margin))
    val pixels = IntArray(cells.width * cells.height) { index ->
        if (cells[index % cells.width, index / cells.width]) android.graphics.Color.BLACK else android.graphics.Color.WHITE
    }
    return Bitmap.createBitmap(pixels, cells.width, cells.height, Bitmap.Config.ARGB_8888)
}

@Composable
internal fun QrPicture(text: String, modifier: Modifier = Modifier) {
    val picture = remember(text) { qrBitmap(text).asImageBitmap() }
    Surface(modifier, shape = MaterialTheme.shapes.medium, color = Color.White) {
        Image(
            picture, stringResource(R.string.authenticator_qr), Modifier.fillMaxSize().padding(8.dp),
            filterQuality = FilterQuality.None,
        )
    }
}

/** A value to copy to another program. [copied] runs when it is in the clipboard. */
@Composable
internal fun SecretRow(label: String, value: String, message: SnackbarHostState, copied: () -> Unit = {}) {
    val resources = LocalResources.current
    val scope = rememberCoroutineScope()
    val clipboard = LocalClipboard.current
    Surface(Modifier.fillMaxWidth(), shape = MaterialTheme.shapes.medium, color = MaterialTheme.colorScheme.surfaceContainer) {
        Row(Modifier.padding(start = 16.dp, end = 4.dp, top = 8.dp, bottom = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(label, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                SelectionContainer { Text(value, fontFamily = FontFamily.Monospace) }
            }
            IconButton({
                scope.launch {
                    // The mark keeps the value out of the clipboard preview of the system.
                    val clip = ClipData.newPlainText(label, value)
                    clip.description.extras = android.os.PersistableBundle().apply { putBoolean("android.content.extra.IS_SENSITIVE", true) }
                    clipboard.setClipEntry(ClipEntry(clip))
                    copied()
                    message.showSnackbar(resources.getString(R.string.copied))
                }
            }) { GlyphIcon(Glyph.Copy, description = stringResource(R.string.copy)) }
        }
    }
}

/** "Chrome, Windows" from the text a browser or an app sends about itself. */
internal fun deviceName(agent: String): String {
    // Browsers on a phone have names of their own, and most also name Chrome or Safari, so those two come last.
    val program = listOf("Inventario" to "Inventario", "okhttp" to "Inventario Android", "Edg/" to "Edge", "EdgA/" to "Edge", "EdgiOS/" to "Edge",
        "OPR/" to "Opera", "Firefox/" to "Firefox", "FxiOS/" to "Firefox", "CriOS/" to "Chrome", "Chrome/" to "Chrome", "Safari/" to "Safari")
        .firstOrNull { it.first in agent }?.second
    val system = listOf("Android" to "Android", "iPhone" to "iPhone", "iPad" to "iPad", "Windows" to "Windows", "Mac OS X" to "macOS",
        "Linux" to "Linux").firstOrNull { it.first in agent }?.second
    return listOfNotNull(program, system.takeUnless { program?.contains(it.orEmpty()) == true }).joinToString(", ").ifBlank { agent.take(60) }
}

@Composable
internal fun SessionsScreen(api: InventoryApi, back: () -> Unit) {
    val mutation = rememberMutation()
    val (rows, failure, reload) = rememberLoaded { api.call("users", "me", "sessions").optJSONArray("sessions")?.objects().orEmpty().map(Record::of) }
    var ending by remember { mutableStateOf<Record?>(null) }
    var endingAll by rememberSaveable { mutableStateOf(false) }
    val current = rows?.firstOrNull { it.flag("is_current") }
    fun close() { ending = null; endingAll = false; mutation.reset() }
    AppScreen({ ScreenTitle(stringResource(R.string.sessions)) }, back = back) { padding ->
        LazyColumn(Modifier.fillMaxSize(), contentPadding = padding) {
            item {
                FailureRow(failure, reload)
                if (rows == null && failure == null) SkeletonRows(4)
                if (rows.orEmpty().size > 1 && current != null) TextButton({ endingAll = true }, Modifier.padding(horizontal = 8.dp),
                    colors = ButtonDefaults.textButtonColors(contentColor = MaterialTheme.colorScheme.error)) {
                    Text(stringResource(R.string.end_other_sessions))
                }
            }
            items(rows.orEmpty().sortedByDescending { it.flag("is_current") }, key = Record::id) { session ->
                val own = session.flag("is_current")
                ListItem(
                    headlineContent = { Text(deviceName(session.text("user_agent"))) },
                    supportingContent = {
                        Text(if (own) stringResource(R.string.this_device) else
                            listOf(momentText(session.text("created_at")), session.text("ip_address")).filter(String::isNotBlank).joinToString(" · "))
                    },
                    leadingContent = { GlyphTile(if (own) Glyph.Phone else Glyph.Devices) },
                    trailingContent = if (own) null else {
                        { TextButton({ ending = session }) { Text(stringResource(R.string.end_session)) } }
                    },
                    modifier = Modifier.animateItem(fadeInSpec = null),
                )
            }
        }
    }
    val session = ending
    if (session != null) ConfirmInventoryAction(R.string.end_session,
        stringResource(R.string.end_session_confirmation, deviceName(session.text("user_agent"))), mutation.busy, mutation.failure, ::close) {
        mutation.run({ close(); reload() }) { api.remove("users", "me", "sessions", session.id) }
    }
    if (endingAll && current != null) ConfirmInventoryAction(R.string.end_other_sessions, stringResource(R.string.end_other_sessions_confirmation),
        mutation.busy, mutation.failure, ::close) {
        mutation.run({ close(); reload() }) { api.remove("users", "me", "sessions", query = mapOf("keep_id" to current.id)) }
    }
}

internal class SignInEvent(@get:StringRes val text: Int, val glyph: Glyph)

/** What the server writes into the history, by the names in `go/models/login_event.go`. */
internal val signInEvents = mapOf(
    "ok" to SignInEvent(R.string.sign_in_ok, Glyph.Check),
    "bad_password" to SignInEvent(R.string.sign_in_wrong_password, Glyph.Error),
    "mfa_required" to SignInEvent(R.string.sign_in_code_asked, Glyph.Key),
    "bad_mfa" to SignInEvent(R.string.sign_in_wrong_code, Glyph.Warning),
    "account_locked" to SignInEvent(R.string.sign_in_locked, Glyph.Hourglass),
    "account_disabled" to SignInEvent(R.string.sign_in_blocked, Glyph.Lock),
    "email_not_verified" to SignInEvent(R.string.sign_in_email_unconfirmed, Glyph.Mail),
    "tenant_mismatch" to SignInEvent(R.string.sign_in_wrong_tenant, Glyph.Server),
    "mfa_admin_reset" to SignInEvent(R.string.two_step_reset, Glyph.Unlock),
    "identity_linked" to SignInEvent(R.string.account_connected, Glyph.Link),
)

@Composable
internal fun LoginHistoryScreen(api: InventoryApi, back: () -> Unit) {
    val (rows, failure, reload) = rememberLoaded { api.call("users", "me", "login-history").optJSONArray("events")?.objects().orEmpty().map(Record::of) }
    AppScreen({ ScreenTitle(stringResource(R.string.login_history)) }, back = back) { padding ->
        LazyColumn(Modifier.fillMaxSize(), contentPadding = padding) {
            item {
                FailureRow(failure, reload)
                if (rows == null && failure == null) SkeletonRows(6)
            }
            items(rows.orEmpty(), key = Record::id) { event ->
                val kind = signInEvents[event.text("outcome")]
                ListItem(
                    headlineContent = { Text(stringResource(kind?.text ?: R.string.sign_in_unknown)) },
                    supportingContent = {
                        Text(listOf(momentText(event.text("created_at")), deviceName(event.text("user_agent")), event.text("ip_address"))
                            .filter(String::isNotBlank).joinToString(" · "))
                    },
                    leadingContent = { GlyphTile(kind?.glyph ?: Glyph.Help) },
                )
            }
        }
    }
}

@Composable
internal fun ApiTokensScreen(
    api: InventoryApi, groups: List<Group>, message: SnackbarHostState, hold: (Boolean) -> Unit, back: () -> Unit,
) {
    val mutation = rememberMutation()
    val new = viewModel { NewToken() }
    val list = rememberLazyListState()
    // The list starts with the secret.
    LaunchedEffect(new.secret) { if (new.secret.isNotEmpty()) list.scrollToItem(0) }
    val (rows, failure, reload) = rememberLoaded(new.secret) { api.call("users", "me", "api-tokens").optJSONArray("tokens")?.objects().orEmpty().map(Record::of) }
    var creating by rememberSaveable { mutableStateOf(false) }
    var removing by remember { mutableStateOf<Record?>(null) }
    fun close() { removing = null; mutation.reset() }
    AppScreen({ ScreenTitle(stringResource(R.string.api_tokens)) }, back = wayBack(new, hold, back), fab = {
        if (!new.unsaved) ExtendedFloatingActionButton(onClick = { new.forget(); creating = true }, text = { Text(stringResource(R.string.create_token)) },
            icon = { GlyphIcon(Glyph.Add, description = stringResource(R.string.create_token)) })
    }) { padding ->
        LazyColumn(Modifier.fillMaxSize(), list, contentPadding = padding.withButton()) {
            item {
                if (new.secret.isNotEmpty()) Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(stringResource(R.string.token_once))
                    SecretRow(stringResource(R.string.api_token), new.secret, message) { new.copied = true }
                }
                FailureRow(failure, reload)
                when {
                    rows == null && failure == null -> SkeletonRows(3)
                    rows?.isEmpty() == true -> EmptyInventory(Glyph.Key, stringResource(R.string.tokens_empty), stringResource(R.string.tokens_empty_hint))
                }
            }
            items(rows.orEmpty(), key = Record::id) { token ->
                val used = token.text("last_used_at")
                ListItem(
                    headlineContent = { Text(token.text("name")) },
                    supportingContent = {
                        Text(listOfNotNull(tokenScopes.firstOrNull { it.first == token.text("scope") }?.let { stringResource(it.second) },
                            groups.firstOrNull { it.id == token.text("group_id") }?.name,
                            when {
                                token.flag("expired") -> stringResource(R.string.token_expired)
                                token.text("expires_at").isNotBlank() -> stringResource(R.string.token_until, trackingDate(token.text("expires_at")))
                                else -> null
                            },
                            if (used.isBlank()) stringResource(R.string.token_unused) else stringResource(R.string.token_used, momentText(used)),
                        ).joinToString(" · "))
                    },
                    leadingContent = { GlyphTile(Glyph.Key) },
                    trailingContent = {
                        IconButton({ removing = token }) { GlyphIcon(Glyph.Delete, description = stringResource(R.string.revoke_token)) }
                    },
                )
            }
        }
    }
    if (creating) TokenSheet(api, groups, null, "", new) { creating = false }
    val token = removing
    if (token != null) ConfirmInventoryAction(R.string.revoke_token, stringResource(R.string.revoke_token_confirmation, token.text("name")),
        mutation.busy, mutation.failure, ::close) {
        mutation.run({ close(); if (token.id == new.id) new.forget() else reload() }) { api.remove("users", "me", "api-tokens", token.id) }
    }
}

/** All data of the account in one archive, prepared by the server. */
@Composable
internal fun PersonalExportScreen(api: InventoryApi, message: SnackbarHostState, back: () -> Unit) {
    val mutation = rememberMutation()
    val (answer, failure, reload) = rememberLoaded { api.call("users", "me", "data-exports") }
    val rows = answer?.optJSONArray("exports")?.objects().orEmpty().map(Record::of)
    val saving = rememberFileSaver(message)
    val preparing = rows.any { it.text("status") in setOf("pending", "in_progress") }
    LaunchedEffect(preparing, answer) { if (preparing) { delay(4_000); reload() } }
    AppScreen({ ScreenTitle(stringResource(R.string.personal_export)) }, back = back) { padding ->
        LazyColumn(Modifier.fillMaxSize(), contentPadding = padding) {
            item {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Text(stringResource(R.string.personal_export_intro), color = MaterialTheme.colorScheme.onSurfaceVariant)
                    val next = answer?.text("next_request_at").orEmpty()
                    val wait = runCatching { java.time.Instant.parse(next).isAfter(java.time.Instant.now()) }.getOrDefault(false)
                    Button({ mutation.run(reload) { api.call("users", "me", "data-exports", method = "POST") } }, Modifier.fillMaxWidth(),
                        enabled = answer != null && !mutation.busy && !preparing && !wait) { Text(stringResource(R.string.request_export)) }
                    if (wait) Text(stringResource(R.string.export_wait, momentText(next)), style = MaterialTheme.typography.bodySmall)
                    ErrorText(mutation.failure)
                }
                FailureRow(failure, reload)
            }
            items(rows, key = Record::id) { export ->
                val done = export.text("status") == "completed"
                ListItem(
                    headlineContent = { Text(momentText(export.text("created_at"))) },
                    supportingContent = {
                        Text(if (done) listOf(itemCount(export.int("item_count")), sizeText(export.values.optLong("size_bytes"))).joinToString(" · ")
                        else stringResource(jobState(export.text("status"))))
                    },
                    leadingContent = { GlyphTile(Glyph.Backup) },
                    trailingContent = when {
                        done -> {
                            {
                                TextButton({
                                    saving.save("inventario-${export.text("created_at").take(10)}.tar.gz", "application/gzip") { output ->
                                        api.connection.downloadDataExport(export.id) { it.body.byteStream().copyTo(output) }
                                    }
                                }, enabled = !saving.busy) { Text(stringResource(R.string.download)) }
                            }
                        }
                        export.text("status") == "failed" -> null
                        else -> { { CircularProgressIndicator(Modifier.size(24.dp)) } }
                    },
                )
            }
            if (saving.busy) item { LinearProgressIndicator(Modifier.fillMaxWidth()) }
        }
    }
}

internal fun jobState(status: String) = when (status) {
    "completed" -> R.string.job_done
    "failed" -> R.string.job_failed
    "pending" -> R.string.job_waiting
    else -> R.string.job_running
}

@Composable
internal fun sizeText(bytes: Long): String = android.text.format.Formatter.formatShortFileSize(LocalContext.current, bytes)

/** The outside accounts that open this one, with their email addresses, and the [free] providers that do not yet. */
internal class ConnectedAccounts(val linked: List<Pair<SignInProvider, String>>, val free: List<SignInProvider>, val canLink: Boolean)

/** Google, GitHub and the like that open this account. */
@Composable
internal fun ConnectedScreen(api: InventoryApi, link: MobileSignIn, message: SnackbarHostState, borrowed: Boolean, back: () -> Unit) {
    val context = LocalContext.current
    val resources = LocalResources.current
    val scope = rememberCoroutineScope()
    val mutation = rememberMutation()
    val (accounts, failure, reload) = rememberLoaded { api.connectedAccounts() }
    val status by link.status.collectAsStateWithLifecycle()
    val waiting = status == MobileSignInStatus.Waiting
    val exchanging = status == MobileSignInStatus.Exchanging
    var leaving by remember { mutableStateOf<SignInProvider?>(null) }
    fun close() { leaving = null; mutation.reset() }
    BackHandler(waiting) { link.cancel() }
    DisposableEffect(link) {
        link.watch()
        onDispose { if ((context as? Activity)?.isChangingConfigurations != true) link.leave() }
    }
    LaunchedEffect(status) {
        if ((status as? MobileSignInStatus.Failed)?.failure == Failure.SsoSecondAccount) reload()
        val provider = (status as? MobileSignInStatus.Linked)?.provider ?: return@LaunchedEffect
        link.cancel()
        reload()
        scope.launch { message.showSnackbar(resources.getString(R.string.connected_done, provider.label)) }
    }
    AppScreen({ ScreenTitle(stringResource(R.string.connected_accounts)) }, back = { link.cancel(); back() }) { padding ->
        LazyColumn(Modifier.fillMaxSize(), contentPadding = padding) {
            item {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(stringResource(R.string.connected_hint), color = MaterialTheme.colorScheme.onSurfaceVariant)
                    if (accounts != null && accounts.free.isNotEmpty() && !accounts.canLink)
                        Text(stringResource(R.string.connected_by_sign_in), color = MaterialTheme.colorScheme.onSurfaceVariant)
                    ErrorText((status as? MobileSignInStatus.Failed)?.failure)
                }
                if (waiting || exchanging) Column(Modifier.padding(horizontal = 16.dp).semantics { liveRegion = LiveRegionMode.Polite }) {
                    Text(stringResource(if (waiting) R.string.sso_waiting else R.string.connected_finishing))
                    if (waiting) TextButton(link::cancel) { Text(stringResource(R.string.cancel)) }
                    else LinearProgressIndicator(Modifier.fillMaxWidth().padding(vertical = 16.dp))
                }
                FailureRow(failure, reload)
                if (accounts == null && failure == null) SkeletonRows(2)
            }
            items(accounts?.linked.orEmpty(), key = { it.first.name }) { (provider, email) ->
                ListItem(
                    headlineContent = { Text(provider.label) }, supportingContent = { Text(email) }, leadingContent = { GlyphTile(Glyph.Link) },
                    // An operator who is signed in as the user does not change the ways to sign in.
                    trailingContent = { if (!borrowed) TextButton({ leaving = provider }) { Text(stringResource(R.string.disconnect)) } },
                    modifier = Modifier.animateItem(fadeInSpec = null),
                )
            }
            items(accounts?.free.orEmpty(), key = { it.name }) { provider ->
                ListItem(
                    headlineContent = { Text(provider.label) }, supportingContent = { Text(stringResource(R.string.connected_not)) },
                    leadingContent = { GlyphTile(Glyph.Link) },
                    trailingContent = {
                        if (accounts?.canLink == true && !borrowed) FilledTonalButton(
                            { link.start(api.connection, provider) { openSignInBrowser(context, it) } }, enabled = !waiting && !exchanging,
                        ) { Text(stringResource(R.string.connect_provider)) }
                    },
                    modifier = Modifier.animateItem(fadeInSpec = null),
                )
            }
        }
    }
    leaving?.let { provider ->
        ConfirmInventoryAction(R.string.disconnect, stringResource(R.string.disconnect_confirmation, provider.label), mutation.busy,
            mutation.failure, ::close) {
            mutation.run({ close(); link.cancel(); reload() }) {
                try {
                    api.remove("auth", "oauth", provider.name)
                } catch (error: AppError) {
                    throw if (error.failure == Failure.Conflict) AppError(Failure.LastSignIn) else error
                }
            }
        }
    }
}

/** Saves what a request gives to a file the user picks in the system dialog. */
internal class FileSaver(private val start: (String, String, suspend (java.io.OutputStream) -> Unit) -> Unit, private val state: State<Boolean>) {
    val busy get() = state.value
    fun save(name: String, mime: String, write: suspend (java.io.OutputStream) -> Unit) = start(name, mime, write)
}

@Composable
internal fun rememberFileSaver(message: SnackbarHostState): FileSaver {
    val context = LocalContext.current
    val resources = LocalResources.current
    val busy = remember { mutableStateOf(false) }
    var writer by remember { mutableStateOf<(suspend (java.io.OutputStream) -> Unit)?>(null) }
    val target = rememberLauncherForActivityResult(object : ActivityResultContracts.CreateDocument("*/*") {
        override fun createIntent(context: Context, input: String) =
            super.createIntent(context, input.substringBefore('|')).setType(input.substringAfter('|'))
    }) { uri ->
        val write = writer
        writer = null
        if (uri == null || write == null) return@rememberLauncherForActivityResult
        busy.value = true
        // The file is written to the end when the user leaves the screen.
        (context.applicationContext as InventarioApplication).scope.launch {
            var problem: Failure? = Failure.Unexpected
            try {
                attempt({ problem = it }) {
                    withContext(Dispatchers.IO) {
                        val output = context.contentResolver.openOutputStream(uri) ?: throw AppError(Failure.Storage)
                        output.use { write(it) }
                    }
                    problem = null
                }
            } finally {
                val failed = problem
                busy.value = false
                // A file that was cut off must not look like a finished one.
                if (failed != null) withContext(NonCancellable + Dispatchers.IO) {
                    runCatching { android.provider.DocumentsContract.deleteDocument(context.contentResolver, uri) }
                }
                launch { withTimeoutOrNull(10_000) { message.showSnackbar(resources.getString(failed?.message() ?: R.string.file_saved)) } }
            }
        }
    }
    return remember { FileSaver({ name, mime, write -> writer = write; target.launch("$name|$mime") }, busy) }
}

internal val feedbackKinds = listOf("feedback" to R.string.feedback, "bug" to R.string.feedback_bug, "feature" to R.string.feedback_feature,
    "question" to R.string.feedback_question)

@Composable
internal fun FeedbackSheet(api: InventoryApi, close: () -> Unit, done: () -> Unit) {
    val mutation = rememberMutation()
    FormSheet(stringResource(R.string.feedback), listOf(
        FormLine("type", R.string.feedback_type, Input.Choice, required = true, glyph = Glyph.Mail, choices = feedbackKinds.map { (key, label) ->
            Choice(key, stringResource(label)) }),
        FormLine("message", R.string.feedback_message, Input.Notes, required = true, limit = 5000),
    ), mapOf("type" to "feedback"), mutation, close, R.string.send) { values ->
        mutation.run(done) {
            api.call("feedback", method = "POST", body = org.json.JSONObject(values).put("diagnostics",
                obj("app" to "Android ${BuildConfig.VERSION_NAME}", "system" to "Android ${android.os.Build.VERSION.RELEASE}")))
        }
    }
}
