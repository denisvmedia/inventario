package uk.vojt.denis.inventario

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.getAndUpdate
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import org.json.JSONObject
import java.security.KeyStore
import java.io.IOException
import java.util.UUID
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

internal data class SavedConnection(val endpoint: Endpoint, val scope: String, val session: Session?)
internal interface ConnectionStore {
    fun read(): SavedConnection?
    fun write(value: SavedConnection)
}

internal class KeystoreStore(context: Context) : ConnectionStore {
    private val preferences = context.getSharedPreferences("inventario_connection", Context.MODE_PRIVATE)

    override fun read(): SavedConnection? {
        val raw = preferences.getString("endpoint", null) ?: return null
        val endpoint = runCatching { Endpoint.parse(raw) }.getOrNull() ?: return null
        val scope = preferences.getString("scope", null) ?: UUID.randomUUID().toString()
        val encrypted = preferences.getString("session", null)
        val session = encrypted?.let { runCatching { decrypt(it, endpoint) }.getOrNull() }
        return SavedConnection(endpoint, scope, session)
    }

    override fun write(value: SavedConnection) {
        try {
            val encoded = value.session?.let { encrypt(it, value.endpoint) }
            val saved = preferences.edit().putString("endpoint", value.endpoint.display).putString("scope", value.scope)
                .putString("session", encoded).commit()
            if (!saved) throw AppError(Failure.Storage)
        } catch (_: Exception) {
            throw AppError(Failure.Storage)
        }
    }

    private fun key(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").run {
            init(KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
            generateKey()
        }
    }

    private fun encrypt(session: Session, endpoint: Endpoint): String {
        val plain = obj(
            "id" to session.user.id, "name" to session.user.name, "email" to session.user.email,
            "access" to session.access,
            "refresh" to session.refresh, "csrf" to session.csrf, "expires" to session.expiresAt,
        ).toString().toByteArray(Charsets.UTF_8)
        return Cipher.getInstance("AES/GCM/NoPadding").run {
            init(Cipher.ENCRYPT_MODE, key())
            updateAAD(endpoint.display.toByteArray(Charsets.UTF_8))
            val output = doFinal(plain)
            Base64.encodeToString(iv, Base64.NO_WRAP) + "." + Base64.encodeToString(output, Base64.NO_WRAP)
        }
    }

    private fun decrypt(blob: String, endpoint: Endpoint): Session {
        val (iv, encrypted) = blob.split('.', limit = 2).map { Base64.decode(it, Base64.NO_WRAP) }
        val value = Cipher.getInstance("AES/GCM/NoPadding").run {
            init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, iv))
            updateAAD(endpoint.display.toByteArray(Charsets.UTF_8))
            JSONObject(doFinal(encrypted).toString(Charsets.UTF_8))
        }
        return Session(Wire.account(value), value.getString("access"), value.getString("refresh"),
            value.getString("csrf"), value.getLong("expires"))
    }

    private companion object {
        const val ALIAS = "inventario.session.v1"
    }
}

/** [until] is the end of a session that an operator holds as somebody else, or 0 for the owner of this phone. */
internal data class Active(val connection: Connection, val account: Account?, val scope: String, val until: Long = 0) {
    val borrowed get() = until > 0
}

/** [signedOut] runs after the owner signs out, not after a session expires. */
internal class Connections(private val store: ConnectionStore, private val signedOut: () -> Unit = {}) {
    private val state = MutableStateFlow(store.read()?.let(::open))
    val active = state.asStateFlow()

    // The two sessions of a server operator are only in memory: after a restart the operator signs in again.
    private val operator = MutableStateFlow<Active?>(null)
    private val acting = MutableStateFlow<Active?>(null)
    val backOffice = operator.asStateFlow()
    val borrowed = acting.asStateFlow()

    /** The account whose inventories are on the screen. */
    val shown get() = acting.value ?: state.value

    private fun open(value: SavedConnection) = Active(
        Connection(value.endpoint, value.session, ::sessionChanged, ::refreshStarting), value.session?.user, value.scope,
    )

    // Closing a pooled TLS socket can write a close notification to the network.
    suspend fun check(endpoint: Endpoint): Endpoint = withContext(Dispatchers.IO) {
        val connection = Connection(endpoint)
        try {
            connection.probe()
            endpoint
        } finally {
            connection.close()
        }
    }

