package uk.vojt.denis.inventario

import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.*
import androidx.test.ext.junit.runners.AndroidJUnit4
import okhttp3.mockwebserver.MockResponse
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/** The settings of an inventory: what the pages send, and what they say about the answers. */
@RunWith(AndroidJUnit4::class)
internal class InventoryPagesTest : PagesTest() {
    private val home = Group("g1", "home", "Home", "EUR", "owner")
    private val message = SnackbarHostState()
    private var ended = false

    private fun said(text: String) = ui.waitUntil(conditionDescription = "the app says $text", timeoutMillis = 20_000) {
        message.currentSnackbarData?.visuals?.message == text
    }
    private fun ended() = ui.waitUntil(20_000) { ended }
    private fun absent(text: String) = ui.onNode(hasText(text, substring = true)).assertDoesNotExist()
    private fun showSettings(group: Group = home, unsent: Int = 0, changed: () -> Unit = {}) =
        show { InventorySettingsScreen(group, api, message, unsent, {}, {}, changed) { ended = true } }

    @Test fun removingTheUnusedTypesAsksFirstAndNamesThem() {
        val set = "/groups/g1/collection-set"
        answers["GET $set"] = {
            json("""{"data":{"attributes":{"complete":true,"item_types":[
                {"key":"coins","name":"Coins","state":"added","removable":true,"item_type_id":"t1"},
                {"key":"books","name":"Books","state":"own","item_type_id":"t2"}],
                "custom_fields":[{"key":"signed","name":"Signed","state":"added","removable":true,"custom_field_id":"f1"}]}}}""")
        }
        answers["DELETE $set"] = { json("""{"data":{},"meta":{"deleted_item_types":["Coins"],"kept_item_types":[],"kept_custom_fields":["Signed"]}}""") }
        var changes = 0
        show { CollectionScreen(home, api, message, {}) { changes++ } }
        click(text(R.string.collection_remove))
        waitFor(text(R.string.collection_remove_confirmation, "Coins, Signed"))
        assertTrue("nothing is deleted before the answer", asked.isEmpty())

        click("Delete")
        said(text(R.string.collection_kept, "Signed"))
        val (request, body) = asked.single()
        assertEquals("DELETE $set", request)
        assertEquals(listOf("t1"), JSONObject(body).resource().attributes().strings("item_type_ids"))
        assertEquals(listOf("f1"), JSONObject(body).resource().attributes().strings("custom_field_ids"))
        assertEquals(1, changes)
    }

    @Test fun aNameThatAnotherEntryHasDoesNotLookAdded() {
        answers["GET /groups/g1/collection-set"] = {
            json("""{"data":{"attributes":{"complete":true,"item_types":[{"key":"books","name":"Books","state":"added"},
                {"key":"stamps","name":"Stamps","state":"taken","taken_by":"books"},{"key":"art","name":"Art","state":"own"}],
                "custom_fields":[{"key":"signed","name":"Signed","state":"taken"}]}}}""")
        }
        show { CollectionScreen(home, api, message, {}) {} }
        waitFor(text(R.string.collection_taken_type))
        waitFor(text(R.string.collection_taken_field))
        ui.onAllNodes(hasContentDescription(text(R.string.collection_present)), useUnmergedTree = true).assertCountEquals(2)
        absent(text(R.string.collection_remove))
    }

    private val emails = """"notificationsChannelEmail":true,"notificationsWarrantyExpiry":true,"notificationsLoanReminder":true"""

    @Test fun aBlankListOfDaysGoesBackToTheServer() {
        answers["GET /g/home/settings"] = { json("""{$emails,"notificationsWarrantyLeadTimes":[30,7]}""") }
        answers["PATCH /g/home/settings/notifications.warranty_lead_times"] = { json("{$emails}") }
        show { NotificationsScreen(home, several = false, api) {} }
        click(text(R.string.lead_days, "30, 7"))
        waitFor(text(R.string.days_before_list_hint, 5, 365))
        fill("Days before", "")
        click("Save")
        ui.waitUntil(20_000) { ui.onAllNodesWithText(text(R.string.lead_default)).fetchSemanticsNodes().size == 2 }
        assertEquals("null", asked.single().second)
        absent(text(R.string.notify_all_inventories))
    }

