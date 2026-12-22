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
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.Surface
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.core.view.isVisible

class MainActivity : ComponentActivity() {
    private val lock get() = (application as InventarioApplication).lock
    private var opened by mutableStateOf(false)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        // The app draws its own bar behind the navigation buttons, so the system scrim is not needed.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) window.isNavigationBarContrastEnforced = false
        val app = application as InventarioApplication
        acceptSignInReturn(intent)
        setContent {
            // Nothing is loaded or shown until the first unlock.
            InventarioTheme { if (opened) Inventario(app.connections, app.mobileSignIn) else Surface(Modifier.fillMaxSize()) {} }
        }
    }

    /** The windows that were made invisible when the owner left, so that nothing shows before the lock covers them. */
    private var hidden = emptyList<View>()

    override fun onStart() {
        super.onStart()
        lock.comeBack()
        if (lock.locked) {
            startActivity(Intent(this, LockActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NO_ANIMATION))
        } else {
            opened = true
            hidden.forEach { it.visibility = View.VISIBLE }
            hidden = emptyList()
        }
    }

    override fun onResume() {
        super.onResume()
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
        hidden = windows.filter { it.isVisible }.onEach { it.visibility = View.INVISIBLE }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        acceptSignInReturn(intent)
    }

    private fun acceptSignInReturn(intent: Intent) {
        if (intent.action == Intent.ACTION_VIEW) {
            intent.dataString?.let((application as InventarioApplication).mobileSignIn::accept)
        }
    }
}

internal val Context.appLock get() = (applicationContext as InventarioApplication).lock

class InventarioApplication : Application() {
    internal val mobileSignIn by lazy { MobileSignIn(connections) }
    internal val lock by lazy { AppLock.on(this) }
    internal val connections by lazy { Connections(KeystoreStore(this)) { lock.remove() } }
}
