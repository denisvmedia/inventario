package uk.vojt.denis.inventario

import androidx.annotation.StringRes
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

@StringRes
internal fun Failure.message(): Int = when (this) {
    Failure.InvalidAddress -> R.string.error_address
    Failure.Network -> R.string.error_network
    Failure.Certificate -> R.string.error_certificate
    Failure.Unexpected -> R.string.error_unexpected
    Failure.Credentials -> R.string.error_credentials
    Failure.Expired -> R.string.error_expired
    Failure.Forbidden -> R.string.error_forbidden
    Failure.RateLimited -> R.string.error_rate
    Failure.Missing -> R.string.error_missing
    Failure.Conflict -> R.string.error_conflict
    Failure.InvalidFields -> R.string.error_fields
    Failure.TooLarge -> R.string.error_size
    Failure.Storage -> R.string.error_storage
    Failure.Camera -> R.string.error_camera
    Failure.Label -> R.string.error_label
    Failure.ExportChanged -> R.string.export_changed
    Failure.BatchChanged -> R.string.batch_changed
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
                        Column(Modifier.padding(20.dp), verticalArrangement = Arrangement.spacedBy(14.dp), content = form)
                    }
                }
            }
        }
    }
}

@Composable
internal fun ServerSetup(current: Endpoint?, connections: Connections, cancel: () -> Unit, done: () -> Unit) {
    var address by rememberSaveable(current) { mutableStateOf(current?.display.orEmpty()) }
    var verified by remember { mutableStateOf<Endpoint?>(null) }
    var failure by remember { mutableStateOf<Failure?>(null) }
    var testing by remember { mutableStateOf(false) }
    var confirm by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val resolved = remember(address) { runCatching { Endpoint.parse(address) }.getOrNull() }
    val activeAddress = current?.display.orEmpty()
    val changing = current != null && verified != current
    fun select() {
        val candidate = verified ?: return
        scope.launch { attempt({ failure = it }) { connections.select(candidate); done() } }
    }
    SingleForm(stringResource(R.string.connect_title), stringResource(R.string.connect_intro), artwork = current == null) {
        OutlinedTextField(
            value = address, onValueChange = { address = it; verified = null; failure = null },
            modifier = Modifier.fillMaxWidth(), singleLine = true,
            label = { Text(stringResource(R.string.server_address)) },
            leadingIcon = { GlyphIcon(Glyph.Server) },
            shape = MaterialTheme.shapes.large,
            placeholder = { Text("https://inventory.example.org") },
            enabled = !testing, isError = failure == Failure.InvalidAddress,
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri, imeAction = ImeAction.Done),
            supportingText = resolved?.let { endpoint -> { Text(endpoint.display) } },
        )
        ErrorText(failure)
        if (verified != null) {
            Surface(
                modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
                shape = MaterialTheme.shapes.small,
                color = MaterialTheme.colorScheme.secondaryContainer,
                contentColor = MaterialTheme.colorScheme.onSecondaryContainer,
            ) {
                Row(
                    Modifier.padding(horizontal = 10.dp, vertical = 6.dp),
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Icon(Icons.Filled.CheckCircle, contentDescription = null, modifier = Modifier.size(18.dp))
                    Text(stringResource(R.string.connected), style = MaterialTheme.typography.labelLarge)
                }
            }
        }
        if (testing) LinearProgressIndicator(Modifier.fillMaxWidth())
        OutlinedButton(
            enabled = !testing && address.isNotBlank(),
            onClick = {
                failure = null
                verified = null
                val endpoint = resolved
                if (endpoint == null) failure = Failure.InvalidAddress
                else {
                    testing = true
                    scope.launch {
                        try { attempt({ failure = it }) { verified = connections.check(endpoint) } }
                        finally { testing = false }
                    }
                }
            },
        ) { Text(stringResource(R.string.test_connection)) }
        Button(enabled = verified != null && !testing, onClick = { if (changing) confirm = true else select() }) {
            Text(stringResource(R.string.use_server))
        }
        if (activeAddress.isNotBlank()) TextButton(onClick = cancel) { Text(stringResource(R.string.cancel)) }
        AboutAndLicensesButton()
    }
    if (confirm) {
        AlertDialog(
            onDismissRequest = { confirm = false },
            title = { Text(stringResource(R.string.change_server)) },
            text = { Text(stringResource(R.string.switch_warning)) },
            confirmButton = { TextButton(onClick = { confirm = false; select() }) { Text(stringResource(R.string.use_server)) } },
            dismissButton = { TextButton(onClick = { confirm = false }) { Text(stringResource(R.string.cancel)) } },
        )
    }
}

@Composable
internal fun SignIn(active: Active, changeServer: () -> Unit) {
    var email by rememberSaveable { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var challenge by remember { mutableStateOf("") }
    var code by remember { mutableStateOf("") }
    var backup by rememberSaveable { mutableStateOf(false) }
    var failure by remember { mutableStateOf<Failure?>(null) }
    var busy by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val mfa = challenge.isNotBlank()
    fun submit() {
        failure = null
        busy = true
        scope.launch {
            try {
                attempt({ failure = it }) {
                    val result = if (mfa) active.connection.verify(challenge, code, backup)
                        else active.connection.login(email.trim(), password)
                    password = ""
                    code = ""
                    if (result is LoginResult.Challenge) challenge = result.token
                }
            } finally { busy = false }
        }
    }
    SingleForm(stringResource(if (mfa) R.string.mfa_title else R.string.sign_in), active.connection.endpoint.display) {
        if (mfa) {
            OutlinedTextField(
                value = code, onValueChange = { code = it }, singleLine = true, enabled = !busy,
                modifier = Modifier.fillMaxWidth(),
                label = { Text(stringResource(if (backup) R.string.backup_code else R.string.code)) },
                visualTransformation = PasswordVisualTransformation(),
                keyboardOptions = KeyboardOptions(keyboardType = if (backup) KeyboardType.Password else KeyboardType.NumberPassword),
            )
            TextButton(onClick = { backup = !backup; code = ""; failure = null }) {
                Text(stringResource(if (backup) R.string.use_authenticator else R.string.use_backup))
            }
        } else {
            OutlinedTextField(
                value = email, onValueChange = { email = it }, singleLine = true, enabled = !busy,
                label = { Text(stringResource(R.string.email)) }, modifier = Modifier.fillMaxWidth(),
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email, imeAction = ImeAction.Next),
            )
            OutlinedTextField(
                value = password, onValueChange = { password = it }, singleLine = true, enabled = !busy,
                label = { Text(stringResource(R.string.password)) }, modifier = Modifier.fillMaxWidth(),
                visualTransformation = PasswordVisualTransformation(),
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
            )
        }
        if (busy) LinearProgressIndicator(Modifier.fillMaxWidth())
        ErrorText(failure)
        Button(
            enabled = !busy && (if (mfa) code.isNotBlank() else email.isNotBlank() && password.isNotBlank()),
            onClick = ::submit,
        ) { Text(stringResource(if (mfa) R.string.verify else R.string.sign_in)) }
        if (mfa) TextButton(enabled = !busy, onClick = { challenge = ""; failure = null; code = "" }) {
            Text(stringResource(R.string.cancel))
        }
        TextButton(onClick = changeServer) { Text(stringResource(R.string.change_server)) }
    }
}
