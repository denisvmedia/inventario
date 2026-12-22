package uk.vojt.denis.inventario

import android.app.Activity
import android.graphics.Color
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.enableEdgeToEdge
import androidx.annotation.StringRes
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.core.view.WindowCompat
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

/** One change at a time, with the state its dialog shows. */
internal class Mutation(private val scope: CoroutineScope) {
    var busy by mutableStateOf(false)
        private set
    var failure by mutableStateOf<Failure?>(null)
        private set

    fun reset() { failure = null }

    fun run(done: () -> Unit, action: suspend () -> Unit) {
        if (busy) return
        failure = null
        busy = true
        scope.launch {
            try {
                attempt({ failure = it }) {
                    action()
                    done()
                }
            } finally { busy = false }
        }
    }
}

@Composable
internal fun rememberMutation(): Mutation {
    val scope = rememberCoroutineScope()
    return remember { Mutation(scope) }
}

/** Dark icons of the system on a light app and the other way round. */
@Composable
internal fun SystemBarIcons(dark: Boolean) {
    val view = LocalView.current
    val window = (view.context as? Activity)?.window ?: return
    LaunchedEffect(dark) {
        WindowCompat.getInsetsController(window, view).run {
            isAppearanceLightStatusBars = dark
            isAppearanceLightNavigationBars = dark
        }
    }
}

/** Leaves both system bars clear, because the app draws its own background behind them. */
internal fun ComponentActivity.drawBehindSystemBars() {
    val clear = SystemBarStyle.light(Color.TRANSPARENT, Color.TRANSPARENT)
    enableEdgeToEdge(clear, clear)
}

/** White system icons while a picture is behind the status bar, or behind both bars on a [full] screen. */
@Composable
internal fun LightStatusBarIcons(onPicture: Boolean, full: Boolean = false) {
    val window = (LocalView.current.context as? Activity)?.window ?: return
    val view = LocalView.current
    val dark = LocalDark.current
    DisposableEffect(onPicture, dark) {
        val bars = WindowCompat.getInsetsController(window, view)
        bars.isAppearanceLightStatusBars = !dark && !onPicture
        if (full) bars.isAppearanceLightNavigationBars = !dark && !onPicture
        onDispose {
            bars.isAppearanceLightStatusBars = !dark
            if (full) bars.isAppearanceLightNavigationBars = !dark
        }
    }
}

@Composable
internal fun ConfirmInventoryAction(
    @StringRes label: Int, description: String, busy: Boolean, failure: Failure?,
    close: () -> Unit, confirm: () -> Unit,
) {
    AlertDialog(
        onDismissRequest = { if (!busy) close() },
        title = { Text(stringResource(label)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(description)
                ErrorText(failure)
                if (busy) LinearProgressIndicator(Modifier.fillMaxWidth())
            }
        },
        confirmButton = {
            TextButton(enabled = !busy, onClick = confirm,
                colors = ButtonDefaults.textButtonColors(contentColor = MaterialTheme.colorScheme.error)) {
                Text(stringResource(label))
            }
        },
        dismissButton = { TextButton(enabled = !busy, onClick = close) { Text(stringResource(R.string.cancel)) } },
    )
}

@Composable
internal fun LinkDocumentSheet(busy: Boolean, failure: Failure?, close: () -> Unit, save: (String, String) -> Unit) {
    var title by rememberSaveable { mutableStateOf("") }
    var url by rememberSaveable { mutableStateOf("") }
    val valid = url.trim().toHttpUrlOrNull() != null
    AppSheet({ if (!busy) close() }, stringResource(R.string.link_document)) {
        SheetForm(failure, actions = {
            Button(enabled = !busy && valid, onClick = { save(title, url) }, modifier = Modifier.weight(1f)) {
                Text(stringResource(if (busy) R.string.saving else R.string.save))
            }
        }) {
            OutlinedTextField(
                url, { url = it.takeRunes(2048) }, enabled = !busy, singleLine = true,
                modifier = Modifier.fillMaxWidth(), label = { Text(stringResource(R.string.document_url)) },
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri),
                shape = MaterialTheme.shapes.medium,
            )
            OutlinedTextField(
                title, { title = it.takeRunes(255) }, enabled = !busy, singleLine = true,
                modifier = Modifier.fillMaxWidth(), label = { Text(stringResource(R.string.document_title)) },
                shape = MaterialTheme.shapes.medium,
            )
        }
    }
}
