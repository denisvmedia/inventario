package uk.vojt.denis.inventario

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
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
import kotlin.coroutines.resumeWithException
import kotlin.coroutines.resume

internal enum class Failure {
    InvalidAddress, Network, Certificate, Unexpected, Credentials, Expired, Forbidden, RateLimited,
    Missing, Conflict, InvalidFields, TooLarge, Storage, Camera, Label,
    SsoCanceled, SsoUnavailable, SsoExpired, SsoBrowser, SsoLinkRequired, SsoPendingApproval, SsoTaken, SsoSecondAccount,
    ExportChanged, BatchChanged, ScanUnavailable, ScanFailed, LastSignIn,
    LastOwner, LastMember, WrongSlug, OperatorTwoStep, OperatorRole, SlugTaken, DomainTaken, DomainReserved, OwnAddress,
    OwnAccount, OperatorAccount, UserBlocked, TenantStopped, SettingsChanged, WrongCode,
}
internal class AppError(val failure: Failure) : IOException()

/** The reasons a server names itself. For the others the HTTP status has to do. */
private val refusals = mapOf(
    "group.last_owner" to Failure.LastOwner, "group.last_member" to Failure.LastMember,
    "backoffice.mfa_not_implemented" to Failure.OperatorTwoStep, "admin.role_required" to Failure.OperatorRole,
    "tenant.slug_taken" to Failure.SlugTaken, "tenant.domain_taken" to Failure.DomainTaken,
    "tenant.domain_reserved" to Failure.DomainReserved, "admin.tenant.serves_this_host" to Failure.OwnAddress,
    "admin.block.self_blocked" to Failure.OwnAccount, "admin.block.admin_requires_force" to Failure.OperatorAccount,
    "admin.impersonate.target_is_admin" to Failure.OperatorAccount, "admin.impersonate.target_blocked" to Failure.UserBlocked,
    "tenant.not_active" to Failure.TenantStopped, "admin.tenant.ai_vision_conflict" to Failure.SettingsChanged,
)

/** What an answer with this HTTP [status] means. The code in its [body] says more than the status. */
internal fun refusal(status: Int, body: String): Failure {
    val reason = runCatching {
        val answer = JSONObject(body)
        (answer.optJSONArray("errors")?.optJSONObject(0) ?: answer).text("code")
    }.getOrNull()
    return refusals[reason] ?: when (status) {
        400, 422 -> Failure.InvalidFields
        401 -> Failure.Credentials
        403 -> Failure.Forbidden
        404 -> Failure.Missing
        409 -> Failure.Conflict
        413 -> Failure.TooLarge
        429 -> Failure.RateLimited
        else -> Failure.Unexpected
    }
}

/** The server keeps its operators apart from the users of the inventories, with a sign-in of their own. */
internal enum class Plane(val cookie: String, vararg val path: String) {
    Inventory("refresh_token", "auth"),
    Operator("backoffice_refresh_token", "backoffice", "auth"),
}

/**
 * An empty [refresh] marks a session that the server does not renew. All sessions of one sign-in have the same [signIn]: a renewed
 * one takes it over from the one before.
 */
