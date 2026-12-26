package uk.vojt.denis.inventario

import androidx.compose.runtime.mutableStateOf
import java.util.concurrent.CountDownLatch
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

    /** Has one item on each of two pages, and both are lent out. The first marks of the first item wait for [secondPage]. */
    private class TwoPages : Dispatcher() {
        val secondPage = CountDownLatch(1)

        override fun dispatch(request: RecordedRequest): MockResponse {
            val url = request.requestUrl!!
            val ids = url.queryParameterValues("commodity_id")
            return when {
                "counts" in url.pathSegments -> {
                    if ("first" in ids) secondPage.await(5, TimeUnit.SECONDS)
                    response("{\"data\":{${ids.joinToString { "\"$it\":1" }}}}")
                }
                url.queryParameter("page") == "2" ->
                    response("""{"data":[{"id":"second","attributes":{"name":"Drill"}}],"meta":{"commodities":2,"total_pages":2}}""")
                else -> response("""{"data":[{"id":"first","attributes":{"name":"Saw"}}],"meta":{"commodities":2,"total_pages":2}}""")
            }
        }
    }

    @Test fun aReloadKeepsTheMarksOfAPageThatHasLoadedMeanwhile() = runBlocking {
        servers { server, _ ->
            val pages = TwoPages()
            server.dispatcher = pages
            val connection = Connection(endpoint(server), session("A"))
            val catalog = Catalog(InventoryApi(connection), "home")
            withTimeout(10_000) {
                val load = launch { catalog.load(CatalogQuery()) }
                while (catalog.rows == null || catalog.loading) delay(20)
                catalog.more()
                assertEquals(setOf("second"), catalog.activity.keys)

                pages.secondPage.countDown()
                load.join()
            }
            assertEquals(mapOf("first" to true, "second" to true), catalog.activity.mapValues { it.value.onLoan })
            connection.close()
        }
    }

    @Test fun theMarksGoWithTheItemsThatLeaveTheList() = runBlocking {
        servers { server, _ ->
            server.dispatcher = object : Dispatcher() {
                override fun dispatch(request: RecordedRequest): MockResponse {
                    val url = request.requestUrl!!
                    val name = url.queryParameter("q") ?: "everything"
                    val ids = url.queryParameterValues("commodity_id")
                    return if ("counts" in url.pathSegments) response("{\"data\":{${ids.joinToString { "\"$it\":1" }}}}")
                    else response("""{"data":[{"id":"$name","attributes":{"name":"$name"}}],"meta":{"commodities":1,"total_pages":1}}""")
                }
            }
            val connection = Connection(endpoint(server), session("A"))
            val catalog = Catalog(InventoryApi(connection), "home")
            withTimeout(10_000) {
                catalog.load(CatalogQuery())
                catalog.load(CatalogQuery(search = "drill"))
            }
            assertEquals(setOf("drill"), catalog.activity.keys)
            connection.close()
        }
    }
}
