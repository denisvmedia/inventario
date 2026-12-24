package uk.vojt.denis.inventario

import android.app.Activity
import android.content.Context
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import android.os.SystemClock
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import android.util.Base64
import androidx.annotation.RequiresApi
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.edit
import org.json.JSONObject
import java.security.KeyStore
import java.security.MessageDigest
import java.security.UnrecoverableKeyException
import java.util.UUID
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.Mac
import javax.crypto.SecretKey

/** The PIN of the app and what goes with it. [proof] cannot be turned back into the PIN without the key of this device. */
internal data class LockState(
    val salt: String, val proof: String, val digits: Int, val minutes: Int = 1, val fingerprint: Boolean = false,
    val misses: Int = 0, val until: Long = 0,
)

internal interface LockStore {
    fun read(): LockState?
    fun write(value: LockState?)
}

/**
 * Keeps the app closed behind its own PIN. The PIN of the phone does not open it, because the people
 * around the owner often know that one.
 */
internal class AppLock(private val store: LockStore, private val proof: (String) -> String, private val clock: () -> Long) {
    var state by mutableStateOf(store.read())
        private set
    var locked by mutableStateOf(state != null)
        private set
    private var left: Long? = null
    val enabled get() = state != null

    init {
        // The clock starts over with the phone, so a wait saved before that is counted from now.
        state?.let { if (it.until - clock() > pause(it.misses)) save(it.copy(until = clock() + pause(it.misses))) }
    }

    private fun save(value: LockState?) {
        store.write(value)
        state = value
    }

    fun leave() {
        if (enabled && !locked) left = clock()
    }

    fun comeBack() {
        val since = left ?: return
        left = null
        val minutes = state?.minutes ?: return
        if (clock() - since >= minutes * 60_000L) locked = true
    }

    fun unlock() {
        state?.let { if (it.misses > 0) save(it.copy(misses = 0, until = 0)) }
        locked = false
    }

    /** Sets the first PIN or replaces the present one. */
    fun choose(pin: String) {
        val salt = UUID.randomUUID().toString()
        val old = state
        save(LockState(salt, proof(salt + pin), pin.length, old?.minutes ?: 1, old?.fingerprint ?: false))
    }

    fun change(minutes: Int? = null, fingerprint: Boolean? = null) {
        state?.let { save(it.copy(minutes = minutes ?: it.minutes, fingerprint = fingerprint ?: it.fingerprint)) }
    }

    fun remove() {
        save(null)
        locked = false
    }

    /** Milliseconds until the next attempt is accepted. */
    fun wait(): Long = ((state?.until ?: 0) - clock()).coerceAtLeast(0)

    fun check(pin: String): Boolean {
        val now = state ?: return true
        if (wait() > 0) return false
        val right = runCatching { MessageDigest.isEqual(proof(now.salt + pin).toByteArray(), now.proof.toByteArray()) }.getOrDefault(false)
        val misses = if (right) 0 else now.misses + 1
        if (misses != now.misses) save(now.copy(misses = misses, until = if (misses < FREE_MISSES) 0 else clock() + pause(misses)))
        return right
    }

    companion object {
        const val SHORTEST = 4
        const val LONGEST = 8
        /** After how many minutes away the app asks for the PIN again. */
        val DELAYS = listOf(0, 1, 5, 15)
        private const val FREE_MISSES = 5

        /** Half a minute after the fifth miss, then twice as long after each one, up to a quarter of an hour. */
        fun pause(misses: Int): Long =
            if (misses < FREE_MISSES) 0 else (30_000L shl (misses - FREE_MISSES).coerceAtMost(5)).coerceAtMost(900_000)

        /** 1111, 1234 and 4321 are the first ones a child tries. */
        fun isEasy(pin: String): Boolean = pin.zipWithNext { a, b -> b - a }.toSet().let { it.size == 1 && it.single() in -1..1 }

        fun on(context: Context) = AppLock(PreferenceLockStore(context), ::keystoreProof, SystemClock::elapsedRealtime)
    }
}

