package uk.vojt.denis.inventario

import android.content.ContentValues
import android.graphics.Bitmap
import android.graphics.Color
import android.provider.MediaStore
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.text.AnnotatedString
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.UiDevice
import androidx.test.uiautomator.Until
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.StandardTestDispatcher
import org.junit.Assert.*
import org.junit.Assume.assumeTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.io.ByteArrayOutputStream
import java.util.UUID

@RunWith(AndroidJUnit4::class)
class InventorySmokeTest {
    // Queue recompositions so test frames cannot re-enter a dialog's active measure pass.
    @OptIn(ExperimentalTestApi::class)
    @get:Rule val ui = createAndroidComposeRule<MainActivity>(effectContext = StandardTestDispatcher())

    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context get() = instrumentation.targetContext
    private val device get() = UiDevice.getInstance(instrumentation)
    private val password = "TestPassword123"

    @Test fun importPhotoSaveReopenAndReadOnTablet() {
        val arguments = InstrumentationRegistry.getArguments()
        val rawEndpoint = arguments.getString("server")
        assumeTrue("Set the isolated Android smoke backend with -e server", !rawEndpoint.isNullOrBlank())
        val address = rawEndpoint!!
        val endpoint = Endpoint.parse(address, allowLocalHttp = true)
        val helper = Connection(endpoint)
        val photo = addPhoto()
        val name = "Android smoke drill " + UUID.randomUUID().toString().take(7)
        try {
            val group = runBlocking {
                helper.login("admin@test-org.com", password)
                InventoryApi(helper).groups().single { it.role == "owner" }
            }
            configure(address)
            login("admin@test-org.com")
            pickGroup(group.name)
            val webItem = arguments.getString("webItem")
            val webArea = arguments.getString("webArea")
            if (webItem != null && webArea != null) {
                search(webItem)
                click(webItem)
                waitFor("Edit item")
                refreshItem()
                waitForTextPart(webArea)
                waitForPhoto()
                return
            }
            verifyTileHeights()
            click("Add item")
            fill("Item name", name)
            ui.activityRule.scenario.recreate()
            field("Item name").assertTextContains(name)
            click("Save")
            waitFor("Edit item")
            click("Add")
            click("Choose a photo")
            choosePhoto()
            waitForPhoto()

            val updatedArea = runBlocking {
                val api = InventoryApi(helper)
                val found = api.items(group.slug, name).entries.single { it.name == name }
                val imported = api.files(group.slug, found.id, 1).entries.single()
                val renamed = "$name attachment"
                api.editFile(group.slug, imported.id, renamed, "", emptyList())
                assertEquals(renamed, api.files(group.slug, found.id, 1).entries.single().title)
                val location = api.areas(group.slug).first()
                val current = api.item(group.slug, found.id)
                api.update(group.slug, found.id, current.revision,
                    ItemFields(current.name, current.brand, current.model, current.serial, current.comments, location.id))
                val members = helper.api("groups", group.id, "members").rows()
                val viewer = members.map { it.attributes() }
                    .single { it.getJSONObject("user").getString("email") == "teammate@test-org.com" }
                helper.api("groups", group.id, "members", viewer.getString("member_user_id"), method = "PATCH",
                    body = obj("data" to resource("group_memberships", obj("role" to "viewer"))))
                location
            }

            refreshItem()
            waitForTextPart(updatedArea.name)
            waitForPhoto()
            ui.onAllNodesWithTag("inventory-detail-photo", useUnmergedTree = true).onFirst().performClick()
            waitForTag("file-viewer")
            click("Back")
            waitForDetails(name)
            click("Back")
            search(name)
            click("Show tiles")
            waitForTile()
            ui.activityRule.scenario.recreate()
            waitForTile()
            click("Show list")
            click(name)
            waitFor("Edit item")
            click("Back")

            click("Activity")
            waitFor("Next 30 days")
            click("Lent out")
            waitFor("Camera Lens")
            click("Items")
            click("Settings")
            click("Sellers")
            waitFor("Add seller")
            click("Back")
            click("About and licenses")
            waitFor("PolyForm Strict License 1.0.0")
            click("Back")
            click("Sign out")
            click("Sign out", last = true)
            login("teammate@test-org.com")
            pickGroup(group.name)
            search(name)
            click(name)
            waitForDetails(name)
            waitForTextPart(updatedArea.name)
            waitForPhoto()
            listOf("Edit item", "Add a photo", "Add").forEach { ui.onNode(hasLabel(it) and hasClickAction()).assertDoesNotExist() }
            val viewer = Connection(endpoint)
            try {
                runBlocking {
                    viewer.login("teammate@test-org.com", password)
                    val api = InventoryApi(viewer)
                    val item = api.items(group.slug, name).entries.single { it.name == name }
                    val attachment = api.files(group.slug, item.id, 1).entries.single()
                    assertTrue(viewer.download(group.slug, attachment, thumbnail = false) { response ->
                        response.body.byteStream().read() >= 0
                    } == true)
                }
            } finally { viewer.close() }

            device.executeShellCommand("wm size 720x1080")
            device.executeShellCommand("wm density 160")
            click("Activity")
            click("Warranties")
            waitFor("Warranty expiring")
            click("Upcoming")
            waitFor("Next 30 days")
            click("Places")
            click(updatedArea.name)
            waitForTag("search")
            ui.waitUntil(conditionDescription = "area list with no prior item", timeoutMillis = 20_000) {
                ui.onAllNodesWithTag("inventory-details").fetchSemanticsNodes().isEmpty()
            }
            click(name)
            waitForDetails(name)

            device.executeShellCommand("wm size 1800x1200")
            waitForTag("search")
            waitForDetails(name)
            waitForTextPart(updatedArea.name)
            ui.onNode(hasLabel("Edit item")).assertDoesNotExist()
            device.setOrientationLeft()
            waitForTag("search")
            waitForDetails(name)
        } finally {
            helper.close()
            try {
                context.contentResolver.delete(photo, null, null)
            } catch (_: SecurityException) {
                // A virtual device can revoke ownership of a MediaStore row across installs.
            } finally {
                device.unfreezeRotation()
                device.executeShellCommand("wm size reset")
                device.executeShellCommand("wm density reset")
            }
        }
    }

