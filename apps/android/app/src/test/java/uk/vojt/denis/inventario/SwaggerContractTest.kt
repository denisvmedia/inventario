package uk.vojt.denis.inventario

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import java.io.File

class SwaggerContractTest {
    private val swagger = JSONObject(File(System.getProperty("inventario.swagger")!!).readText())
    private val paths = swagger.getJSONObject("paths")
    private val definitions = swagger.getJSONObject("definitions")

    @Test fun operationsPointToTheEnvelopesTheClientDecodes() {
        val scope = "/g/{groupSlug}"
        val operations = listOf(
            listOf("/feature-flags", "get", "200", "apiserver.FeatureFlags"),
            listOf("/auth/login", "post", "200", "apiserver.LoginResponse"),
            listOf("/auth/login/mfa", "post", "200", "apiserver.LoginResponse"),
            listOf("/auth/refresh", "post", "200", "apiserver.LoginResponse"),
            listOf("/groups", "get", "200", "jsonapi.LocationGroupsResponse"),
            listOf("$scope/commodities", "get", "200", "jsonapi.CommoditiesResponse"),
            listOf("$scope/commodities/{commodityID}", "put", "200", "jsonapi.CommodityResponse"),
            listOf("$scope/loans", "get", "200", "jsonapi.CommodityLoanListResponse"),
            listOf("$scope/loans/counts", "get", "200", "jsonapi.CommodityLoanCountsResponse"),
            listOf("$scope/commodities/{commodityID}/loans", "get", "200", "jsonapi.CommodityLoansResponse"),
            listOf("$scope/services", "get", "200", "jsonapi.CommodityServiceListResponse"),
            listOf("$scope/services/counts", "get", "200", "jsonapi.CommodityServiceCountsResponse"),
            listOf("$scope/commodities/{commodityID}/services", "get", "200", "jsonapi.CommodityServicesResponse"),
            listOf("$scope/upcoming", "get", "200", "jsonapi.UpcomingResponse"),
            listOf("$scope/areas", "get", "200", "jsonapi.AreasResponse"),
            listOf("$scope/item-types", "get", "200", "jsonapi.ItemTypesResponse"),
            listOf("$scope/locations", "get", "200", "jsonapi.LocationsResponse"),
            listOf("$scope/files", "get", "200", "jsonapi.FilesResponse"),
            listOf("$scope/uploads/file", "post", "201", "jsonapi.FileResponse"),
            listOf("$scope/files/{fileID}", "get", "200", "jsonapi.FileResponse"),
            listOf("$scope/drafts", "post", "201", "jsonapi.CommodityDraftResponse"),
            listOf("$scope/drafts/{draftID}/promote", "post", "201", "jsonapi.CommodityResponse"),
            listOf("$scope/document-references", "get", "200", "jsonapi.DocumentReferencesResponse"),
        )
        operations.forEach { (path, method, status, type) ->
            assertEquals("$method $path", "#/definitions/$type",
                paths.getJSONObject(path).getJSONObject(method).getJSONObject("responses").getJSONObject(status)
                    .getJSONObject("schema").getString("\$ref"))
        }
        assertEquals("models.FileEntity", properties("jsonapi.FilesResponse").getJSONObject("data")
            .getJSONObject("items").getString("\$ref").substringAfterLast('/'))
    }

    @Test fun everySignInEventHasATextAndASymbol() {
        val outcomes = definitions.getJSONObject("models.LoginOutcome").getJSONArray("enum")
        assertEquals(List(outcomes.length(), outcomes::getString).toSet(), signInEvents.keys)
        assertEquals(signInEvents.size, signInEvents.values.map { it.text }.toSet().size)
        assertEquals(signInEvents.size, signInEvents.values.map { it.glyph }.toSet().size)
    }

    @Test fun wireFieldsExist() {
        val itemFields = properties("models.Commodity")
        val edited = setOf("name", "brand", "model", "serial_number", "comments", "area_id", "revision")
        assertTrue((Wire.writableItemFields + edited).all(itemFields::has))
        assertTrue(itemFields.has("warranty_expires_at"))
        assertTrue(itemFields.has("original_price_currency"))
        assertTrue(setOf("commodity", "borrower_name", "due_back_at", "returned_at").all(
            properties("jsonapi.CommodityLoanListItem")::has,
        ))
        assertTrue(setOf("commodity", "provider_name", "expected_return_at", "returned_at").all(
            properties("jsonapi.CommodityServiceListItem")::has,
        ))
        assertTrue(setOf("commodity", "kind", "date", "days_left", "title", "source_id").all(
            properties("jsonapi.UpcomingItem")::has,
        ))
        assertTrue(setOf("slug", "current_user_role", "group_currency").all(properties("models.LocationGroup")::has))
        assertTrue(setOf("access_token", "csrf_token", "expires_in", "user").all(properties("apiserver.LoginResponse")::has))
        assertTrue(setOf("client_key", "values").all(properties("jsonapi.CommodityDraftCreateAttributes")::has))
        assertTrue(setOf("revision", "promotion_key").all(properties("jsonapi.CommodityDraftPromoteMeta")::has))
    }

    private fun properties(name: String) = definitions.getJSONObject(name).getJSONObject("properties")
}
