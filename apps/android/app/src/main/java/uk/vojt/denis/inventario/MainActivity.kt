package uk.vojt.denis.inventario

import android.app.Application
import android.content.Intent
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        // The app draws its own bar behind the navigation buttons, so the system scrim is not needed.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) window.isNavigationBarContrastEnforced = false
        val app = application as InventarioApplication
        acceptSignInReturn(intent)
        setContent { InventarioTheme { Inventario(app.connections, app.mobileSignIn) } }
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

class InventarioApplication : Application() {
    internal val mobileSignIn by lazy { MobileSignIn(connections) }
    internal val connections by lazy { Connections(KeystoreStore(this)) }
}
