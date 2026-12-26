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

/** What a server offers besides the password. An older one cannot connect a provider to an open account from the app. */
internal data class SignInOptions(val providers: List<SignInProvider>, val canLink: Boolean)

internal sealed interface MobileSignInStatus {
    data object Idle : MobileSignInStatus
    data object Waiting : MobileSignInStatus
    data object Exchanging : MobileSignInStatus
    data class Failed(val failure: Failure) : MobileSignInStatus
    data class Challenge(val connection: Connection, val token: String) : MobileSignInStatus
    data class Linked(val provider: SignInProvider) : MobileSignInStatus
}

internal sealed interface MobileReturn {
    data class Grant(val value: String) : MobileReturn
    data class Error(val failure: Failure) : MobileReturn
}

private const val returnPath = "/oauth2redirect"
private const val serverMarker = "h1-"
private const val browserTimeoutMillis = 5 * 60 * 1000L
private val proofCharacters = Regex("[A-Za-z0-9_-]+")
private val random = SecureRandom()

private fun encodeProof(value: ByteArray): String = Base64.getUrlEncoder().withoutPadding().encodeToString(value)
private fun randomProof(): String = encodeProof(ByteArray(32).also(random::nextBytes))
private fun digest(text: String): String = encodeProof(MessageDigest.getInstance("SHA-256").digest(text.toByteArray(StandardCharsets.US_ASCII)))

/**
 * What a grant of [server] starts with: the marker and the SHA-256 of the host. The host is in lower case and in punycode, without a port
 * and a dot at the end, and an IPv6 address is in its short form and without brackets. [HttpUrl] does all of it but the dot. The server has
 * the same rule in go/services/oauth/mobile_host.go.
 */
private fun serverMark(server: Endpoint): String = serverMarker + digest(server.base.host.removeSuffix("."))

/**
 * What the [address] says with which the browser comes back, or null when it does not belong to the attempt. A sign-in finishes only at the
 * server it was started on, so a grant that names another one than [server] is a failure. An older server makes grants that name none.
 */
internal fun parseMobileReturn(address: String, expectedState: String?, server: Endpoint): MobileReturn? {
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
    query["grant"]?.let { grant ->
        if (grant.length !in 1..7000 || !proofCharacters.matches(grant)) return null
        val ours = !grant.startsWith(serverMarker) || grant.startsWith(serverMark(server))
        return if (ours) MobileReturn.Grant(grant) else MobileReturn.Error(Failure.SsoExpired)
    }
    return when (query["error"]) {
        "canceled" -> MobileReturn.Error(Failure.SsoCanceled)
        "provider_unavailable" -> MobileReturn.Error(Failure.SsoUnavailable)
        else -> null
    }
}

// One app-owned attempt survives activity recreation and is bound to the
// connection and the account that opened the browser. The verifier stays in memory.
// With [linking], it connects the provider to the open account instead of signing in.
internal class MobileSignIn(
    private val connections: Connections, private val linking: Boolean = false,
    private val scope: CoroutineScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate),
) {
    private class Pending(
        val connection: Connection, val account: String?, val provider: SignInProvider, val verifier: String, val state: String,
    ) {
        fun belongsTo(active: Active) = active.connection === connection && active.account?.id == account
    }

    private val progress = MutableStateFlow<MobileSignInStatus>(MobileSignInStatus.Idle)
    val status = progress.asStateFlow()
    private var pending: Pending? = null
    private var timeout: Job? = null

    /** False when the screen that shows the result is gone. */
    private var watched = true

    private fun active() = connections.active.value?.takeIf { (it.account != null) == linking }

    fun start(connection: Connection, provider: SignInProvider, openBrowser: (HttpUrl) -> Unit) {
        val active = active()?.takeIf { it.connection === connection } ?: return
        if (progress.value == MobileSignInStatus.Exchanging || pending?.belongsTo(active) == true) return
        finish()
        val attempt = Pending(connection, active.account?.id, provider, randomProof(), randomProof())
        val challenge = digest(attempt.verifier)
        val address = connection.endpoint.api("auth", "oauth", "mobile", provider.name, "start")
            .newBuilder().addQueryParameter("code_challenge", challenge)
            .addQueryParameter("state", attempt.state)
            .apply { if (BuildConfig.DEBUG) addQueryParameter("client", "debug") }
            .apply { if (linking) addQueryParameter("purpose", "link") }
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
        val active = active() ?: return
        val attempt = pending
        if (attempt == null) {
            if (!linking && progress.value == MobileSignInStatus.Idle && parseMobileReturn(address, null, active.connection.endpoint) != null) {
                finish(MobileSignInStatus.Failed(Failure.SsoExpired))
            }
            return
        }
        if (!attempt.belongsTo(active)) {
            finish()
            return
        }
        val result = parseMobileReturn(address, attempt.state, attempt.connection.endpoint) ?: return
        when (result) {
            is MobileReturn.Error -> finish(MobileSignInStatus.Failed(result.failure))
            is MobileReturn.Grant -> {
                finish(MobileSignInStatus.Exchanging)
                scope.launch {
                    try {
                        if (linking) {
                            attempt.connection.linkProvider(result.value, attempt.verifier)
                            report(attempt, MobileSignInStatus.Linked(attempt.provider))
                            return@launch
                        }
                        val login = attempt.connection.exchangeSignIn(result.value, attempt.verifier)
                        report(attempt, when (login) {
                            is LoginResult.Accepted, LoginResult.Declined -> MobileSignInStatus.Idle
                            is LoginResult.Challenge -> MobileSignInStatus.Challenge(attempt.connection, login.token)
                        })
                    } catch (e: CancellationException) {
                        finish()
                        throw e
                    } catch (e: Exception) {
                        report(attempt, MobileSignInStatus.Failed(e.toFailure()))
                    }
                }
            }
        }
    }

    fun cancel() {
        if (progress.value != MobileSignInStatus.Exchanging) finish()
    }

    /** A screen that shows the result is open. */
    fun watch() { watched = true }

    /** The screen is gone. An open browser can still come back, and what the server is finishing ends without a message. */
    fun leave() {
        watched = false
        if (pending == null) cancel()
    }

    // The result says nothing to another account or server, or to a screen opened later.
    private fun report(attempt: Pending, result: MobileSignInStatus) =
        finish(if (watched && active()?.let(attempt::belongsTo) == true) result else MobileSignInStatus.Idle)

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
