package uk.vojt.denis.inventario

import androidx.compose.runtime.mutableStateOf
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.RecordedRequest
import org.junit.Assert.assertEquals
import org.junit.Test

class ItemListTest {
    /** Answers with one item named after the search. The count of the archive for a search takes long. */
    private val items = object : Dispatcher() {
        override fun dispatch(request: RecordedRequest): MockResponse {
            val url = request.requestUrl!!
            val name = url.queryParameter("q") ?: "everything"
            val answer = response("""{"data":[{"id":"$name","attributes":{"name":"$name"}}],"meta":{"commodities":1,"total_pages":1}}""")
            val archive = url.queryParameter("per_page") == "1"
            return if (archive && name != "everything") answer.setHeadersDelay(30, TimeUnit.SECONDS) else answer
        }
    }

    @Test fun aSearchClearedWhileItsCountsLoadBringsTheWholeListBack() = runBlocking {
        servers { server, _ ->
            server.dispatcher = items
            val query = mutableStateOf(CatalogQuery())
            val connection = Connection(endpoint(server), session("A"))
            val list = ItemList(Catalog(InventoryApi(connection), "home"), query)
            fun shown() = list.catalog.rows?.map(Item::name)

            withTimeout(5000) { list.load(0) }
            assertEquals(listOf("everything"), shown())

            query.value = CatalogQuery(search = "drill")
            val search = launch { list.load(0) }
            withTimeout(5000) { while (shown() != listOf("drill")) delay(20) }
            search.cancelAndJoin()

            query.value = CatalogQuery()
            withTimeout(5000) { list.load(0) }
            assertEquals(listOf("everything"), shown())
            connection.close()
        }
    }
}
