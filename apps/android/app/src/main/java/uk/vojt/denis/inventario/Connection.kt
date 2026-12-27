package uk.vojt.denis.inventario

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.merge
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import okhttp3.Call
import okhttp3.Callback
import okhttp3.ConnectionPool
import okhttp3.Cookie
import okhttp3.CookieJar
import okhttp3.EventListener
import okhttp3.HttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.MultipartBody
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Request
import okhttp3.RequestBody
import okhttp3.RequestBody.Companion.asRequestBody
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import okio.BufferedSink
import org.json.JSONException
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.net.SocketTimeoutException
import java.util.concurrent.TimeUnit
import javax.net.ssl.SSLException
import kotlin.coroutines.AbstractCoroutineContextElement
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.resumeWithException
import kotlin.coroutines.resume

internal enum class Failure {
    InvalidAddress, Network, Certificate, Server, Unexpected, Credentials, Expired, Forbidden, RateLimited,
    Missing, Conflict, InvalidFields, TooLarge, FileRefused, PhotoUnreadable, Storage, Camera, Label,
    PasswordShort, PasswordLong, PasswordCommon, PasswordPersonal, PasswordPattern, WrongPassword, RegistrationClosed,
    SoleOwner, OwnsContent, TokenLimit, TokenInventory,
    SsoCanceled, SsoUnavailable, SsoExpired, SsoBrowser, SsoLinkRequired, SsoPendingApproval, SsoTaken, SsoSecondAccount,
    ExportChanged, BatchChanged, ScanUnavailable, ScanFailed, LastSignIn,
    LastOwner, LastMember, OwnerRole, WrongSlug, OperatorTwoStep, OperatorRole, SlugTaken, DomainTaken, DomainReserved, OwnAddress,
    OwnAccount, OperatorAccount, UserBlocked, TenantStopped, SettingsChanged, WrongCode,
    InventoryDeleted, InventoriesChanged, InvitedAddress,
    CurrencyChanging, CurrencyPreview, CurrencyLimit, CurrencyFixed, RestoreRunning,
}
/** [status] is the HTTP status of the answer, or 0 when there is none to tell. */
internal class AppError(val failure: Failure, val status: Int = 0) : IOException()

/** The reasons a server names itself. For the others the HTTP status has to do. */
private val refusals = mapOf(
    "group.last_owner" to Failure.LastOwner, "group.last_member" to Failure.LastMember,
    "group.owner_required" to Failure.OwnerRole, "group.not_active" to Failure.InventoryDeleted,
    "invite.email_mismatch" to Failure.InvitedAddress,
    "validation_password_too_short" to Failure.PasswordShort, "validation_password_too_long" to Failure.PasswordLong,
    "validation_password_common" to Failure.PasswordCommon, "validation_password_personal" to Failure.PasswordPersonal,
    "validation_password_pattern" to Failure.PasswordPattern,
    "auth.delete.invalid_password" to Failure.WrongPassword, "auth.delete.last_owner" to Failure.SoleOwner,
    "auth.delete.owns_content" to Failure.OwnsContent, "auth.delete.groups_changed" to Failure.InventoriesChanged,
    "api_token.invalid_password" to Failure.WrongPassword, "api_token.invalid_mfa_code" to Failure.WrongCode,
    "api_token.limit_reached" to Failure.TokenLimit, "api_token.group_not_allowed" to Failure.TokenInventory,
    "backoffice.mfa_not_implemented" to Failure.OperatorTwoStep, "admin.role_required" to Failure.OperatorRole,
    "tenant.slug_taken" to Failure.SlugTaken, "tenant.domain_taken" to Failure.DomainTaken,
    "tenant.domain_reserved" to Failure.DomainReserved, "admin.tenant.serves_this_host" to Failure.OwnAddress,
    "admin.block.self_blocked" to Failure.OwnAccount, "admin.block.admin_requires_force" to Failure.OperatorAccount,
    "admin.impersonate.target_is_admin" to Failure.OperatorAccount, "admin.impersonate.target_blocked" to Failure.UserBlocked,
    "tenant.not_active" to Failure.TenantStopped, "admin.tenant.ai_vision_conflict" to Failure.SettingsChanged,
    "currency_migration.migration_in_progress" to Failure.CurrencyChanging, "currency_migration.locked" to Failure.CurrencyChanging,
    "currency_migration.preview_expired" to Failure.CurrencyPreview, "currency_migration.state_changed" to Failure.CurrencyPreview,
    "currency_migration.daily_cap_reached" to Failure.CurrencyLimit, "currency_migration.feature_disabled" to Failure.CurrencyFixed,
    "currency_migration.restore_in_progress" to Failure.RestoreRunning,
)