    private fun configure(address: String) {
        click("About and licenses")
        click("PolyForm Strict License 1.0.0")
        waitForTextPart("Required Notice: Copyright 2026 Denis Vojťuk")
        click("Back")
        click("Third-party notices")
        waitForTextPart("The following bundled libraries are distributed under the Apache License")
        click("Back")
        click("Back")
        fill("Server address", address)
        click("Test connection")
        waitFor("Server verified")
        click("Use this server")
    }

    private fun login(email: String) {
        waitFor("Sign in")
        fill("Email", email)
        fill("Password", password)
        click("Sign in")
    }

    private fun pickGroup(name: String) {
        val search = ui.onAllNodesWithTag("search")
        val choice = ui.onAllNodes(hasText(name) and hasClickAction() and isEnabled())
        ui.waitUntil(conditionDescription = "the inventory opens or the group '$name' can be selected", timeoutMillis = 30_000) {
            search.fetchSemanticsNodes().isNotEmpty() || choice.fetchSemanticsNodes().isNotEmpty()
        }
        if (search.fetchSemanticsNodes().isEmpty()) choice.onFirst().performClick()
        waitForTag("search")
    }

    private fun search(value: String) {
        waitForTag("search")
        ui.onNodeWithTag("search").performSemanticsAction(SemanticsActions.SetText) { it(AnnotatedString(value)) }
        waitFor(value)
    }

    // The bar covers the top of the list, so the pull starts below it.
    private fun refreshItem() = ui.onNodeWithTag("inventory-details").performTouchInput { swipeDown(startY = height * 0.4f, durationMillis = 600) }

    private fun waitForTag(tag: String) = ui.waitUntil(conditionDescription = "the $tag is on the screen", timeoutMillis = 30_000) {
        ui.onAllNodesWithTag(tag, useUnmergedTree = true).fetchSemanticsNodes().isNotEmpty()
    }

    private fun waitForPhoto() = waitForTag("inventory-detail-photo")

    private fun waitForDetails(name: String) {
        val heading = hasText(name) and hasAnyAncestor(hasTestTag("inventory-details"))
        ui.waitUntil(conditionDescription = "the selected item's name is visible in the detail pane", timeoutMillis = 20_000) {
            ui.onAllNodes(heading, useUnmergedTree = true).fetchSemanticsNodes().isNotEmpty()
        }
    }

