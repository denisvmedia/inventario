package uk.vojt.denis.inventario

import android.content.ContentValues
import android.graphics.Bitmap
import android.graphics.Color
import android.os.Build
import android.os.SystemClock
import android.provider.MediaStore
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.*
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.UiDevice
import androidx.test.uiautomator.Until
import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.UUID
import java.util.regex.Pattern

@RunWith(AndroidJUnit4::class)
class InventorySmokeTest : SmokeTest() {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context get() = instrumentation.targetContext
    private val device get() = UiDevice.getInstance(instrumentation)

    @Test fun importPhotoSaveReopenAndReadOnTablet() {
        val arguments = InstrumentationRegistry.getArguments()
        val address = server()
        val endpoint = Endpoint.parse(address, allowLocalHttp = true)
        val helper = Connection(endpoint)
        val removePhoto = addPhoto()
        val name = "Android smoke drill " + UUID.randomUUID().toString().take(7)
        try {
            val groups = runBlocking {
                helper.login("admin@test-org.com", password)
                InventoryApi(helper).groups()
            }
            val group = groups.single { it.role == "owner" }
            val other = groups.first { it.slug != group.slug }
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
            verifyPinnedSearch()
            // parity:S03
            click("Add item")
            fill("Item name", name)
            ui.activityRule.scenario.recreate()
            field("Item name").assertTextContains(name)
            click("Save")
            waitFor("Edit item")
            // parity:S04
            click("Add")
            click("Choose a photo")
            choosePhoto()
            waitForPhoto()

            // parity:S05
            val updatedArea = runBlocking {
                val api = InventoryApi(helper)
                val found = api.items(group.slug, name).entries.single { it.name == name }
                val imported = api.files(group.slug, found.id, 1).entries.single()
                val renamed = "$name attachment"
                api.editFile(group.slug, imported.id, renamed, "", emptyList(), imported.category)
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
            // parity:S07
            search(name)
            showAs("Tiles")
            waitForTile()
            ui.activityRule.scenario.recreate()
            waitForTile()
            showAs("List")
            click(name)
            waitFor("Edit item")
            click("Back")

            // parity:S08
            click("Activity")
            waitFor("Next 30 days")
            click("Lent out")
            waitFor("Camera Lens")
            // parity:S09
            // Another inventory opens on the same tab.
            listOf(other.name, group.name).forEach {
                openInventory(it)
                waitFor("Upcoming")
            }
            // parity:S10
            click("Inventories and settings")
            click("Settings")
            click("Sellers")
            waitFor("Add seller")
            click("Back")
            click("About and licenses")
            waitFor("PolyForm Strict License 1.0.0")
            click("Back")
            click("Sign out")
            click("Sign out", last = true)
            // parity:S06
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
            // parity:S11
            click("Places")
            click(updatedArea.name)
            ui.waitUntil(conditionDescription = "area list with no prior item", timeoutMillis = 20_000) {
                ui.onAllNodesWithTag("inventory-details").fetchSemanticsNodes().isEmpty()
            }
            click(name)
            waitForDetails(name)

            // Going back from an item of an area leads to the area, and from there to the places.
            click("Back")
            waitFor("Search items or asset IDs")
            click("Back")
            waitFor(updatedArea.name)
            click("Items")
            waitForTag("search")
            search(name)
            click(name)
            waitForDetails(name)

            // parity:S12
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
                removePhoto()
            } catch (_: SecurityException) {
                // A virtual device can revoke ownership of a MediaStore row across installs.
            } finally {
                device.unfreezeRotation()
                device.executeShellCommand("wm size reset")
                device.executeShellCommand("wm density reset")
            }
        }
    }

    /** The server refuses a request that names no types, and days that it does not know, so these go to a real one. */
    @Test fun theServerTakesWhatTheInventorySettingsSend() = runBlocking {
        val connection = Connection(Endpoint.parse(server(), allowLocalHttp = true))
        connection.login("admin@test-org.com", password)
        val api = InventoryApi(connection)
        val group = api.groups().single { it.role == "owner" }
        suspend fun set(method: String) = api.call("groups", group.id, "collection-set", method = method).resource().attributes()

        val added = set("POST")
        assertEquals(emptyList<String>(), api.removeUnused(group, added))
        val left = set("GET").run { getJSONArray("item_types").objects() + getJSONArray("custom_fields").objects() }
        assertEquals(emptyList<String>(), left.filter { it.optBoolean("removable") }.map { it.text("name") })
        assertTrue("the set has been removed", left.any { it.text("state") == "missing" })

        for (lead in Lead.entries) {
            assertTrue("${lead.longest} days", api.saveLead(group, lead, listOf(lead.longest)).has(lead.key))
            assertFalse("the server decides", api.saveLead(group, lead, emptyList()).has(lead.key))
        }
    }

