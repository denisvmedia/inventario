package uk.vojt.denis.inventario

import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentType
import androidx.compose.ui.autofill.ContentType
import androidx.activity.compose.BackHandler
import androidx.annotation.StringRes
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

@StringRes
internal fun Failure.message(): Int = when (this) {
    Failure.InvalidAddress -> R.string.error_address
    Failure.Network -> R.string.error_network
    Failure.Certificate -> R.string.error_certificate
    Failure.Server -> R.string.error_server
    Failure.Unexpected -> R.string.error_unexpected
    Failure.Credentials -> R.string.error_credentials
    Failure.WrongCode -> R.string.error_wrong_code
    Failure.PasswordShort -> R.string.error_password_short
    Failure.PasswordLong -> R.string.error_password_long
    Failure.PasswordCommon -> R.string.error_password_common
    Failure.PasswordPersonal -> R.string.error_password_personal
    Failure.PasswordPattern -> R.string.error_password_pattern
    Failure.WrongPassword -> R.string.error_wrong_password
    Failure.RegistrationClosed -> R.string.error_registration_closed
    Failure.SoleOwner -> R.string.error_sole_owner
    Failure.OwnsContent -> R.string.error_owns_content
    Failure.TokenLimit -> R.string.error_token_limit
    Failure.TokenInventory -> R.string.error_token_inventory
    Failure.Expired -> R.string.error_expired
    Failure.Forbidden -> R.string.error_forbidden
    Failure.RateLimited -> R.string.error_rate
    Failure.Missing -> R.string.error_missing
    Failure.Conflict -> R.string.error_conflict
    Failure.LastSignIn -> R.string.error_last_sign_in
    Failure.InvalidFields -> R.string.error_fields
    Failure.TooLarge -> R.string.error_size
    Failure.FileRefused -> R.string.upload_refused
    Failure.PhotoUnreadable -> R.string.photo_unreadable
    Failure.Storage -> R.string.error_storage
    Failure.Camera -> R.string.error_camera
    Failure.Label -> R.string.error_label
    Failure.SsoCanceled -> R.string.sso_canceled
    Failure.SsoUnavailable -> R.string.sso_unavailable
    Failure.SsoExpired -> R.string.sso_expired
    Failure.SsoBrowser -> R.string.sso_browser
    Failure.SsoLinkRequired -> R.string.sso_link_required
    Failure.SsoTaken -> R.string.sso_taken
    Failure.SsoSecondAccount -> R.string.sso_second_account
    Failure.SsoPendingApproval -> R.string.sso_pending_approval
    Failure.ExportChanged -> R.string.export_changed
    Failure.BatchChanged -> R.string.batch_changed
    Failure.ScanUnavailable -> R.string.scan_unavailable
    Failure.ScanFailed -> R.string.scan_failed
    Failure.LastOwner -> R.string.error_last_owner
    Failure.LastMember -> R.string.error_last_member
    Failure.OwnerRole -> R.string.error_owner_role
    Failure.WrongSlug -> R.string.error_wrong_slug
    Failure.OperatorTwoStep -> R.string.error_operator_two_step
    Failure.OperatorRole -> R.string.error_operator_role
    Failure.SlugTaken -> R.string.error_slug_taken
    Failure.DomainTaken -> R.string.error_domain_taken
    Failure.DomainReserved -> R.string.error_domain_reserved
    Failure.OwnAddress -> R.string.error_own_address
    Failure.OwnAccount -> R.string.error_own_account
    Failure.OperatorAccount -> R.string.error_operator_account
    Failure.UserBlocked -> R.string.error_user_blocked
    Failure.TenantStopped -> R.string.error_tenant_stopped
    Failure.SettingsChanged -> R.string.error_settings_changed
    Failure.InventoryDeleted -> R.string.error_inventory_deleted
    Failure.InventoriesChanged -> R.string.error_inventories_changed
    Failure.InvitedAddress -> R.string.error_invited_address
    Failure.CurrencyChanging -> R.string.currency_changing
    Failure.CurrencyPreview -> R.string.error_currency_preview
    Failure.CurrencyLimit -> R.string.error_currency_limit
    Failure.CurrencyFixed -> R.string.error_currency_fixed
    Failure.RestoreRunning -> R.string.error_restore_running
}

