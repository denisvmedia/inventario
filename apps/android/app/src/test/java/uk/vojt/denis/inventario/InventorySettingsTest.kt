package uk.vojt.denis.inventario

import kotlinx.coroutines.runBlocking
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** What the settings of an inventory send, and what they make of the answers. */
class InventorySettingsTest {
    private val home = Group("g1", "home", "Buster’s home – 2", "EUR", "owner")

    private fun asking(vararg answers: MockResponse, work: suspend MockWebServer.(InventoryApi) -> Unit) = runBlocking {
        MockWebServer().use { server ->
            answers.forEach(server::enqueue)
            server.work(InventoryApi(Connection(endpoint(server), session("A"))))
        }
    }

    private suspend fun MockWebServer.next(): Pair<String, String> = nextRequest(this).let { "${it.method} ${it.path}" to it.body.readUtf8() }
    private fun refused(status: Int) = MockResponse().setResponseCode(status).setBody("""{"errors":[{}]}""")
    private fun inventories(name: String) = response("""{"data":[{"id":"g1","attributes":{"slug":"home","name":"$name"}}],"meta":{"total_pages":1}}""")

    @Test fun theDaysBeforeAReminderFollowTheLimitsOfTheServer() {
        assertEquals(listOf(30, 7, 1), Lead.Warranties.days(" 30, 7;1  7,"))
        assertEquals(emptyList<Int>(), Lead.Maintenance.days("  "))
        assertEquals(listOf(365), Lead.Maintenance.days("365"))
        assertEquals(listOf(5, 4, 3, 2, 1), Lead.Warranties.days("5 4 3 2 1 5"))
        listOf("366", "0", "-1", "1.5", "a week", "6 5 4 3 2 1").forEach { assertNull(it, Lead.Warranties.days(it)) }
        assertEquals(listOf(60), Lead.Loans.days("60"))
        listOf("61", "3, 1").forEach { assertNull(it, Lead.Loans.days(it)) }
    }

    @Test fun noDaysGoBackToTheServerAsABareNull() = asking(response("{}"), response("{}"), response("{}")) { api ->
        api.saveLead(home, Lead.Warranties, emptyList())
        assertEquals("PATCH /api/v1/g/home/settings/notifications.warranty_lead_times" to "null", next())
        api.saveLead(home, Lead.Maintenance, listOf(30, 7))
        assertEquals("PATCH /api/v1/g/home/settings/notifications.maintenance_lead_times" to """{"value":[30,7]}""", next())
        api.saveLead(home, Lead.Loans, listOf(3))
        assertEquals("PATCH /api/v1/g/home/settings/notifications.loan_lead_time" to """{"value":3}""", next())
    }

    @Test fun onlyWhatNothingUsesIsRemovedFromTheSet() = asking(
        response("""{"data":{},"meta":{"deleted_item_types":[],"kept_item_types":["Coins"],"kept_custom_fields":["Signed"]}}"""),
    ) { api ->
        val set = JSONObject("""{"item_types":[{"name":"Coins","removable":true,"item_type_id":"t1"},{"name":"Books","item_type_id":"t2"},{"name":"Art"}],
            "custom_fields":[{"name":"Signed","removable":true,"custom_field_id":"f1"},{"name":"Condition","removable":false,"custom_field_id":"f2"}]}""")
        assertEquals(listOf("Coins", "Signed"), api.removeUnused(home, set))
        val (request, body) = next()
        assertEquals("DELETE /api/v1/groups/g1/collection-set", request)
        val data = JSONObject(body).resource()
        assertEquals("item_sets", data.text("type"))
        assertEquals(listOf("t1"), data.attributes().strings("item_type_ids"))
        assertEquals(listOf("f1"), data.attributes().strings("custom_field_ids"))
    }

    @Test fun theNextHiddenSectionBeginsWithTheAnswerToTheLastOne() = asking(
        response("""{"data":{"id":"g1","attributes":{"hidden_sections":["loans","upcoming"]}}}"""),
    ) { api ->
        assertEquals(listOf("loans", "upcoming"), api.hideSections(home, listOf("loans")))
        val (request, body) = next()
        assertEquals("PUT /api/v1/groups/g1/hidden-sections", request)
        assertEquals(listOf("loans"), JSONObject(body).resource().attributes().strings("hidden_sections"))
    }

    @Test fun theNameOfAnInventoryCanComeFromAnotherKeyboard() {
        assertTrue(home.hasName("Buster's home - 2 "))
        assertTrue(home.hasName(home.name))
        assertFalse(home.hasName("Buster's home"))
        assertFalse(home.hasName("buster's home - 2"))
    }

    @Test fun anInventoryIsDeletedByItsOwnName() = asking(MockResponse().setResponseCode(204)) { api ->
        api.deleteInventory(home, "secret ")
        val (request, body) = next()
        assertEquals("DELETE /api/v1/groups/g1", request)
        assertEquals(home.name, JSONObject(body).getString("confirm_word"))
        assertEquals("secret ", JSONObject(body).getString("password"))
    }

    @Test fun aRefusedDeletionIsAboutThePasswordUnlessTheNameIsAnother() {
        asking(refused(422), inventories(home.name)) { assertEquals(Failure.WrongPassword, failure { it.deleteInventory(home, "wrong") }) }
        asking(refused(422), refused(503)) { assertEquals(Failure.WrongPassword, failure { it.deleteInventory(home, "wrong") }) }
        asking(refused(422), inventories("New")) { assertEquals(Failure.InvalidFields, failure { it.deleteInventory(home, "secret") }) }
    }

    @Test fun whatSomebodyElseHasDoneAlreadyIsNoFailure() {
        asking(refused(404), refused(404), refused(404)) { api ->
            api.deleteInventory(home, "secret")
            api.leave(home)
            api.retryJob(home, Record("j1", obj("job_type" to "thumbnail")))
            repeat(2) { next() }
            assertEquals("POST /api/v1/g/home/failed-jobs/thumbnail/j1/retry", next().first)
        }
        asking(refused(403)) { assertEquals(Failure.Forbidden, failure { it.leave(home) }) }
    }

    @Test fun allFailedTasksAreRead() {
        fun page(ids: IntRange) = response("""{"data":[${ids.joinToString { """{"id":"j$it","attributes":{"title":"$it"}}""" }}],"meta":{"total":101}}""")
        asking(page(1..100), page(101..101)) { api ->
            assertEquals(List(101) { "j${it + 1}" }, api.failedJobs("home").map(Record::id))
            assertEquals("GET /api/v1/g/home/failed-jobs?page=1&per_page=100", next().first)
            assertEquals("GET /api/v1/g/home/failed-jobs?page=2&per_page=100", next().first)
        }
    }
}