    suspend fun select(checked: Endpoint) {
        if (state.value?.connection?.endpoint != checked) leaveBackOffice()
        withContext(Dispatchers.IO) {
            synchronized(this@Connections) {
                if (state.value?.connection?.endpoint == checked) return@synchronized
                val saved = SavedConnection(checked, UUID.randomUUID().toString(), null)
                store.write(saved)
                val previous = state.value
                state.value = open(saved)
                previous?.connection?.close()
                closeBackOffice()
            }
        }
    }

    @Synchronized
    private fun refreshStarting(owner: Connection) {
        val current = state.value?.takeIf { it.connection === owner } ?: throw CancellationException()
        // Clear the previous credential before the server can rotate it. A process
        // death or failed replacement write will require sign-in on next launch.
        store.write(SavedConnection(owner.endpoint, current.scope, null))
    }

    @Synchronized
    private fun sessionChanged(owner: Connection, session: Session?, refreshed: Boolean) {
        val current = state.value?.takeIf { it.connection === owner } ?: throw CancellationException()
        if (!refreshed || session != null) store.write(SavedConnection(owner.endpoint, current.scope, session))
        state.value = current.copy(account = session?.user)
    }

    /** Prepares the sign-in of an operator on the current server. */
    fun openBackOffice() {
        val endpoint = state.value?.connection?.endpoint ?: return
        if (operator.value != null) return
        val connection = Connection(endpoint, sessionChanged = { owner, session, _ ->
            operator.update { if (it?.connection === owner) it.copy(account = session?.user) else it }
        }, plane = Plane.Operator)
        operator.value = Active(connection, null, UUID.randomUUID().toString())
    }

    suspend fun leaveBackOffice() {
        stopActing()
        val current = operator.value ?: return
        try {
            if (current.connection.beginSignOut()) withTimeoutOrNull(2500) { current.connection.revokeSession() }
        } catch (_: IOException) {
            // The session ends on this phone in any case.
        } finally {
            withContext(NonCancellable + Dispatchers.IO) { closeBackOffice() }
        }
    }

    private fun closeBackOffice() {
        acting.getAndUpdate { null }?.connection?.close()
        operator.getAndUpdate { null }?.connection?.close()
    }

    /** Opens the app as the user [id], for as long as the server allows it. */
    suspend fun actAs(id: String) {
        val office = operator.value?.connection ?: return
        val answer = office.api("admin", "users", id, "impersonate", method = "POST", body = JSONObject())
        val until = System.currentTimeMillis() + answer.getLong("expires_in") * 1000
        val session = Session(Wire.account(answer.getJSONObject("user")), answer.getString("access_token"), "", answer.text("csrf_token"), until)
        val connection = Connection(office.endpoint, session, sessionChanged = { owner, next, _ ->
            if (next == null) acting.update { if (it?.connection === owner) null else it }
        })
        acting.value = Active(connection, session.user, UUID.randomUUID().toString(), until)
    }

    /** Returns to the operator's own session. The server ends the other one by itself if it cannot be reached. */
    suspend fun stopActing() {
        val current = acting.value ?: return
        try {
            withTimeoutOrNull(2500) { current.connection.api("admin", "impersonation", "end", method = "POST") }
        } catch (_: IOException) {
        } finally {
            withContext(NonCancellable + Dispatchers.IO) {
                acting.compareAndSet(current, null)
                current.connection.close()
            }
        }
    }

    /** Ends every session on this phone, also an operator's when the owner's own session has expired. */
    suspend fun signOutAll() {
        leaveBackOffice()
        state.value?.takeIf { it.account != null }?.let { signOut(it) }
    }

    suspend fun signOut(current: Active) {
        if (!current.connection.beginSignOut()) return
        leaveBackOffice()
        // Try revocation briefly. Local credential removal also works offline.
        try {
            withTimeoutOrNull(2500) { current.connection.revokeSession() }
        } catch (_: IOException) {
            // An offline server can be reached from its browser's session page later.
        } finally {
            withContext(NonCancellable + Dispatchers.IO) {
                synchronized(this@Connections) {
                    if (state.value?.connection === current.connection) {
                        val cleared = SavedConnection(current.connection.endpoint, UUID.randomUUID().toString(), null)
                        try {
                            store.write(cleared)
                        } catch (error: Exception) {
                            current.connection.cancelSignOut()
                            throw error
                        }
                        state.value = open(cleared)
                        current.connection.close()
                        closeBackOffice()
                        signedOut()
                    }
                }
            }
        }
    }
}