internal suspend fun attempt(report: (Failure) -> Unit, work: suspend () -> Unit) {
    try {
        work()
    } catch (error: CancellationException) {
        throw error
    } catch (error: Exception) {
        report(error.toFailure())
    }
}

@Composable
internal fun ErrorText(failure: Failure?) {
    if (failure != null) {
        Text(stringResource(failure.message()), color = MaterialTheme.colorScheme.error,
            modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite })
    }
}

@Composable
internal fun Loading() = Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
    CircularProgressIndicator()
}

@Composable
internal fun SingleForm(
    title: String, subtitle: String? = null, artwork: Boolean = false,
    content: @Composable ColumnScope.() -> Unit,
) {
    Scaffold(containerColor = MaterialTheme.colorScheme.background) { padding ->
        BoxWithConstraints(Modifier.fillMaxSize().padding(padding).imePadding(), contentAlignment = Alignment.TopCenter) {
            val wide = maxWidth >= 800.dp && artwork
            val form: @Composable ColumnScope.() -> Unit = {
                Text(title, style = MaterialTheme.typography.headlineLarge)
                if (subtitle != null) Text(subtitle, style = MaterialTheme.typography.bodyLarge,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                content()
            }
            Column(
                Modifier.align(if (wide) Alignment.Center else Alignment.TopCenter)
                    .widthIn(max = if (wide) 1020.dp else 550.dp).fillMaxWidth()
                    .verticalScroll(rememberScrollState()).padding(horizontal = 24.dp, vertical = 22.dp),
                verticalArrangement = Arrangement.spacedBy(18.dp),
            ) {
                BrandLockup()
                if (wide) Row(
                    Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(26.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    WelcomeArt(Modifier.weight(1f).heightIn(min = 260.dp).aspectRatio(1.45f))
                    Surface(Modifier.weight(1f), shape = MaterialTheme.shapes.extraLarge,
                        color = MaterialTheme.colorScheme.surface) {
                        Column(Modifier.padding(26.dp), verticalArrangement = Arrangement.spacedBy(14.dp), content = form)
                    }
                } else {
                    if (artwork) WelcomeArt(Modifier.fillMaxWidth().aspectRatio(1.95f))
                    Surface(Modifier.fillMaxWidth(), shape = MaterialTheme.shapes.extraLarge,
                        color = MaterialTheme.colorScheme.surface) {
                        Column(Modifier.padding(vertical = 20.dp), verticalArrangement = Arrangement.spacedBy(14.dp), content = form)
                    }
                }
            }
        }
    }
}

@Composable
internal fun ServerSetup(current: Endpoint?, connections: Connections, cancel: () -> Unit, done: () -> Unit) {
    var address by rememberSaveable(current) { mutableStateOf(current?.label.orEmpty()) }
    var verified by remember { mutableStateOf<Endpoint?>(null) }
    var failure by remember { mutableStateOf<Failure?>(null) }
    var busy by remember { mutableStateOf(false) }
    // Ending the session on the previous server takes a moment, and there is no way back from it.
    var switching by remember { mutableStateOf(false) }
    BackHandler(switching) {}
    val scope = rememberCoroutineScope()
    fun run(work: suspend () -> Unit) {
        busy = true
        scope.launch { try { attempt({ failure = it }, work) } finally { busy = false; switching = false } }
    }
    suspend fun use(endpoint: Endpoint) {
        switching = true
        connections.select(endpoint)
        done()
    }
    fun connect() {
        val endpoint = runCatching { Endpoint.parse(address) }.getOrNull()
        failure = if (endpoint == null) Failure.InvalidAddress else null
        if (endpoint == null) return
        run {
            val answer = connections.check(endpoint)
            // Another server ends the session on this one, so that is asked first.
            if (current != null && answer != current) verified = answer else use(answer)
        }
    }
    val ready = !busy && address.isNotBlank()
    SingleForm(stringResource(R.string.connect_title), stringResource(R.string.connect_intro),
        artwork = current == null && connections.plane == Plane.Inventory) {
        OutlinedTextField(
            value = address, onValueChange = { address = it; failure = null },
            modifier = Modifier.fillMaxWidth(), singleLine = true,
            label = { Text(stringResource(R.string.server_address)) },
            leadingIcon = { GlyphIcon(Glyph.Server) },
            shape = MaterialTheme.shapes.large,
            placeholder = { Text("inventory.example.org") },
            enabled = !busy, isError = failure != null,
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri, imeAction = ImeAction.Go),
            keyboardActions = KeyboardActions(onGo = { if (ready) connect() }),
        )
        ErrorText(failure)
        if (busy) LinearProgressIndicator(Modifier.fillMaxWidth())
        Button(::connect, Modifier.fillMaxWidth(), enabled = ready) { Text(stringResource(R.string.connect)) }
        if (current != null) TextButton(onClick = cancel, enabled = !switching) { Text(stringResource(R.string.cancel)) }
        AboutAndLicensesButton()
    }
    verified?.let { endpoint ->
        AlertDialog(
            onDismissRequest = { verified = null },
            title = { Text(stringResource(R.string.change_server)) },
            text = { Text(stringResource(R.string.switch_warning)) },
            confirmButton = { TextButton(onClick = { verified = null; run { use(endpoint) } }) { Text(stringResource(R.string.change_server)) } },
            dismissButton = { TextButton(onClick = { verified = null }) { Text(stringResource(R.string.cancel)) } },
        )
    }
}

/** The server that gets the password, and the way to another one. */
@Composable
internal fun ServerRow(endpoint: Endpoint, enabled: Boolean, change: () -> Unit) {
    val large = LocalDensity.current.largeText
    val button = @Composable { TextButton(change, enabled = enabled) { Text(stringResource(R.string.change_server)) } }
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        GlyphIcon(Glyph.Server, tint = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(endpoint.label, Modifier.weight(1f), color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 2, overflow = TextOverflow.Ellipsis)
        if (!large) button()
    }
    if (large) button()
}

@Composable
internal fun SignIn(active: Active, mobileSignIn: MobileSignIn, changeServer: () -> Unit) {
    val context = LocalContext.current
    val mobileStatus by mobileSignIn.status.collectAsStateWithLifecycle()
    val waiting = mobileStatus == MobileSignInStatus.Waiting
    val exchanging = mobileStatus == MobileSignInStatus.Exchanging
    val providers = rememberLoaded(active.connection) { active.connection.signInOptions().providers }
    if (providers.failure == Failure.Network) OnConnected(providers.reload)
    var email by rememberSaveable { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var challenge by remember { mutableStateOf("") }
    var code by remember { mutableStateOf("") }
    var backup by rememberSaveable { mutableStateOf(false) }
    var failure by remember { mutableStateOf<Failure?>(null) }
    var busy by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val mobileChallenge = (mobileStatus as? MobileSignInStatus.Challenge)
        ?.takeIf { it.connection === active.connection }
    val begun by active.connection.begun.collectAsStateWithLifecycle()
    val mfaToken = mobileChallenge?.token ?: challenge.ifEmpty { begun }
    val mfa = mfaToken.isNotBlank()
    val mobileFailure = (mobileStatus as? MobileSignInStatus.Failed)?.failure
    var asking by rememberSaveable { mutableStateOf("") }
    var answer by rememberSaveable { mutableStateOf<Int?>(null) }
    BackHandler(enabled = waiting) { mobileSignIn.cancel() }
    fun forgetChallenge() { challenge = ""; active.connection.begun.value = "" }
    fun submit() {
        if (!mfa) mobileSignIn.cancel()
        failure = null
        busy = true
        scope.launch {
            try {
                attempt({ failure = it }) {
                    val result = if (mfa) active.connection.verify(mfaToken, code, backup)
                        else active.connection.login(email.trim(), password)
                    password = ""
                    code = ""
                    if (result is LoginResult.Challenge) challenge = result.token
                    else mobileSignIn.cancel()
                    // The server takes the token of the second step only once.
                    if (result == LoginResult.Declined) forgetChallenge()
                }
            } finally { busy = false }
        }
    }
    val ready = !busy && (if (mfa) code.isNotBlank() else email.isNotBlank() && password.isNotBlank())
    SingleForm(stringResource(if (mfa) R.string.mfa_title else R.string.sign_in)) {
        if (begun.isEmpty()) SessionEnded(active) else Notice(Glyph.Check, stringResource(R.string.password_changed), modifier = Modifier)
        ServerRow(active.connection.endpoint, !busy) { mobileSignIn.cancel(); changeServer() }
        if (waiting || exchanging) {
            Text(
                stringResource(if (waiting) R.string.sso_waiting else R.string.sso_exchanging),
                modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
            )
            if (exchanging) LinearProgressIndicator(Modifier.fillMaxWidth())
            if (waiting) TextButton(onClick = mobileSignIn::cancel) { Text(stringResource(R.string.cancel)) }
            return@SingleForm
        }
        if (mfa) {
            CodeFields(code, { code = it }, backup, { backup = it; code = ""; failure = null }, !busy) { if (ready) submit() }
        } else {
            for (provider in providers.value.orEmpty()) {
                OutlinedButton(
                    modifier = Modifier.fillMaxWidth(),
                    enabled = !busy,
                    onClick = {
                        password = ""
                        failure = null
                        mobileSignIn.start(active.connection, provider) { address ->
                            openSignInBrowser(context, address)
                        }
                    },
                ) { Text(stringResource(R.string.sso_continue, provider.label)) }
            }
            if (!providers.value.isNullOrEmpty()) HorizontalDivider()
            EmailField(email, { email = it; failure = null }, !busy, stringResource(R.string.email))
            PasswordField(password, { password = it }, stringResource(R.string.password), enabled = !busy) { if (ready) submit() }
        }
        if (busy) LinearProgressIndicator(Modifier.fillMaxWidth())
        ErrorText(failure ?: mobileFailure)
        Button(::submit, Modifier.fillMaxWidth(), enabled = ready) { Text(stringResource(if (mfa) R.string.verify else R.string.sign_in)) }
        if (!mfa) Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            TextButton({ asking = "forgot-password" }, enabled = !busy) { Text(stringResource(R.string.forgot_password)) }
            TextButton({ asking = "register" }, enabled = !busy) { Text(stringResource(R.string.create_account)) }
        }
        if (mfa) TextButton(enabled = !busy, onClick = {
            forgetChallenge()
            code = ""
            failure = null
            mobileSignIn.cancel()
        }) { Text(stringResource(R.string.cancel)) }
    }
    if (asking.isNotEmpty()) AskSheet(asking == "register", active.connection, email, { asking = "" }) { sent ->
        asking = ""
        answer = sent
    }
    answer?.let { text ->
        AlertDialog({ answer = null }, confirmButton = { TextButton({ answer = null }) { Text(stringResource(R.string.close)) } },
            text = { Text(stringResource(text)) })
    }
}

@Composable
internal fun EmailField(value: String, change: (String) -> Unit, enabled: Boolean, label: String) = OutlinedTextField(
    value, change, Modifier.fillMaxWidth().semantics { contentType = ContentType.EmailAddress + ContentType.Username },
    enabled = enabled, singleLine = true, shape = MaterialTheme.shapes.medium, label = { Text(label) },
    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email, imeAction = ImeAction.Next),
)