    @Test fun aReminderOfALoanComesAtMostSixtyDaysBefore() {
        answers["GET /g/home/settings"] = { json("""{$emails,"notificationsWarrantyLeadTimes":[30]}""") }
        answers["PATCH /g/home/settings/notifications.loan_lead_time"] = { json("""{$emails,"notificationsLoanLeadTime":60}""") }
        show { NotificationsScreen(home, several = true, api) {} }
        waitFor(text(R.string.notify_all_inventories))
        click(text(R.string.lead_default))
        val hint = text(R.string.days_before_hint, 60)
        waitFor(hint)
        fill("Days before", "61")
        click("Save")
        ui.waitForIdle()
        field("Days before").assert(SemanticsMatcher.keyIsDefined(androidx.compose.ui.semantics.SemanticsProperties.Error))
        assertTrue("the server does not take 61", asked.isEmpty())
        fill("Days before", "60")
        click("Save")
        waitFor(text(R.string.lead_days, "60"))
        assertEquals("""{"value":60}""", asked.single().second)
    }

    /** The inventory on the screen is still the one from before the first change. */
    @Test fun aSecondSwitchKeepsTheFirstOne() {
        answers["PUT /groups/g1/hidden-sections"] = {
            val hidden = JSONObject(asked.last().second).resource().attributes().getJSONArray("hidden_sections")
            json("""{"data":{"id":"g1","attributes":{"hidden_sections":$hidden}}}""")
        }
        showSettings()
        for ((turn, section) in listOf(R.string.report_warranty, R.string.section_loans).withIndex()) {
            click(text(section))
            ui.waitUntil(20_000) { asked.size == turn + 1 }
            ui.waitUntil(20_000) { ui.onAllNodes(hasText(text(section)) and isOff() and isEnabled()).fetchSemanticsNodes().isNotEmpty() }
        }
        assertEquals(listOf("warranties", "loans"), JSONObject(asked.last().second).resource().attributes().strings("hidden_sections"))
    }

    @Test fun deletingAnInventoryNeedsItsNameAndThePassword() {
        var group by mutableStateOf(home)
        show { InventorySettingsScreen(group, api, message, unsent = 2, {}, {}, { }) { ended = true } }
        click("Delete inventory")
        waitForTextPart(ui.activity.resources.getQuantityString(R.plurals.unsent_files_deleted, 2, 2))
        waitFor(text(R.string.confirm_name_hint, "Home"))
        fill("Inventory name", "Hone")
        fill("Password", "wrong")
        click("Delete")
        ui.waitForIdle()
        assertTrue("another name is not sent", asked.isEmpty())

        answers["DELETE /groups/g1"] = { json("""{"errors":[{}]}""", 422) }
        fill("Inventory name", "Home")
        click("Delete")
        waitForTextPart(text(R.string.error_wrong_password))
        field("Password").assertTextContains(text(R.string.error_wrong_password))

        answers["GET /groups"] = {
            ui.activity.runOnUiThread { group = home.copy(name = "Flat") }
            json("""{"data":[{"id":"g1","attributes":{"slug":"home","name":"Flat"}}],"meta":{"total_pages":1}}""")
        }
        fill("Password", "secret")
        click("Delete")
        waitForTextPart(text(R.string.confirm_name_hint, "Flat"))
        absent(text(R.string.error_wrong_password))
        assertFalse(ended)

        answers["DELETE /groups/g1"] = { MockResponse().setResponseCode(204) }
        fill("Inventory name", "Flat")
        click("Delete")
        ended()
        assertEquals("Flat", JSONObject(asked.last().second).getString("confirm_word"))
        assertEquals("secret", JSONObject(asked.last().second).getString("password"))
    }

    @Test fun anAccountWithoutAPasswordSetsOneBeforeItDeletesAnInventory() {
        var password = false
        answers["GET /auth/me"] = { json("""{"id":"u1","name":"Member","email":"$EMAIL","has_password":$password}""") }
        answers["POST /auth/change-password"] = { password = true; json("{}") }
        showSettings()
        click("Delete inventory")
        waitFor(text(R.string.delete_needs_password))
        ui.onNode(hasSetTextAction()).assertDoesNotExist()
        click("Change password")
        fill("New password", "Correct-Horse-7")
        click("Change password", last = true)
        said(text(R.string.password_changed))
        ui.waitUntil(20_000) {
            click("Delete inventory")
            ui.waitForIdle()
            ui.onAllNodes(hasSetTextAction()).fetchSemanticsNodes().size == 2
        }
        absent(text(R.string.delete_needs_password))
    }

    @Test fun aRefusedDeletionOfTheAccountAsksToTryAgain() {
        answers["DELETE /auth/me"] = { refused("auth.delete.groups_changed", 409) }
        show { DeleteAccountSheet(api, {}, {}) { ended = true } }
        fill("Password", "secret")
        click("Delete my account")
        waitFor(text(R.string.error_inventories_changed))
        assertFalse(ended)
    }

