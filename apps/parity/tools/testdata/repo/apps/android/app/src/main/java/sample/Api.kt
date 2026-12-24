package sample

class Endpoint(private val base: HttpUrl) {
    fun api(vararg segments: String, query: Map<String, String> = emptyMap()): HttpUrl = base.newBuilder().apply {
        segments.forEach(::addPathSegment)
    }.build()
}

class Connection(val endpoint: Endpoint) {
    private val client = OkHttpClient()

    suspend fun request(vararg segments: String, method: String = "GET", body: JSONObject? = null) =
        json(endpoint.api(*segments), method, body)

    suspend fun upload(file: File, vararg path: String) = json(endpoint.api(*path), "POST", file)
}

class InventoryApi(val connection: Connection) {
    suspend fun call(vararg path: String, method: String = "GET", body: JSONObject? = null): JSONObject =
        connection.request(*path, method = method, body = body)
}

/** Creates the record without an id and changes the one with it. */
suspend fun InventoryApi.save(id: String?, fields: JSONObject, vararg path: String) =
    if (id == null) call(*path, method = "POST", body = fields)
    else call(*path, id, method = "PATCH", body = fields)

suspend fun InventoryApi.remove(vararg path: String) { call(*path, method = "DELETE") }

@Composable
fun Settings(api: InventoryApi, path: Array<String>, title: String) {
    val settings = rememberLoaded { api.call(*path) }
}
