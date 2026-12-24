package uk.vojt.denis.inventario

import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import java.net.URI

@ConsistentCopyVisibility
internal data class Endpoint private constructor(val base: HttpUrl) {
    val display: String get() = base.toString()

    /** The address as people type it. "http://" stays, because such a connection is not private. */
    val label: String get() = display.removePrefix("https://").removeSuffix("/").removeSuffix("/api/v1")
    val origin: String get() = base.newBuilder().encodedPath("/").build().toString().removeSuffix("/")
    private val prefix get() = base.pathSegments.dropLast(2)

    fun api(vararg segments: String): HttpUrl = base.newBuilder().apply {
        segments.forEach { addPathSegment(it) }
    }.build()

    fun site(vararg segments: String): HttpUrl = base.newBuilder().encodedPath("/").apply {
        (prefix + segments).forEach { addPathSegment(it) }
    }.build()

    fun owns(url: HttpUrl): Boolean =
        url.scheme == base.scheme && url.host == base.host && url.port == base.port &&
            url.encodedUsername.isEmpty() && url.encodedPassword.isEmpty()

    /**
     * Whether [url] can be a link that people of this server share. The port tells the servers of one host apart. The scheme does not:
     * the address in the settings of the server can start with http when a proxy adds https.
     */
    fun shares(url: HttpUrl): Boolean =
        url.host == base.host && (url.port == base.port || url.hasDefaultPort() && base.hasDefaultPort())

    private fun HttpUrl.hasDefaultPort() = port == HttpUrl.defaultPort(scheme)

    /**
     * The address behind a [link] to a file that the server gave out, or null when the link leads out of [place]. The files of the
     * inventories have the default one. The server does not know the path that a proxy adds, so a link without a host can lack it.
     */
    fun download(link: String, vararg place: String = arrayOf("files", "download")): HttpUrl? {
        val address = when {
            link.startsWith("/api/v1/") -> display.removeSuffix("/api/v1") + link
            link.startsWith("/") -> origin + link
            else -> link
        }
        val url = address.toHttpUrlOrNull()?.takeIf { owns(it) && it.fragment == null } ?: return null
        val folder = base.pathSegments + place
        val rest = url.pathSegments.drop(folder.size)
        // A proxy can decode a slash before it looks at the path.
        val plain = rest.isNotEmpty() && rest.none { it.isEmpty() || '/' in it || '\\' in it }
        return url.takeIf { plain && it.pathSegments.take(folder.size) == folder }
    }

    fun label(value: String): ItemLabel? {
        val url = value.toHttpUrlOrNull()?.takeIf(::owns) ?: return null
        val parts = url.pathSegments.filter(String::isNotEmpty)
        val route = if (parts.size == 4) parts
        else if (parts.size == prefix.size + 4 && parts.take(prefix.size) == prefix) parts.drop(prefix.size)
        else return null
        val (kind, group, resource, id) = route
        if (kind != "g" || group.isBlank() || id.isBlank() || "/" in group || "/" in id) return null
        return when (resource) {
            "commodities" -> ItemLabel(group, id, area = false)
            "areas" -> ItemLabel(group, id, area = true)
            else -> null
        }
    }

    companion object {
        private val localHosts = setOf("localhost", "10.0.2.2", "127.0.0.1")
        private val scheme = Regex("^[a-zA-Z][a-zA-Z0-9+.-]*://")
        private val pathPart = Regex("[A-Za-z0-9._~-]+")

        fun parse(input: String, allowLocalHttp: Boolean = BuildConfig.DEBUG): Endpoint {
            val text = input.trim()
            require(text.isNotEmpty() && text.none { it.isWhitespace() || it.isISOControl() || it == '\\' })
            val full = if (scheme.containsMatchIn(text)) text else "https://$text"
            val uri = URI.create(full)
            require(uri.rawAuthority != null && uri.rawUserInfo == null && uri.rawQuery == null && uri.rawFragment == null)
            val url = full.toHttpUrlOrNull() ?: throw IllegalArgumentException()
            require(url.isHttps || allowLocalHttp && url.host in localHosts)
            val path = uri.rawPath.trim('/').split('/').filter(String::isNotEmpty)
            require(!uri.rawPath.contains("//") && path.all { pathPart.matches(it) && it !in setOf(".", "..") })
            val api = listOf("api", "v1")
            val prefix = if (path.takeLast(2) == api) path.dropLast(2) else path
            require(prefix.windowed(2).none { it == api })
            return Endpoint(url.newBuilder().encodedPath("/" + (prefix + api).joinToString("/")).build())
        }
    }
}

internal data class ItemLabel(val group: String, val id: String, val area: Boolean)
