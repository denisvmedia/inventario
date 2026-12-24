package uk.vojt.denis.inventario

import androidx.compose.runtime.Composable
import androidx.lifecycle.compose.collectAsStateWithLifecycle

/** The app for the inventories of one account. */
private class InventoryEdition(private val app: InventarioApplication) : Edition {
    private val otherAccount = OtherAccount { app.uploads }
    override val connections = Connections(KeystoreStore(app), admits = otherAccount::admits, signedOut = app::signedOut)
    override val shown get() = connections.active.value

    override suspend fun signOut() {
        shown?.takeIf { it.account != null }?.let { connections.signOut(it) }
    }

    @Composable
    override fun Content() {
        KeepOnlyFilesOf(listOfNotNull(connections.active.collectAsStateWithLifecycle().value))
        ServerGate(connections, { active, changeServer -> SignIn(active, app.mobileSignIn, changeServer) }) { active, changeServer ->
            SignedIn(active, { connections.signOut(active) }, changeServer)
        }
        OtherAccountQuestion(otherAccount)
    }
}

internal fun InventarioApplication.edition(): Edition = InventoryEdition(this)