/** The second step of a sign-in: a code from the authenticator app, or one of the [backup] codes. */
@Composable
internal fun CodeFields(code: String, change: (String) -> Unit, backup: Boolean, changeKind: (Boolean) -> Unit, enabled: Boolean, done: () -> Unit) {
    val focus = remember { FocusRequester() }
    // The field is disabled while the server checks a code, and that takes the focus away.
    LaunchedEffect(enabled, backup) { if (enabled) runCatching { focus.requestFocus() } }
    // The code of an authenticator app is complete with its sixth digit.
    LaunchedEffect(code) { if (enabled && !backup && code.length == CODE_LENGTH) done() }
    OutlinedTextField(
        value = code, onValueChange = { change(if (backup) it else it.filter(Char::isDigit).take(CODE_LENGTH)) },
        singleLine = true, enabled = enabled, shape = MaterialTheme.shapes.medium,
        modifier = Modifier.fillMaxWidth().focusRequester(focus).semantics { contentType = ContentType.SmsOtpCode },
        label = { Text(stringResource(if (backup) R.string.backup_code else R.string.code)) },
        keyboardOptions = KeyboardOptions(keyboardType = if (backup) KeyboardType.Password else KeyboardType.Number, imeAction = ImeAction.Go),
        keyboardActions = KeyboardActions(onGo = { done() }),
    )
    TextButton(onClick = { changeKind(!backup) }) { Text(stringResource(if (backup) R.string.use_authenticator else R.string.use_backup)) }
}