/** What the server says without a code about the two-step sign-in of an account. With 401 the same texts are about a sign-in. */
private val plainRefusals = mapOf("Invalid credentials" to Failure.WrongPassword, "Invalid code" to Failure.WrongCode)

/** How long the app waits for the server to end a session, in milliseconds. */
internal const val SIGN_OUT_WAIT = 2500L

/** What an answer with this HTTP [status] means. The code in its [body] says more than the status. */
internal fun refusal(status: Int, body: String): Failure {
    val reason = runCatching {
        val answer = JSONObject(body)
        (answer.optJSONArray("errors")?.optJSONObject(0) ?: answer).text("code")
    }.getOrNull()
    return refusals[reason] ?: plainRefusals[body.trim()].takeIf { status == 422 } ?: when (status) {
        400, 422 -> Failure.InvalidFields
        401 -> Failure.Credentials
        403 -> Failure.Forbidden
        404 -> Failure.Missing
        409 -> Failure.Conflict
        413 -> Failure.TooLarge
        429 -> Failure.RateLimited
        in 500..599 -> Failure.Server
        else -> Failure.Unexpected
    }
}

/** The server keeps its operators apart from the users of the inventories, with a sign-in of their own. */
internal enum class Plane(val cookie: String, vararg val path: String) {
    Inventory("refresh_token", "auth"),
    Operator("backoffice_refresh_token", "backoffice", "auth"),
}

/** One sign-in, with all sessions that follow from it. As part of a coroutine it says which sign-in the calls belong to. */
internal class SignIn : AbstractCoroutineContextElement(SignIn) {
    companion object Key : CoroutineContext.Key<SignIn>
}

/** An empty [refresh] marks a session that the server does not renew. A renewed session keeps the [signIn] of the one before. */
internal class Session(
    val user: Account,
    val access: String,
    val refresh: String,
    val csrf: String,
    val expiresAt: Long,
    val signIn: SignIn = SignIn(),
)
internal sealed interface LoginResult {
    data class Accepted(val session: Session) : LoginResult
    data class Challenge(val token: String) : LoginResult

    /** The person changed their mind, and nobody is signed in. */
    data object Declined : LoginResult
}

private val jsonType = "application/json".toMediaType()
private fun JSONObject.body() = toString().toRequestBody(jsonType)
private val emptyBody = ByteArray(0).toRequestBody()
private val refreshBody = object : RequestBody() {
    override fun contentType() = null
    override fun contentLength() = 0L
    override fun isOneShot() = true
    override fun writeTo(sink: BufferedSink) = Unit
}

internal fun Throwable.toFailure(): Failure = when (this) {
    is AppError -> failure
    is SSLException -> Failure.Certificate
    is JSONException -> Failure.Unexpected
    is IOException -> Failure.Network
    else -> Failure.Unexpected
}

/** No answer came in time. */
private class Silence(val failure: IOException) : IOException(failure)

/** Knows whether a request has started to leave this phone. [begin] runs right before that. */
private class Sending(private val begin: () -> Unit = {}) : EventListener() {
    @Volatile var started = false
        private set

    override fun requestHeadersStart(call: Call) {
        begin()
        started = true
    }
}

