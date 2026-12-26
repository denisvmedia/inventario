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
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import org.json.JSONObject
import java.security.KeyStore
import java.util.UUID
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** [ended] is true when there is no [session] any more although nobody has signed out. */
internal data class SavedConnection(val endpoint: Endpoint, val scope: String, val session: Session?, val ended: Boolean = false)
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
        // A session that cannot be read any more is over, too.
        return SavedConnection(endpoint, scope, session, session == null && (encrypted != null || preferences.getBoolean("ended", false)))
    }

    override fun write(value: SavedConnection) {
        try {
            val encoded = value.session?.let { encrypt(it, value.endpoint) }
            val saved = preferences.edit().putString("endpoint", value.endpoint.display).putString("scope", value.scope)
                .putString("session", encoded).putBoolean("ended", value.ended).commit()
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
            "id" to session.user.id, "name" to session.user.name, "email" to session.user.email, "role" to session.user.role,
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

/**
 * [until] is the end of a session that an operator holds as somebody else, or 0 for the own session of this phone. [ended] is true
 * when nobody is signed in because the session is over, and false after signing out.
 */
internal data class Active(
    val connection: Connection, val account: Account?, val scope: String, val until: Long = 0, val ended: Boolean = false,
) {
    val borrowed get() = until > 0
}

/**
 * [signedOut] runs after signing out, not after a session expires. [admits] has the last word on who signs in, before the phone
 * keeps the new session.
 */
internal class Connections(
    private val store: ConnectionStore, val plane: Plane = Plane.Inventory,
    private val admits: suspend (Active) -> Boolean = { true }, private val signedOut: () -> Unit = {},
) {
    private val state = MutableStateFlow(store.read()?.let(::open))
    val active = state.asStateFlow()
    private val replacing = Mutex()

    /** The connection that is being replaced. The store already has its successor, so a late refresh does not write there. */
    private var leaving: Connection? = null

    private fun open(value: SavedConnection) = Active(
        Connection(value.endpoint, value.session, ::sessionChanged, ::refreshStarting, plane = plane,
            admits = { owner, account -> admits(Active(owner, account, value.scope)) }), value.session?.user, value.scope, ended = value.ended,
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

    /** Uses another server from now on. The session on the previous one ends. */
    suspend fun select(checked: Endpoint) = replacing.withLock {
        val previous = state.value?.connection
        if (previous?.endpoint != checked) replace(previous, checked)
    }

    suspend fun signOut(current: Active) = replacing.withLock {
        // A server change that was under way has ended the session already.
        if (state.value?.connection === current.connection) replace(current.connection, current.connection.endpoint, signedOut)
        else signedOut()
    }

    private suspend fun replace(previous: Connection?, endpoint: Endpoint, done: () -> Unit = {}) {
        if (previous?.beginSignOut() == false) return
        val fresh = SavedConnection(endpoint, UUID.randomUUID().toString(), null)
        // The phone forgets the session before the server ends it. The other way round, a failed write would bring back
        // a session that no longer works.
        try {
            withContext(NonCancellable + Dispatchers.IO) {
                synchronized(this@Connections) {
                    store.write(fresh)
                    leaving = previous
                }
            }
        } catch (error: Exception) {
            previous?.cancelSignOut()
            throw error
        }
        try {
            // A server that is offline or gone does not hold this up. The browser's session page ends the session later.
            attempt({}) { withTimeoutOrNull(SIGN_OUT_WAIT) { previous?.revokeSession() } }
        } finally {
            withContext(NonCancellable + Dispatchers.IO) {
                synchronized(this@Connections) {
                    leaving = null
                    state.value = open(fresh)
                    previous?.close()
                    done()
                }
            }
        }
    }

    @Synchronized
    private fun refreshStarting(owner: Connection) {
        val current = state.value?.takeIf { it.connection === owner } ?: throw CancellationException()
        // Clear the previous credential before the server can rotate it. A process
        // death or failed replacement write will require sign-in on next launch.
        if (owner !== leaving) store.write(SavedConnection(owner.endpoint, current.scope, null, ended = true))
    }

    @Synchronized
    private fun sessionChanged(owner: Connection, session: Session?, refreshed: Boolean) {
        val current = state.value?.takeIf { it.connection === owner } ?: throw CancellationException()
        if (owner !== leaving && (!refreshed || session != null))
            store.write(SavedConnection(owner.endpoint, current.scope, session, ended = session == null))
        state.value = current.copy(account = session?.user, ended = session == null)
    }
}