internal const val CODE_LENGTH = 6

/** An account without its invitation is of no use to the person, so a link that has none is an error. */
internal fun invitationLine(endpoint: Endpoint) = FormLine("invite", R.string.invite_link, Input.Url, limit = 2048,
    hint = R.string.invite_link_optional, sample = endpoint.invitationSample, refused = setOf(Failure.RegistrationClosed),
    check = { if (endpoint.invitation(it) == null) R.string.invite_link_error else null })

/** Creates an account, or asks for a letter with a link to reset the password. [done] gets the text to show. */
@Composable
private fun AskSheet(register: Boolean, connection: Connection, email: String, close: () -> Unit, done: (Int) -> Unit) {
    val mutation = rememberMutation()
    val address = FormLine("email", R.string.email, Input.Email, required = true, limit = 254)
    FormSheet(stringResource(if (register) R.string.create_account else R.string.forgot_password), if (register) listOf(
        FormLine("name", R.string.your_name, required = true, limit = 100), address,
        newPasswordLine("password", R.string.password),
        invitationLine(connection.endpoint),
    ) else listOf(address), mapOf("email" to email.trim()), mutation, close, if (register) R.string.create_account else R.string.send,
        if (register) null else stringResource(R.string.forgot_password_hint)) { values ->
        var answer = R.string.reset_link_sent
        mutation.run({ done(answer) }) {
            if (!register) connection.ask("forgot-password", obj("email" to values["email"]?.trim()))
            else answer = createAccount(connection, values)
        }
    }
}

/** The text says what the new account waits for. */
internal suspend fun createAccount(connection: Connection, values: Map<String, String>): Int {
    val token = values["invite"].orEmpty().takeIf(String::isNotBlank)?.let(connection.endpoint::invitation)
    val reply = try {
        connection.ask("register", obj("name" to values["name"]?.trim(), "email" to values["email"]?.trim(),
            "password" to values["password"], "invite_token" to token))
    } catch (error: AppError) {
        throw if (error.failure == Failure.Forbidden) AppError(Failure.RegistrationClosed, error.status) else error
    }
    return when (reply.text("status")) {
        "active" -> R.string.account_ready
        "approval_required" -> R.string.account_needs_approval
        else -> R.string.account_needs_email
    }
}
