package uk.vojt.denis.inventario

import android.app.Application
import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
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