internal class Connection(
    val endpoint: Endpoint,
    initialSession: Session? = null,
    private val sessionChanged: (Connection, Session?, Boolean) -> Unit = { _, _, _ -> },
    private val refreshStarting: (Connection) -> Unit = {},
    private val now: () -> Long = System::currentTimeMillis,
    private val plane: Plane = Plane.Inventory,
    private val firstWait: Long = 10_000,
    private val admits: suspend (Connection, Account) -> Boolean = { _, _ -> true },
) {
    private val lock = Any()
    /** Held while the session is renewed or somebody signs in, so the result of a renewal never meets a newer session. */
    private val refreshLock = Mutex()
    private val client = OkHttpClient.Builder()
        .cookieJar(CookieJar.NO_COOKIES)
        .followRedirects(false)
        .followSslRedirects(false)
        .retryOnConnectionFailure(false)
        .connectTimeout(12, TimeUnit.SECONDS)
        .readTimeout(45, TimeUnit.SECONDS)
        .writeTimeout(60, TimeUnit.SECONDS)
        .callTimeout(3, TimeUnit.MINUTES)
        .build()
    // The length of a transfer depends on the file. It ends when the other side goes silent.
    private val transfers = client.newBuilder().callTimeout(0, TimeUnit.SECONDS).build()
    @Volatile private var closed = false
    /** Whether the session is ending. A question to the person who signs in ends then, too. */
    private val leaving = MutableStateFlow(false)
    private var signingOut by leaving::value
    @Volatile private var session = initialSession

    /**
     * The token for the second step of a sign-in that the app has begun by itself after a new password, or nothing. The sign-in screen asks
     * for the code. The token is only in memory, and the password is not kept.
     */
    val begun = MutableStateFlow("")

    /** Why the last renewal that left the session as it was has failed. */
    @Volatile private var notRenewed: Exception? = null

    fun close() = synchronized(lock) {
        closed = true
        session = null
        client.dispatcher.cancelAll()
        client.connectionPool.evictAll()
    }

    private fun assignSession(value: Session?) = synchronized(lock) {
        if (closed) throw CancellationException()
        session = value
    }

    private fun replaceSession(value: Session?, refreshed: Boolean = false) {
        if (closed) throw CancellationException()
        if (refreshed) assignSession(value)
        sessionChanged(this, value, refreshed)
        if (!refreshed) assignSession(value)
    }

    private data class Payload(val json: JSONObject, val cookies: List<Cookie>)

    /**
     * A kept connection can be dead without a sign of it, for example after the phone slept or left the Wi-Fi. So a read that gets
     * no answer soon is asked one more time, on a new connection and with the usual patience. Only a read is safe to repeat.
     */
    private suspend fun <T> send(request: Request, http: OkHttpClient = client, read: (Response) -> T): T {
        if (request.method != "GET") return ask(request, http, http, read)
        val sending = Sending()
        fun reader() = http.newBuilder().retryOnConnectionFailure(true).eventListener(sending)
        val quick = reader().readTimeout(minOf(firstWait, http.readTimeoutMillis.toLong()), TimeUnit.MILLISECONDS)
            .addNetworkInterceptor { chain ->
                // The short wait is for the start of the answer. HTTP/1 leaves it on the socket, where it would cut off a slow body.
                chain.proceed(chain.request()).also {
                    chain.connection()?.takeIf { it.protocol() == Protocol.HTTP_1_1 }?.socket()?.soTimeout = http.readTimeoutMillis
                }
            }.build()
        return try {
            ask(request, quick, http, read)
        } catch (silence: Silence) {
            // Without a connection nothing was sent, and a second try would only take longer to say so.
            if (!sending.started) throw silence.failure
            ask(request, reader().connectionPool(ConnectionPool(1, 10, TimeUnit.SECONDS))
                .readTimeout(http.readTimeoutMillis.toLong(), TimeUnit.MILLISECONDS).build(), http, read)
        }
    }

    /** [caller] waits for the answer, and [http] knows how long its content may take. */
    private suspend fun <T> ask(
        request: Request, caller: OkHttpClient, http: OkHttpClient, read: (Response) -> T,
    ): T = suspendCancellableCoroutine { result ->
        synchronized(lock) {
            if (closed || !result.isActive) {
                result.cancel()
                return@synchronized
            }
            val call = caller.newCall(request)
            result.invokeOnCancellation { call.cancel() }
            call.enqueue(object : Callback {
                override fun onFailure(call: Call, e: IOException) {
                    if (result.isActive) result.resumeWithException(if (e is SocketTimeoutException && caller !== http) Silence(e) else e)
                }

                override fun onResponse(call: Call, response: Response) {
                    try {
                        response.body.source().timeout().timeout(http.readTimeoutMillis.toLong(), TimeUnit.MILLISECONDS)
                        val value = response.use(read)
                        if (closed) result.cancel()
                        else if (result.isActive) result.resume(value)
                    } catch (error: Exception) {
                        if (result.isActive) result.resumeWithException(error)
                    }
                }
            })
        }
    }

    private fun request(url: HttpUrl, method: String, body: RequestBody?, auth: Session?, access: Boolean): Request {
        if (!endpoint.owns(url)) throw AppError(Failure.Unexpected)
        return Request.Builder().url(url).method(method, body).apply {
            if (auth != null) {
                if (access) header("Authorization", "Bearer ${auth.access}")
                if (auth.refresh.isNotEmpty()) header("Cookie", "${plane.cookie}=${auth.refresh}")
                if (method !in setOf("GET", "HEAD") && auth.csrf.isNotEmpty()) header("X-CSRF-Token", auth.csrf)
                // The server renews an operator's session only for a request that names its own address.
                if (plane == Plane.Operator) header("Origin", endpoint.origin)
            }
        }.build()
    }

    private suspend fun json(
        url: HttpUrl, method: String, body: RequestBody? = null, auth: Session? = null, access: Boolean = true, http: OkHttpClient = client,
    ): Payload = send(request(url, method, body, auth, access).newBuilder().header("Accept", "application/json").build(), http) {
        requireSuccess(it)
        val data = it.body.string().trim()
        // Most answers are objects. A plain list goes under "data", and a bare text carries nothing to read.
        val json = when {
            data.isEmpty() || data == "null" || data.startsWith('"') -> JSONObject()
            data.startsWith('[') -> obj("data" to org.json.JSONArray(data))
            else -> JSONObject(data)
        }
        Payload(json, Cookie.parseAll(url, it.headers))
    }

    suspend fun probe() {
        val response = try {
            json(endpoint.api("feature-flags"), "GET").json
        } catch (error: AppError) {
            // The address can be right although the server, or the proxy in front of it, has a problem.
            throw if (error.failure == Failure.Server) error else AppError(Failure.Unexpected)
        }
        if (response.opt("public_scan") !is Boolean || response.opt("plans") !is Boolean) {
            throw AppError(Failure.Unexpected)
        }
    }

    suspend fun login(email: String, password: String): LoginResult =
        // parity-ops: POST /auth/login, POST /backoffice/auth/login
        authenticate("login", data = obj("email" to email, "password" to password))

    suspend fun verify(token: String, code: String, backup: Boolean): LoginResult = try {
        // parity-ops: POST /auth/login/mfa, POST /backoffice/auth/login/mfa
        authenticate("login", "mfa", data = obj("mfa_token" to token,
            (if (backup) "backup_code" else "totp_code") to code.trim()))
    } catch (error: AppError) {
        throw if (error.failure == Failure.Credentials) AppError(Failure.WrongCode) else error
    }

    /** Requests a person makes before signing in: a new account or a link to reset the password. */
    suspend fun ask(path: String, data: JSONObject): JSONObject = json(endpoint.api(path), "POST", data.body()).json

    suspend fun signInOptions(): SignInOptions {
        val answer = json(endpoint.api("auth", "oauth", "mobile", "providers"), "GET").json
        val providers = answer.getJSONArray("providers")
        return SignInOptions((0 until providers.length()).mapNotNull { index ->
            val provider = providers.getJSONObject(index)
            val name = provider.getString("name")
            val label = provider.getString("display_name")
            if (name in setOf("google", "github", "oidc") && label.isNotBlank()) {
                SignInProvider(name, label)
            } else null
        }.distinctBy { it.name }, answer.optBoolean("can_link"))
    }

    /** Lets the provider that the person signed in with in the browser open this account from now on. */
    suspend fun linkProvider(grant: String, verifier: String) {
        val url = endpoint.api("auth", "oauth", "mobile", "link")
        val body = obj("grant" to grant, "code_verifier" to verifier).body()
        authorized { auth ->
            send(request(url, "POST", body, auth, access = true)) { response ->
                when (response.code) {
                    400 -> throw AppError(Failure.SsoExpired)
                    409 -> throw AppError(
                        if (JSONObject(response.peekBody(16_384).string()).text("error") == "second_account") Failure.SsoSecondAccount
                        else Failure.SsoTaken,
                    )
                }
                requireSuccess(response)
            }
        }
    }

    suspend fun exchangeSignIn(grant: String, verifier: String): LoginResult = signingIn {
        val url = endpoint.api("auth", "oauth", "mobile", "exchange")
        val body = obj("grant" to grant, "code_verifier" to verifier).body()
        send(request(url, "POST", body, auth = null, access = false)) { response ->
            when (response.code) {
                401 -> throw AppError(Failure.SsoExpired)
                403 -> when (runCatching { JSONObject(response.body.string()).optString("error") }.getOrNull()) {
                    "link_required" -> throw AppError(Failure.SsoLinkRequired)
                    "pending_approval" -> throw AppError(Failure.SsoPendingApproval)
                    else -> throw AppError(Failure.Forbidden)
                }
            }
            requireSuccess(response)
            Payload(JSONObject(response.body.string()), Cookie.parseAll(url, response.headers))
        }
    }

    private suspend fun authenticate(vararg path: String, data: JSONObject): LoginResult =
        signingIn { json(endpoint.api(*plane.path, *path), "POST", data.body()) }

    /**
     * Signs in with the answer to [ask]. A change of the password ends every session on the server, and a renewal of the one before
     * would end the new session too. So a renewal that is under way ends first, and a new one waits until the sign-in is over.
     * Inside [inOneSignIn] it goes on from that sign-in, and somebody who has signed in since then stays signed in. The server has ended
     * the session before, so if it wants a code, nobody is signed in until the second step.
     */
    private suspend fun signingIn(ask: suspend () -> Payload): LoginResult = refreshLock.withLock {
        if (signingOut) throw CancellationException()
        val before = currentCoroutineContext()[SignIn]
        if (before != null && session.let { it != null && it.signIn !== before }) return@withLock LoginResult.Declined
        val payload = ask()
        if (payload.json.optBoolean("mfa_required")) {
            val token = payload.json.getString("mfa_token")
            if (before != null) {
                begun.value = token
                if (session != null) replaceSession(null)
            }
            return@withLock LoginResult.Challenge(token)
        }
        val next = decodeSession(payload)
        var kept = false
        try {
            // Nobody signs in any more on a connection that is being left, whatever the answer is.
            val admitted = merge(flow { emit(admits(this@Connection, next.user)) }, leaving.filter { it }.map { false }).first()
            if (!admitted) return@withLock LoginResult.Declined
            replaceSession(next)
            begun.value = ""
            kept = true
            LoginResult.Accepted(next)
        } finally {
            if (!kept) withContext(NonCancellable) { attempt({}) { withTimeoutOrNull(SIGN_OUT_WAIT) { end(next) } } }
        }
    }

    private fun decodeSession(payload: Payload, signIn: SignIn = SignIn()): Session {
        val data = payload.json
        val refresh = payload.cookies.lastOrNull {
            it.name == plane.cookie && it.expiresAt > now() && it.value.isNotBlank() && it.domain == endpoint.base.host
        }?.value ?: throw AppError(Failure.Unexpected)
        return Session(Wire.account(data.getJSONObject("user")), data.getString("access_token"), refresh,
            if (plane == Plane.Inventory) data.getString("csrf_token") else "", now() + data.getLong("expires_in") * 1000, signIn)
    }

    /** The present sign-in, or null when nobody is signed in. */
    val signIn get() = session?.signIn

    /** False once the session is ending or over. */
    val open get() = !closed && !signingOut

    fun beginSignOut(): Boolean = synchronized(lock) {
        if (closed || signingOut) return@synchronized false
        signingOut = true
        true
    }

    fun cancelSignOut() {
        signingOut = false
    }

    suspend fun revokeSession() {
        refreshLock.withLock { end(session ?: return) }
    }

    private suspend fun end(session: Session) {
        // parity-ops: POST /auth/logout, POST /backoffice/auth/logout
        json(endpoint.api(*plane.path, "logout"), "POST", emptyBody, session)
    }

    /** The session for a new call. Inside [inOneSignIn] it is one of that sign-in. */
    private suspend fun current(): Session {
        if (signingOut) throw CancellationException()
        val signIn = currentCoroutineContext()[SignIn]
        return session?.takeIf { signIn == null || it.signIn === signIn } ?: throw AppError(Failure.Expired)
    }

    /** Binds all calls of [work] to the present sign-in. Once it is over they end as expired, also when somebody signs in again. */
    suspend fun <T> inOneSignIn(work: suspend () -> T): T = withContext(current().signIn) { work() }

    /**
     * What the session [old] has become, because another call can have renewed it. Once it is over, somebody else can sign in on
     * this connection. Their session is not for an earlier call.
     */
    private suspend fun following(old: Session): Session =
        current().takeIf { it.signIn === old.signIn } ?: throw AppError(Failure.Expired)

    /** Renews the session [old]. Calls that wait for a renewal share its result, also when it fails and the session stays. */
    private suspend fun refresh(old: Session): Session {
        val earlier = notRenewed
        return refreshLock.withLock {
            val active = following(old)
            if (active !== old) return@withLock active
            notRenewed?.let { if (it !== earlier) throw it }
            renew(old)
        }
    }

    private suspend fun renew(old: Session): Session {
        if (old.refresh.isEmpty()) {
            replaceSession(null, refreshed = true)
            throw AppError(Failure.Expired)
        }
        // The server can consume the old token even if the initiating screen goes away.
        return withContext(NonCancellable) {
            refreshStarting(this@Connection)
            val sending = Sending()
            val http = client.newBuilder().eventListener(sending).build()
            val rotated = try {
                // parity-ops: POST /auth/refresh, POST /backoffice/auth/refresh
                decodeSession(json(endpoint.api(*plane.path, "refresh"), "POST", refreshBody, old, access = false, http = http), old.signIn)
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                // The old token is still good when nothing was sent, or when the server counts the requests and did not read this one.
                val unused = if (error is AppError) error.failure == Failure.RateLimited else error is IOException && !sending.started
                if (unused) {
                    notRenewed = error
                    replaceSession(old, refreshed = true)
                    throw error
                }
                // A missing response cannot tell us whether the old token was consumed.
                replaceSession(null, refreshed = true)
                throw if (error is AppError && error.failure == Failure.Credentials)
                    AppError(Failure.Expired) else error
            }
            // Keep the new token in memory even if saving it fails.
            replaceSession(rotated, refreshed = true)
            rotated
        }
    }

    private suspend fun <T> authorized(start: Session? = null, work: suspend (Session) -> T): T {
        val first = start ?: current()
        val valid = if (first.expiresAt - now() < 15_000) refresh(first) else first
        if (signingOut) throw CancellationException()
        return try {
            work(valid)
        } catch (error: AppError) {
            if (error.failure != Failure.Credentials) throw error
            work(refresh(valid))
        }
    }

    /** [body] is an object, or [JSONObject.NULL] for a request that is a bare null. */
    suspend fun api(
        vararg segments: String,
        method: String = "GET",
        body: Any? = null,
        query: Map<String, String> = emptyMap(),
        repeatedQuery: List<Pair<String, String>> = emptyList(),
    ): JSONObject =
        authorized { auth ->
            val url = endpoint.api(*segments).newBuilder().apply {
                query.forEach { (key, value) -> addQueryParameter(key, value) }
                repeatedQuery.forEach { (key, value) -> addQueryParameter(key, value) }
            }.build()
            json(url, method, body?.toString()?.toRequestBody(jsonType) ?: if (method == "GET") null else emptyBody, auth).json
        }

    /** [begin] runs on another thread right before the file leaves this phone. */
    suspend fun upload(group: String, file: File, name: String, mime: String, begin: () -> Unit = {}): Attachment = authorized { auth ->
        val body = MultipartBody.Builder().setType(MultipartBody.FORM)
            .addFormDataPart("file", name, file.asRequestBody(mime.toMediaType())).build()
        val http = transfers.newBuilder().eventListener(Sending(begin)).build()
        Wire.file(sendingFile { json(endpoint.api("g", group, "uploads", "file"), "POST", body, auth, http = http).json })
    }

    /** Sends one file to an endpoint outside the file store of an inventory. */
    suspend fun send(file: File, name: String, mime: String, field: String, vararg path: String): JSONObject = authorized { auth ->
        val body = MultipartBody.Builder().setType(MultipartBody.FORM)
            .addFormDataPart(field, name, file.asRequestBody(mime.toMediaType())).build()
        sendingFile { json(endpoint.api(*path), "POST", body, auth, http = transfers).json }
    }

    /** For a form that has nothing but a file. When the server calls its values invalid, it means the type of the file. */
    private inline fun sendingFile(send: () -> JSONObject): JSONObject = try { send() } catch (error: AppError) {
        throw if (error.failure == Failure.InvalidFields) AppError(Failure.FileRefused, error.status) else error
    }

    /** Reads a file at an address of the API that needs no signature. */
    suspend fun <T> fetch(vararg path: String, read: (Response) -> T): T =
        authorized { auth -> transfer(endpoint.api(*path), auth, access = true, read) }

    /** Asks the server to describe the products on the photos. Nothing is stored. */
    suspend fun scan(group: String, photos: List<StagedFile>): JSONObject = authorized { auth ->
        val body = MultipartBody.Builder().setType(MultipartBody.FORM).apply {
            photos.forEach { addFormDataPart("photos", it.title, it.file.asRequestBody(it.mime.toMediaType())) }
        }.build()
        val request = request(endpoint.api("g", group, "commodities", "scan"), "POST", body, auth, access = true)
        // Recognition takes longer than any other call.
        val patient = client.newBuilder().readTimeout(2, TimeUnit.MINUTES).build()
        send(request.newBuilder().header("Accept", "application/json").build(), patient) { response ->
            when (response.code) {
                503 -> throw AppError(Failure.ScanUnavailable)
                415, 422, 502, 504 -> throw AppError(Failure.ScanFailed)
            }
            requireSuccess(response)
            JSONObject(response.body.string())
        }
    }

    suspend fun <T : Any> download(
        group: String, file: Attachment, thumbnail: Boolean, wide: Boolean = false, read: (Response) -> T,
    ): T? = signed(file.urls?.address(thumbnail, wide)?.ifBlank { null }, { auth ->
        fileLinks(group, file.id, auth)?.let(Wire::attachmentUrls)?.address(thumbnail, wide)
    }) { link, auth -> readFile(link, auth, thumbnailOnly = thumbnail, read = read) }
        ?: if (thumbnail) null else throw AppError(Failure.Missing)

    suspend fun <T : Any> downloadCover(group: String, cover: ItemCover, size: CoverSize, read: (Response) -> T): T? =
        signed(cover.preview(size), { auth ->
            fileLinks(group, cover.fileId, auth)?.optJSONObject("thumbnails")?.let {
                ItemCover(cover.fileId, it.text("small"), it.text("medium"), it.text("large")).preview(size)
            }
        }) { link, auth -> readFile(link, auth, thumbnailOnly = true, read = read) }

    /** Reads the file of a finished backup. */
    suspend fun <T : Any> downloadBackup(group: String, id: String, read: (Response) -> T): T = signed(null, { auth ->
        json(endpoint.api("g", group, "exports", id, "signed-url"), "GET", auth = auth).json.attributes().text("url")
    }) { link, auth -> readFile(link, auth, read = read) } ?: throw AppError(Failure.Missing)

    /** Reads the archive with the data of the account. */
    suspend fun <T : Any> downloadDataExport(id: String, read: (Response) -> T): T = signed(null, { auth ->
        json(endpoint.api("users", "me", "data-exports", id, "download-url"), "POST", emptyBody, auth).json.text("url")
    }) { link, auth ->
        // parity-ops: GET /data-exports/{id}
        val url = endpoint.download(link, "data-exports") ?: throw AppError(Failure.Unexpected)
        transfer(url, auth, access = false, read)
    } ?: throw AppError(Failure.Missing)

    /**
     * Reads a file at a signed address: at [known] when the app has one already, or at a new one from [ask]. The server ties an
     * address to the refresh token of the session that asks for it. So the same session reads the file, and when the server refuses
     * the address, the app asks for a new one, one time, and does not renew the session. Null means that there is no address.
     */
    private suspend fun <T : Any> signed(
        known: String?, ask: suspend (Session) -> String?, open: suspend (String, Session) -> T,
    ): T? {
        val start = current()
        suspend fun fresh() = authorized(following(start)) { auth -> ask(auth)?.ifBlank { null } to auth }
            // The sign-in can end while the server answers.
            .also { following(start) }
        val (first, auth) = if (known == null) fresh() else known to start
        try {
            return first?.let { open(it, auth) }
        } catch (error: AppError) {
            if (error.failure != Failure.Credentials) throw error
        }
        val (second, later) = fresh()
        return second?.let { open(it, later) }
    }

    // The read endpoint issues links for every member who can see the file, including viewers.
    private suspend fun fileLinks(group: String, id: String, auth: Session): JSONObject? =
        json(endpoint.api("g", group, "files", id), "GET", auth = auth).json
            .optJSONObject("meta")?.optJSONObject("signed_urls")?.optJSONObject(id)

    private suspend fun <T> readFile(link: String, auth: Session, thumbnailOnly: Boolean = false, read: (Response) -> T): T {
        // parity-ops: GET /files/download/files/{fileID}, GET /files/download/thumbnails/{fileID}/{size}
        val url = endpoint.download(link) ?: throw AppError(Failure.Unexpected)
        if (thumbnailOnly && url.pathSegments.getOrNull(endpoint.base.pathSize + 2) != "thumbnails") {
            throw AppError(Failure.Unexpected)
        }
        return transfer(url, auth, access = false, read)
    }

    private suspend fun <T> transfer(url: HttpUrl, auth: Session, access: Boolean, read: (Response) -> T): T =
        send(request(url, "GET", null, auth, access), transfers) {
            requireSuccess(it)
            read(it)
        }

    private fun requireSuccess(response: Response) {
        if (response.isSuccessful) return
        throw AppError(refusal(response.code, runCatching { response.peekBody(16_384).string() }.getOrDefault("")), response.code)
    }
}
