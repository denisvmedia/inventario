package com.github.denisvmedia.inventario

import android.app.Application
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.dynamicDarkColorScheme
import androidx.compose.material3.dynamicLightColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val connections = (application as InventarioApplication).connections
        setContent { InventarioTheme { Inventario(connections) } }
    }
}

class InventarioApplication : Application() {
    internal val connections by lazy { Connections(KeystoreStore(this)) }
}

@Composable
private fun InventarioTheme(content: @Composable () -> Unit) {
    val dark = isSystemInDarkTheme()
    val context = LocalContext.current
    val scheme = if (android.os.Build.VERSION.SDK_INT >= 31) {
        if (dark) dynamicDarkColorScheme(context) else dynamicLightColorScheme(context)
    } else {
        if (dark) darkColorScheme(primary = Color(0xFFF9BD70), onPrimary = Color(0xFF452B06))
        else lightColorScheme(primary = Color(0xFF7C550F), onPrimary = Color.White)
    }
    MaterialTheme(colorScheme = scheme, content = content)
}
