package uk.vojt.denis.inventario

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.browser.customtabs.CustomTabsClient
import androidx.browser.customtabs.CustomTabsIntent
import androidx.core.net.toUri
import okhttp3.HttpUrl
import java.net.URI
import java.nio.charset.StandardCharsets
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.Base64
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

internal data class SignInProvider(val name: String, val label: String)

internal sealed interface MobileSignInStatus {
    data object Idle : MobileSignInStatus
    data object Waiting : MobileSignInStatus
    data object Exchanging : MobileSignInStatus
    data class Failed(val failure: Failure) : MobileSignInStatus
    data class Challenge(val connection: Connection, val token: String) : MobileSignInStatus
}

internal sealed interface MobileReturn {
    data class Grant(val value: String) : MobileReturn
    data class Error(val failure: Failure) : MobileReturn
}

private const val returnPath = "/oauth2redirect"
private const val browserTimeoutMillis = 5 * 60 * 1000L
private val proofCharacters = Regex("[A-Za-z0-9_-]+")
private val random = SecureRandom()

private fun encodeProof(value: ByteArray): String = Base64.getUrlEncoder().withoutPadding().encodeToString(value)
private fun randomProof(): String = encodeProof(ByteArray(32).also(random::nextBytes))

internal fun parseMobileReturn(address: String, expectedState: String?): MobileReturn? {
    if (address.length > 8192) return null
    val uri = runCatching { URI(address) }.getOrNull() ?: return null
    if (uri.scheme != BuildConfig.APPLICATION_ID || uri.rawSchemeSpecificPart.startsWith("//") ||
        uri.rawPath != returnPath || uri.rawFragment != null
    ) return null
    val pairs = uri.rawQuery?.split('&')?.map { it.split('=', limit = 2) } ?: return null
    if (pairs.size != 2 || pairs.any { it.size != 2 }) return null
    val query = pairs.associate { it[0] to it[1] }
    val state = query["state"] ?: return null
    if (expectedState != null && state != expectedState) return null
    if (expectedState == null && (state.length != 43 || !proofCharacters.matches(state))) return null
    query["grant"]?.let {
        return it.takeIf { grant -> grant.length in 1..7000 && proofCharacters.matches(grant) }
            ?.let(MobileReturn::Grant)
    }
    return when (query["error"]) {
        "canceled" -> MobileReturn.Error(Failure.SsoCanceled)
        "provider_unavailable" -> MobileReturn.Error(Failure.SsoUnavailable)
        else -> null
    }
}

// One app-owned attempt survives activity recreation and is bound to the
// connection that opened the browser. The verifier stays in memory.
internal class MobileSignIn(private val connections: Connections) {
    private class Pending(val connection: Connection, val verifier: String, val state: String)

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val progress = MutableStateFlow<MobileSignInStatus>(MobileSignInStatus.Idle)
    val status = progress.asStateFlow()
    private var pending: Pending? = null
    private var timeout: Job? = null

    fun start(connection: Connection, provider: SignInProvider, openBrowser: (HttpUrl) -> Unit) {
        if (progress.value == MobileSignInStatus.Exchanging || pending != null ||
            connections.active.value?.connection !== connection
        ) return
        val attempt = Pending(connection, randomProof(), randomProof())
        val challenge = encodeProof(MessageDigest.getInstance("SHA-256")
            .digest(attempt.verifier.toByteArray(StandardCharsets.US_ASCII)))
        val address = connection.endpoint.api("auth", "oauth", "mobile", provider.name, "start")
            .newBuilder().addQueryParameter("code_challenge", challenge)
            .addQueryParameter("state", attempt.state)
            .apply { if (BuildConfig.DEBUG) addQueryParameter("client", "debug") }
            .build()
        pending = attempt
        progress.value = MobileSignInStatus.Waiting
        try {
            openBrowser(address)
            timeout = scope.launch {
                delay(browserTimeoutMillis)
                finish(MobileSignInStatus.Failed(Failure.SsoExpired))
            }
        } catch (_: ActivityNotFoundException) {
            finish(MobileSignInStatus.Failed(Failure.SsoBrowser))
        }
    }

    fun accept(address: String) {
        val active = connections.active.value ?: return
        if (active.account != null) return
        val attempt = pending
        if (attempt == null) {
            if (progress.value == MobileSignInStatus.Idle && parseMobileReturn(address, null) != null) {
                finish(MobileSignInStatus.Failed(Failure.SsoExpired))
            }
            return
        }
        if (active.connection !== attempt.connection) {
            finish()
            return
        }
        val result = parseMobileReturn(address, attempt.state) ?: return
        when (result) {
            is MobileReturn.Error -> finish(MobileSignInStatus.Failed(result.failure))
            is MobileReturn.Grant -> {
                finish(MobileSignInStatus.Exchanging)
                scope.launch {
                    try {
                        val login = attempt.connection.exchangeSignIn(result.value, attempt.verifier)
                        finish(when (login) {
                            is LoginResult.Accepted -> MobileSignInStatus.Idle
                            is LoginResult.Challenge -> if (connections.active.value?.connection === attempt.connection) {
                                MobileSignInStatus.Challenge(attempt.connection, login.token)
                            } else MobileSignInStatus.Idle
                        })
                    } catch (e: CancellationException) {
                        finish()
                        throw e
                    } catch (e: Exception) {
                        finish(MobileSignInStatus.Failed(e.toFailure()))
                    }
                }
            }
        }
    }

    fun cancel() {
        if (progress.value != MobileSignInStatus.Exchanging) finish()
    }

    private fun finish(result: MobileSignInStatus = MobileSignInStatus.Idle) {
        pending = null
        timeout?.cancel()
        timeout = null
        progress.value = result
    }
}

internal fun openSignInBrowser(context: Context, address: HttpUrl) {
    val uri = address.toString().toUri()
    val browser = CustomTabsClient.getPackageName(context, emptyList())
    if (browser != null) {
        val tab = CustomTabsIntent.Builder().setShowTitle(true).build()
        tab.intent.setPackage(browser)
        tab.launchUrl(context, uri)
    } else {
        // Resolve against a generic web intent so App Links for this server
        // can't substitute an app for the external browser.
        context.startActivity(Intent(Intent.ACTION_VIEW, uri).apply {
            selector = Intent(Intent.ACTION_VIEW, "https://".toUri())
                .addCategory(Intent.CATEGORY_BROWSABLE)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        })
    }
}