    private fun waitForTile() {
        ui.waitUntil(conditionDescription = "the searched item is displayed as a tile", timeoutMillis = 20_000) {
            ui.onAllNodesWithTag("inventory-tile").onFirst().isDisplayed()
        }
    }

    private fun verifyTileHeights() {
        click("Show tiles")
        val tiles = hasTestTag("inventory-tile")
        val bookshelf = ui.onNode(tiles and hasText("Bookshelf Set"))
        val camera = ui.onAllNodes(tiles and hasText("Camera Lens") and hasText("Lent out"))
        ui.waitUntil(conditionDescription = "the tile with a loan badge is displayed", timeoutMillis = 20_000) {
            camera.fetchSemanticsNodes().isNotEmpty()
        }
        val plainTile = bookshelf.fetchSemanticsNode()
        val tileWithBadges = camera.onFirst().fetchSemanticsNode()
        // The columns of the grid can differ by a pixel, and the photos are square.
        assertEquals(plainTile.size.height.toFloat(), tileWithBadges.size.height.toFloat(), 1f)
        click("Show list")
    }

    private fun addPhoto(): android.net.Uri {
        val uri = context.contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, "Android smoke photo.jpg")
            put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
            put(MediaStore.Images.Media.RELATIVE_PATH, "Pictures/InventarioSmoke")
            put(MediaStore.Images.Media.IS_PENDING, 1)
        })!!
        val bitmap = Bitmap.createBitmap(96, 96, Bitmap.Config.ARGB_8888)
        bitmap.eraseColor(Color.rgb(34, 132, 71))
        context.contentResolver.openOutputStream(uri)!!.use { bitmap.compress(Bitmap.CompressFormat.JPEG, 85, it) }
        bitmap.recycle()
        context.contentResolver.update(uri, ContentValues().apply { put(MediaStore.Images.Media.IS_PENDING, 0) }, null, null)
        return uri
    }

    private fun choosePhoto() {
        val selector = By.descStartsWith("Photo taken on")
        val thumbnail = device.wait(Until.findObject(selector), 12_000)
        if (thumbnail == null) {
            val tree = ByteArrayOutputStream().also(device::dumpWindowHierarchy).toString()
            val visible = Regex("""(?:text|resource-id|content-desc)="[^"]+" """).findAll(tree)
                .map { it.value.trim() }.distinct().joinToString()
            fail("Photo Picker should display the test JPEG. Visible nodes: $visible")
        }
        thumbnail!!.click()
        // The picker takes several photos, so the choice is confirmed.
        device.wait(Until.findObject(By.text(java.util.regex.Pattern.compile("(Add|Done).*"))), 8_000)?.click()
    }

    private fun hasLabel(label: String) = hasText(label) or hasContentDescription(label)

    private fun field(label: String): SemanticsNodeInteraction {
        val matcher = hasSetTextAction() and hasText(label, substring = true) and isEnabled()
        val fields = ui.onAllNodes(matcher)
        ui.waitUntil(conditionDescription = "editable field $label", timeoutMillis = 20_000) {
            fields.fetchSemanticsNodes().isNotEmpty()
        }
        return ui.onNode(matcher)
    }

    private fun fill(label: String, value: String) {
        field(label).performSemanticsAction(SemanticsActions.SetText) { it(AnnotatedString(value)) }
    }

    private fun waitFor(label: String) {
        try {
            ui.waitUntil(conditionDescription = "text $label", timeoutMillis = 30_000) {
                ui.onAllNodes(hasLabel(label)).fetchSemanticsNodes().isNotEmpty()
            }
        } catch (error: ComposeTimeoutException) {
            val screen = ui.onRoot().printToString(maxDepth = 5)
            throw AssertionError("Expected '$label' on the current screen:\n$screen", error)
        }
    }
    private fun waitForTextPart(label: String) = ui.waitUntil(20_000) {
        ui.onAllNodesWithText(label, substring = true).fetchSemanticsNodes().isNotEmpty()
    }
    private fun click(label: String, last: Boolean = false) {
        val button = hasLabel(label) and hasClickAction() and
            !hasSetTextAction() and isEnabled()
        val buttons = ui.onAllNodes(button)
        ui.waitUntil(conditionDescription = "clickable control $label", timeoutMillis = 20_000) {
            buttons.fetchSemanticsNodes().isNotEmpty()
        }
        (if (last) buttons.onLast() else buttons.onFirst()).performSemanticsAction(SemanticsActions.OnClick) { it() }
    }
}