private class PreferenceLockStore(context: Context) : LockStore {
    private val preferences = context.getSharedPreferences("inventario_lock", Context.MODE_PRIVATE)

    override fun read(): LockState? = preferences.getString("lock", null)?.let { raw ->
        val value = JSONObject(raw)
        LockState(value.getString("salt"), value.getString("proof"), value.getInt("digits"), value.getInt("minutes"),
            value.getBoolean("fingerprint"), value.getInt("misses"), value.getLong("until"))
    }

    // Written at once: closing the app must not give the attempts back.
    override fun write(value: LockState?) = preferences.edit(commit = true) {
        if (value == null) remove("lock") else putString("lock", obj(
            "salt" to value.salt, "proof" to value.proof, "digits" to value.digits, "minutes" to value.minutes,
            "fingerprint" to value.fingerprint, "misses" to value.misses, "until" to value.until).toString())
    }
}

private const val KEYSTORE = "AndroidKeyStore"

private fun keystoreProof(text: String): String {
    val alias = "inventario.lock.v1"
    val store = KeyStore.getInstance(KEYSTORE).apply { load(null) }
    val key = store.getKey(alias, null) as? SecretKey ?: KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_HMAC_SHA256, KEYSTORE).run {
        init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_SIGN).build())
        generateKey()
    }
    val mac = Mac.getInstance("HmacSHA256").apply { init(key) }
    return Base64.encodeToString(mac.doFinal(text.toByteArray()), Base64.NO_WRAP)
}

/**
 * Opens the lock with a fingerprint, or with a face the phone counts as secure. The key stops working
 * when a finger or a face is added to the phone, so a new one does not open the app.
 */
@RequiresApi(Build.VERSION_CODES.P)
internal object Fingerprint {
    private const val ALIAS = "inventario.fingerprint.v1"

    /** False when the phone has no enrolled fingerprint. */
    fun prepare(): Boolean = runCatching {
        KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE).run {
            init(KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_CBC).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_PKCS7)
                .setUserAuthenticationRequired(true).setInvalidatedByBiometricEnrollment(true).build())
            generateKey()
        }
    }.isSuccess

    /** Null when the fingerprints of the phone have changed since [prepare]. Throws when the key store does not answer. */
    fun cipher(): Cipher? = try {
        (KeyStore.getInstance(KEYSTORE).apply { load(null) }.getKey(ALIAS, null) as? SecretKey)?.let { key ->
            Cipher.getInstance("AES/CBC/PKCS7Padding").apply { init(Cipher.ENCRYPT_MODE, key) }
        }
    } catch (_: KeyPermanentlyInvalidatedException) {
        null
    } catch (_: UnrecoverableKeyException) {
        null
    }

    /** [failed] gets the reason the system gives, or null when the owner closed the prompt. */
    fun ask(activity: Activity, cipher: Cipher, cancel: CancellationSignal, opened: () -> Unit, failed: (String?) -> Unit) {
        val executor = activity.mainExecutor
        BiometricPrompt.Builder(activity).setTitle(activity.getString(R.string.lock_title))
            .setNegativeButton(activity.getString(R.string.lock_use_pin), executor) { _, _ -> failed(null) }
            .build().authenticate(BiometricPrompt.CryptoObject(cipher), cancel, executor, object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                    // Only a real match lets the key work.
                    if (runCatching { result.cryptoObject!!.cipher!!.doFinal(byteArrayOf(1)) }.isSuccess) opened() else failed(null)
                }

                override fun onAuthenticationError(code: Int, text: CharSequence?) {
                    val closed = code == BiometricPrompt.BIOMETRIC_ERROR_USER_CANCELED || code == BiometricPrompt.BIOMETRIC_ERROR_CANCELED
                    failed(text?.toString().takeUnless { closed })
                }
            })
    }
}
