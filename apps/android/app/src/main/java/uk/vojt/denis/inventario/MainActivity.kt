package uk.vojt.denis.inventario

import android.app.Application
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.View
import android.view.WindowManager
import android.view.inspector.WindowInspector
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.ime
import androidx.compose.material3.Surface
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.focusTarget
import androidx.core.content.edit
import androidx.core.view.isVisible
import java.io.File
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

class MainActivity : ComponentActivity() {
    private val lock get() = (application as InventarioApplication).lock
    private var opened by mutableStateOf(false)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        drawBehindSystemBars()
        val app = application as InventarioApplication
        acceptSignInReturn(intent)
        setContent {
            // Compose follows the keyboard only while something on the screen uses its height. When the last such screen goes
            // away as the keyboard closes, the next one keeps the old height. Reading it here keeps Compose following.
            WindowInsets.ime
            // Nothing is loaded or shown until the first unlock.
            // After typing on a hardware keyboard Android focuses the first thing that can have the focus. Here it is the
            // screen itself, so a search field does not open the keyboard over the list.
            InventarioTheme {
                Box(Modifier.fillMaxSize().focusTarget()) {
                    if (opened) app.edition.Content() else Surface(Modifier.fillMaxSize()) {}
                }
            }
        }
    }

    /** The windows that were made invisible when the owner left, so that nothing shows before the lock covers them. */
    private var hidden = emptyList<View>()

    override fun onStart() {
        super.onStart()
        lock.comeBack()
        if (lock.locked) {
            startActivity(Intent(this, LockActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NO_ANIMATION))
        } else reveal()
    }

    private fun reveal() {
        opened = true
        hidden.forEach { it.visibility = View.VISIBLE }
        hidden = emptyList()
    }

    override fun onResume() {
        super.onResume()
        // A quick unlock can end before this screen was stopped, and then it is not started again.
        if (!lock.locked) reveal()
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
    }

    override fun onPause() {
        // The list of recent apps shows no picture of a locked app.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) setRecentsScreenshotEnabled(!lock.enabled)
        else if (lock.enabled) window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        super.onPause()
    }

    override fun onStop() {
        super.onStop()
        if (isChangingConfigurations || !lock.enabled || lock.locked) return
        lock.leave()
        val windows = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) WindowInspector.getGlobalWindowViews() else listOf(window.decorView)
        hidden += windows.filter { it.isVisible }.onEach { it.visibility = View.INVISIBLE }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        acceptSignInReturn(intent)
    }

    private fun acceptSignInReturn(intent: Intent) {
        if (intent.action == Intent.ACTION_VIEW) {
            val app = application as InventarioApplication
            intent.dataString?.let {
                app.mobileSignIn.accept(it)
                app.mobileLink.accept(it)
            }
        }
    }
}

internal val Context.appLock get() = (applicationContext as InventarioApplication).lock
internal val Context.mobileLink get() = (applicationContext as InventarioApplication).mobileLink

class InventarioApplication : Application() {
    internal val edition by lazy { edition() }
    internal val mobileSignIn by lazy { MobileSignIn(edition.connections) }
    internal val mobileLink by lazy { MobileSignIn(edition.connections, linking = true) }
    internal val lock by lazy { AppLock.on(this) }

    /** For work that goes on when its screen is closed. */
    internal val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    internal val uploads: UploadQueue by lazy { UploadQueue(File(filesDir, "uploads"), scope, ready = { it.forServer(this) }) { edition.shown } }

    /** Removes what a signed-out account leaves on this phone besides its session. */
    internal fun signedOut() {
        lock.remove()
        scope.launch { uploads.keepOnly { false } }
        getSharedPreferences("inventory-display", MODE_PRIVATE).edit { remove(LAST_GROUP) }
    }
}
