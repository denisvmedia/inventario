package uk.vojt.denis.inventario

import android.widget.Toast
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.ui.Modifier
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.util.UUID
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import org.json.JSONObject

/** The app for the people who run a server. Its account is an operator, who is not a user of the inventories. */
private class AdminEdition(private val app: InventarioApplication) : Edition {
    private val store = OperatorStore(KeystoreStore(app)) { app.lock.enabled }
    override val connections = Connections(store, Plane.Operator, signedOut = app::signedOut)
    private val acting = Acting(connections)
    override val shown get() = acting.active.value

    override suspend fun signOut() = acting.endAll()

    @Composable
    override fun Content() {
        val operator by connections.active.collectAsStateWithLifecycle()
        val borrowed by acting.active.collectAsStateWithLifecycle()
        // The next start tries again.
        LaunchedEffect(app.lock.enabled) {
            attempt({ Toast.makeText(app, it.message(), Toast.LENGTH_LONG).show() }) { withContext(Dispatchers.IO) { store.lockChanged() } }
        }
        KeepOnlyFilesOf(listOfNotNull(operator, borrowed)) { lost ->
            // The time as another user can run out in the middle of an upload.
            if (lost > 0) Toast.makeText(app, app.resources.getQuantityString(R.plurals.files_not_sent, lost, lost), Toast.LENGTH_LONG).show()
        }
        // Returning from the app of a user leads back to the page where it was opened.
        val screens = rememberSaveableStateHolder()
        val current = borrowed
        if (current != null) Column {
            ActingBanner(current, acting)
            Box(Modifier.weight(1f).consumeWindowInsets(WindowInsets.statusBars)) { key(current.scope) { SignedIn(current, acting::stop) {} } }
        } else screens.SaveableStateProvider("office") {
            ServerGate(connections, { active, changeServer -> OperatorSignIn(active.connection, app.lock.enabled, changeServer) }) { active, changeServer ->
                BackOffice(active, acting, ::signOut, changeServer)
            }
        }
    }
}

internal fun InventarioApplication.edition(): Edition = AdminEdition(this)

/** Keeps the session of an operator on the phone only while the app asks for a PIN. Without one it lasts as long as the app runs. */
internal class OperatorStore(private val store: ConnectionStore, private val locked: () -> Boolean) : ConnectionStore {
    private var last: SavedConnection? = null

    @Synchronized
    override fun read() = store.read()?.let { if (locked()) it else it.copy(session = null) }.also { last = it }

    @Synchronized
    override fun write(value: SavedConnection) {
        store.write(if (locked()) value else value.copy(session = null))
        last = value
    }

    /** Stores or removes the session after the PIN was set or turned off. */
    @Synchronized
    fun lockChanged() {
        last?.let(::write)
    }
}

/** The session in which an operator uses the app as somebody else. It is only in memory, and the server limits its time. */
internal class Acting(private val connections: Connections) {
    private val state = MutableStateFlow<Active?>(null)
    val active = state.asStateFlow()

    /** Opens the app as the user [id], for as long as the server allows it. */
    suspend fun start(id: String) {
        val office = connections.active.value?.connection ?: return
        val answer = office.api("admin", "users", id, "impersonate", method = "POST", body = JSONObject())
        val until = System.currentTimeMillis() + answer.getLong("expires_in") * 1000
        val session = Session(Wire.account(answer.getJSONObject("user")), answer.getString("access_token"), "", answer.text("csrf_token"), until)
        val connection = Connection(office.endpoint, session, sessionChanged = { owner, next, _ ->
            if (next == null) state.update { if (it?.connection === owner) null else it }
        })
        // The operator can sign out while the server is still answering.
        if (office.open && connections.active.value?.connection === office)
            state.value = Active(connection, session.user, UUID.randomUUID().toString(), until)
        else end(connection)
    }

    /** Ends the operator's own session too. */
    suspend fun endAll() {
        stop()
        connections.active.value?.takeIf { it.account != null }?.let { connections.signOut(it) }
    }

    /** Returns to the operator's own session. The server ends the other one by itself if it cannot be reached. */
    suspend fun stop() {
        val current = state.value ?: return
        end(current.connection) { state.compareAndSet(current, null) }
    }

    private suspend fun end(connection: Connection, forget: () -> Unit = {}) {
        try {
            attempt({}) { withTimeoutOrNull(2500) { connection.api("admin", "impersonation", "end", method = "POST") } }
        } finally {
            withContext(NonCancellable + Dispatchers.IO) {
                forget()
                connection.close()
            }
        }
    }
}