internal class Session(
    val user: Account,
    val access: String,
    val refresh: String,
    val csrf: String,
    val expiresAt: Long,
    val signIn: Any = Any(),
)
internal sealed interface LoginResult {
    data class Accepted(val session: Session) : LoginResult
    data class Challenge(val token: String) : LoginResult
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
) {
    private val lock = Any()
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
    @Volatile private var signingOut = false
    @Volatile private var session = initialSession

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
        } catch (_: AppError) {
            throw AppError(Failure.Unexpected)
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

    suspend fun exchangeSignIn(grant: String, verifier: String): LoginResult {
        val url = endpoint.api("auth", "oauth", "mobile", "exchange")
        val body = obj("grant" to grant, "code_verifier" to verifier).body()
        val payload = send(request(url, "POST", body, auth = null, access = false)) { response ->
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
        return loginResult(payload)
    }

    private suspend fun authenticate(vararg path: String, data: JSONObject): LoginResult =
        loginResult(json(endpoint.api(*plane.path, *path), "POST", data.body()))

    private fun loginResult(payload: Payload): LoginResult {
        if (payload.json.optBoolean("mfa_required")) return LoginResult.Challenge(payload.json.getString("mfa_token"))
        return LoginResult.Accepted(decodeSession(payload).also { replaceSession(it) })
    }

    private fun decodeSession(payload: Payload, signIn: Any = Any()): Session {
        val data = payload.json
        val refresh = payload.cookies.lastOrNull {
            it.name == plane.cookie && it.expiresAt > now() && it.value.isNotBlank() && it.domain == endpoint.base.host
        }?.value ?: throw AppError(Failure.Unexpected)
        return Session(Wire.account(data.getJSONObject("user")), data.getString("access_token"), refresh,
            if (plane == Plane.Inventory) data.getString("csrf_token") else "", now() + data.getLong("expires_in") * 1000, signIn)
    }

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
        refreshLock.withLock {
            val current = session ?: return
            // parity-ops: POST /auth/logout, POST /backoffice/auth/logout
            json(endpoint.api(*plane.path, "logout"), "POST", emptyBody, current)
        }
    }

    /** The session for a new call. */
    private fun current(): Session {
        if (signingOut) throw CancellationException()
        return session ?: throw AppError(Failure.Expired)
    }

    /**
     * What the session [old] has become, because another call can have renewed it. Once it is over, somebody else can sign in on
     * this connection. Their session is not for an earlier call.
     */
    private fun following(old: Session): Session =
        current().takeIf { it.signIn === old.signIn } ?: throw AppError(Failure.Expired)

    private suspend fun refresh(old: Session): Session = refreshLock.withLock {
        val active = following(old)
        if (active !== old) return@withLock active
        if (old.refresh.isEmpty()) {
            replaceSession(null, refreshed = true)
            throw AppError(Failure.Expired)
        }
        // The server can consume the old token even if the initiating screen goes away.
        withContext(NonCancellable) {
            refreshStarting(this@Connection)
            val sending = Sending()
            val http = client.newBuilder().eventListener(sending).build()
            val rotated = try {
                // parity-ops: POST /auth/refresh, POST /backoffice/auth/refresh
                decodeSession(json(endpoint.api(*plane.path, "refresh"), "POST", refreshBody, old, access = false, http = http), old.signIn)
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                // Without a connection nothing was sent, so the old token is still good.
                if (error is IOException && error !is AppError && !sending.started) {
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

    private suspend fun <T> authorized(work: suspend (Session) -> T): T {
        val current = current()
        val valid = if (current.expiresAt - now() < 15_000) refresh(current) else current
        if (signingOut) throw CancellationException()
        return try {
            work(valid)
        } catch (error: AppError) {
            if (error.failure != Failure.Credentials) throw error
            work(refresh(valid))
        }
    }

    suspend fun api(
        vararg segments: String,
        method: String = "GET",
        body: JSONObject? = null,
        query: Map<String, String> = emptyMap(),
        repeatedQuery: List<Pair<String, String>> = emptyList(),
    ): JSONObject =
        authorized { auth ->
            val url = endpoint.api(*segments).newBuilder().apply {
                query.forEach { (key, value) -> addQueryParameter(key, value) }
                repeatedQuery.forEach { (key, value) -> addQueryParameter(key, value) }
            }.build()
            json(url, method, body?.body() ?: if (method == "GET") null else emptyBody, auth).json
        }

    /** [begin] runs on another thread right before the file leaves this phone. */
    suspend fun upload(group: String, file: File, name: String, mime: String, begin: () -> Unit = {}): Attachment = authorized { auth ->
        val body = MultipartBody.Builder().setType(MultipartBody.FORM)
            .addFormDataPart("file", name, file.asRequestBody(mime.toMediaType())).build()
        val http = transfers.newBuilder().eventListener(Sending(begin)).build()
        Wire.file(json(endpoint.api("g", group, "uploads", "file"), "POST", body, auth, http = http).json)
    }

    /** Sends one file to an endpoint outside the file store of an inventory. */
    suspend fun send(file: File, name: String, mime: String, field: String, vararg path: String): JSONObject = authorized { auth ->
        val body = MultipartBody.Builder().setType(MultipartBody.FORM)
            .addFormDataPart(field, name, file.asRequestBody(mime.toMediaType())).build()
        json(endpoint.api(*path), "POST", body, auth, http = transfers).json
    }

    /** Reads a file at an address the server gave out. The address must be on the same server. */
    suspend fun <T> fetch(address: String, read: (Response) -> T): T = authorized { auth ->
        // parity-ops: GET /files/download/files/{fileID}, GET /data-exports/{id}
        val url = endpoint.base.resolve(address)?.takeIf(endpoint::owns) ?: throw AppError(Failure.Unexpected)
        send(request(url, "GET", null, auth, access = "sig" !in url.queryParameterNames), transfers) {
            requireSuccess(it)
            read(it)
        }
    }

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

    suspend fun <T> download(
        group: String, file: Attachment, thumbnail: Boolean, wide: Boolean = false, read: (Response) -> T,
    ): T? {
        val auth = session ?: throw AppError(Failure.Expired)
        if (signingOut) throw CancellationException()
        val listed = file.urls?.address(thumbnail, wide).orEmpty()
        if (listed.isNotBlank()) {
            try {
                return readDownload(listed, auth, thumbnailOnly = thumbnail, read = read)
            } catch (error: AppError) {
                if (error.failure != Failure.Credentials) throw error
            }
        }
        val fresh = authorized { current -> fileLinks(group, file.id, current) }
            ?.let(Wire::attachmentUrls)?.address(thumbnail, wide).orEmpty()
        val current = session ?: throw AppError(Failure.Expired)
        if (signingOut) throw CancellationException()
        if (fresh.isBlank()) {
            if (thumbnail) return null
            throw AppError(Failure.Missing)
        }
        return readDownload(fresh, current, thumbnailOnly = thumbnail, read = read)
    }

    suspend fun <T> downloadCover(group: String, cover: ItemCover, size: CoverSize, read: (Response) -> T): T? {
        val auth = session ?: throw AppError(Failure.Expired)
        if (signingOut) throw CancellationException()
        val address = cover.preview(size)
        try {
            return readDownload(address, auth, thumbnailOnly = true, read = read)
        } catch (error: AppError) {
            if (error.failure != Failure.Credentials) throw error
        }
        // Cover URLs can expire independently of the current sign-in session.
        val sizes = authorized { current -> fileLinks(group, cover.fileId, current)?.optJSONObject("thumbnails") }
            ?: return null
        val preview = ItemCover(cover.fileId, sizes.text("small"), sizes.text("medium"), sizes.text("large")).preview(size)
        val current = session ?: throw AppError(Failure.Expired)
        return if (preview.isBlank() || signingOut) null
        else readDownload(preview, current, thumbnailOnly = true, read = read)
    }

    // The read endpoint issues links for every member who can see the file, including viewers.
    private suspend fun fileLinks(group: String, id: String, auth: Session): JSONObject? =
        json(endpoint.api("g", group, "files", id), "GET", auth = auth).json
            .optJSONObject("meta")?.optJSONObject("signed_urls")?.optJSONObject(id)

    private suspend fun <T> readDownload(
        address: String, auth: Session, thumbnailOnly: Boolean = false, read: (Response) -> T,
    ): T {
        // parity-ops: GET /files/download/files/{fileID}, GET /files/download/thumbnails/{fileID}/{size}
        val url = endpoint.download(address) ?: throw AppError(Failure.Unexpected)
        if (thumbnailOnly && url.pathSegments.getOrNull(endpoint.base.pathSize + 2) != "thumbnails") {
            throw AppError(Failure.Unexpected)
        }
        return send(request(url, "GET", null, auth, access = false), transfers) {
            requireSuccess(it)
            read(it)
        }
    }

    private fun requireSuccess(response: Response) {
        if (response.isSuccessful) return
        throw AppError(refusal(response.code, runCatching { response.peekBody(16_384).string() }.getOrDefault("")))
    }
}
