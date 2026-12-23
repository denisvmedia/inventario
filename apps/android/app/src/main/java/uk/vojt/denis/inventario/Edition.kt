package uk.vojt.denis.inventario

import androidx.compose.runtime.Composable

/**
 * What differs between the app for inventories and the one for the people who run a server.
 * Each of them has its own `edition()` in its source set.
 */
internal interface Edition {
    val connections: Connections

    /** The account whose inventories are on the screen. */
    val shown: Active?

    /** Ends every session on this phone. */
    suspend fun signOut()

    @Composable fun Content()
}