    @Test fun nobodyJoinsAnInventoryThatIsBeingDeleted() {
        val token = "a".repeat(24)
        answers["GET /invites/$token"] = { json("""{"data":{"attributes":{"group_name":"Cottage","expired":false,"used":false}}}""") }
        show { JoinSheet(api, token, {}) { ended = true } }
        waitFor(text(R.string.invite_to, "Cottage"))
        for ((code, reason) in listOf("group.not_active" to R.string.error_inventory_deleted, "invite.email_mismatch" to R.string.error_invited_address)) {
            answers["POST /invites/$token/accept"] = { refused(code) }
            click("Join")
            waitFor(text(reason))
        }
        assertFalse(ended)
    }

    @Test fun anInvitationIsForOnePersonAndSaysUntilWhen() {
        val end = "2026-12-27T17:45:00Z"
        answers["GET /groups/g1/invites"] = {
            json("""{"data":[{"id":"i1","attributes":{"token":"${"b".repeat(24)}","role":"viewer","invitee_email":"$EMAIL","expires_at":"$end"}}]}""")
        }
        var until = ""
        show {
            until = momentText(end)
            MembersScreen(home, Account("u1", "Member", EMAIL), connection.endpoint, api, message) {}
        }
        waitFor(EMAIL)
        waitFor(text(R.string.invite_details, text(R.string.role_viewer), until))
        assertTrue("$until has the time", until.contains(":45"))
        click("Invite")
        waitFor(text(R.string.invite_once))
    }

    @Test fun anInvitationThatSomebodyElseHasWithdrawnLeavesTheList() {
        val list = "/groups/g1/invites"
        answers["GET $list"] = { json("""{"data":[{"id":"i1","attributes":{"token":"${"b".repeat(24)}","invitee_email":"$EMAIL"}}]}""") }
        answers["DELETE $list/i1"] = { answers -= "GET $list"; json("{}", 404) }
        show { MembersScreen(home, Account("u1", "Member", EMAIL), connection.endpoint, api, message) {} }
        click(EMAIL)
        click(text(R.string.revoke_invite))
        said(text(R.string.invite_revoked))
        ui.waitUntil(20_000) { ui.onAllNodesWithText(EMAIL).fetchSemanticsNodes().isEmpty() }
    }

    @Test fun anOldResultOfTheCurrencyIsShownAgain() {
        val path = "/g/home/currency-migrations"
        answers["POST $path/preview"] = {
            json("""{"data":{"attributes":{"to_currency":"CZK","commodity_count":3,"total_current_before":"10","total_current_after":"250","preview_token":"p"}}}""")
        }
        answers["POST $path"] = { refused("currency_migration.preview_expired", 409) }
        show { CurrencyScreen(home, api, {}) {} }
        fill("New currency", "CZK")
        fill("Exchange rate", "25")
        click("Show the result")
        click("Convert")
        waitFor(text(R.string.error_currency_preview))
        answers["POST $path"] = { refused("currency_migration.daily_cap_reached", 429) }
        click("Show the result")
        click("Convert")
        waitFor(text(R.string.error_currency_limit))
    }

    @Test fun aServerThatChangesNoCurrenciesOffersNoForm() {
        answers["GET /g/home/currency-migrations"] = { refused("currency_migration.feature_disabled", 404) }
        show { CurrencyScreen(home, api, {}) {} }
        waitFor(text(R.string.error_currency_fixed))
        ui.onNode(hasSetTextAction()).assertDoesNotExist()
    }

    @Test fun aCurrencyThatIsBeingChangedOpensItsPage() {
        var opened = ""
        show { InventorySettingsScreen(home.copy(migrating = true), api, message, 0, {}, { opened = it }, {}) {} }
        click(text(R.string.currency_changing))
        assertEquals("currency", opened)
    }

    @Test fun aTaskThatSomebodyElseHasStartedAgainLeavesTheList() {
        val list = "/g/home/failed-jobs"
        answers["GET $list"] = {
            json("""{"data":[{"id":"j1","attributes":{"job_type":"thumbnail","title":"Lamp","error":"broken","retryable":true}}],"meta":{"total":1}}""")
        }
        answers["POST $list/thumbnail/j1/retry"] = { answers -= "GET $list"; json("{}", 404) }
        show { FailedJobsScreen(home, api) {} }
        waitFor("Lamp")
        click("Try again")
        waitFor(text(R.string.failed_jobs_empty))
        absent(text(R.string.error_missing))
    }
}
