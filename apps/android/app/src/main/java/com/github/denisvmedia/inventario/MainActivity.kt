package com.github.denisvmedia.inventario

import android.app.Application
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge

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