    private fun configure(address: String) {
        // parity:S01
        click("About and licenses")
        click("PolyForm Strict License 1.0.0")
        waitForTextPart("Required Notice: Copyright 2026 Denis Vojťuk")
        click("Back")
        click("Third-party notices")
        waitForTextPart("The following bundled libraries are distributed under the Apache License")
        click("Back")
        click("Back")
        // parity:S02
        fill("Server address", address)
        click("Connect")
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

    private fun openInventory(name: String) {
        click("Inventories and settings")
        click(name)
        ui.waitUntil(conditionDescription = "the inventory '$name' is open", timeoutMillis = 20_000) {
            ui.onAllNodes(hasStateDescription(name)).fetchSemanticsNodes().isNotEmpty()
        }
    }

    // The bar covers the top of the list, so the pull starts below it.
    private fun refreshItem() = ui.onNodeWithTag("inventory-details").performTouchInput { swipeDown(startY = height * 0.4f, durationMillis = 600) }

    private fun waitForPhoto() = waitForTag("inventory-detail-photo")

    private fun waitForDetails(name: String) {
        val heading = hasText(name) and hasAnyAncestor(hasTestTag("inventory-details"))
        ui.waitUntil(conditionDescription = "the selected item's name is visible in the detail pane", timeoutMillis = 20_000) {
            ui.onAllNodes(heading, useUnmergedTree = true).fetchSemanticsNodes().isNotEmpty()
        }
    }

    private fun showAs(view: String) {
        click("More actions")
        click(view)
    }

    private fun waitForTile() {
        ui.waitUntil(conditionDescription = "the searched item is displayed as a tile", timeoutMillis = 20_000) {
            ui.onAllNodesWithTag("inventory-tile").onFirst().isDisplayed()
        }
    }

    private fun verifyTileHeights() {
        showAs("Tiles")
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
        showAs("List")
    }

    /** The search field stays while the items pass under it, and what it finds starts at the top. */
    private fun verifyPinnedSearch() {
        val first = hasText("Bicycle") and hasClickAction() and !hasSetTextAction()
        waitFor("Bicycle")
        val list = ui.onAllNodes(hasScrollToIndexAction() and SemanticsMatcher.keyIsDefined(SemanticsProperties.VerticalScrollAxisRange)).onLast()
        val place = ui.onNodeWithTag("search").getUnclippedBoundsInRoot()
        // The ends of the list lie under the bars.
        repeat(4) { list.performTouchInput { swipeUp(startY = height * 0.7f, endY = height * 0.3f) } }
        ui.waitForIdle()
        ui.onNode(first).assertDoesNotExist()
        ui.onNodeWithTag("search").assertIsDisplayed()
        assertEquals(place, ui.onNodeWithTag("search").getUnclippedBoundsInRoot())
        search("Bicycle")
        ui.waitUntil(conditionDescription = "the found item is displayed", timeoutMillis = 20_000) { ui.onAllNodes(first).fetchSemanticsNodes().isNotEmpty() }
        ui.onNode(first).assertIsDisplayed()
        click("Clear search")
        waitFor("Bookshelf Set")
    }

    /** Puts a photo into the gallery. The result takes it out again. */
    private fun addPhoto(): () -> Unit {
        val bitmap = Bitmap.createBitmap(96, 96, Bitmap.Config.ARGB_8888)
        bitmap.eraseColor(Color.rgb(34, 132, 71))
        val jpeg = ByteArrayOutputStream().also { bitmap.compress(Bitmap.CompressFormat.JPEG, 85, it) }.toByteArray()
        bitmap.recycle()
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return addPhotoAsShell(jpeg)
        val images = context.contentResolver
        val uri = images.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, "$PHOTO.jpg")
            put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
            put(MediaStore.Images.Media.RELATIVE_PATH, "Pictures/InventarioSmoke")
            put(MediaStore.Images.Media.IS_PENDING, 1)
        })!!
        images.openOutputStream(uri)!!.use { it.write(jpeg) }
        images.update(uri, ContentValues().apply { put(MediaStore.Images.Media.IS_PENDING, 0) }, null, null)
        return { images.delete(uri, null, null) }
    }

    /** Before Android 10 the gallery takes files only from an app with a storage permission, which this one does not ask for. */
    private fun addPhotoAsShell(jpeg: ByteArray): () -> Unit {
        val source = File(context.getExternalFilesDir(null), "$PHOTO.jpg").apply { writeBytes(jpeg) }
        val target = "/sdcard/Pictures/$PHOTO.jpg"
        val scan = "am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d file://$target"
        device.executeShellCommand("cp ${source.path} $target")
        device.executeShellCommand(scan)
        source.delete()
        return {
            device.executeShellCommand("rm $target")
            device.executeShellCommand(scan)
        }
    }

    private fun choosePhoto() {
        // The photo picker names a photo by its date. Where Android has no picker, the file browser shows the file's name.
        val inPicker = By.descStartsWith("Photo taken on")
        val inFiles = listOf(By.descStartsWith(PHOTO), By.textStartsWith(PHOTO))
        val deadline = SystemClock.uptimeMillis() + 12_000
        while (SystemClock.uptimeMillis() < deadline) {
            device.findObject(inPicker)?.let {
                it.click()
                // The picker takes several photos, so the choice is confirmed.
                device.wait(Until.findObject(By.text(Pattern.compile("(Add|Done).*"))), 8_000)?.click()
                return
            }
            inFiles.firstNotNullOfOrNull(device::findObject)?.let { return it.click() }
            SystemClock.sleep(250)
        }
        val tree = ByteArrayOutputStream().also(device::dumpWindowHierarchy).toString()
        val visible = Regex("""(?:text|resource-id|content-desc)="[^"]+" """).findAll(tree)
            .map { it.value.trim() }.distinct().joinToString()
        fail("The system should offer the test photo. Visible nodes: $visible")
    }

    private companion object {
        const val PHOTO = "android-smoke-photo"
    }
}
