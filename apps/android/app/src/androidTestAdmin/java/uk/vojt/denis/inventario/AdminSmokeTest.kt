package uk.vojt.denis.inventario

import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class AdminSmokeTest : SmokeTest() {
    @Test fun openATenantAndUseTheAppAsItsUser() {
        val address = server()
        // parity:A01
        fill("Server address", address)
        click("Connect")
        waitFor("Operator email")
        fill("Operator email", "operator@backoffice.test")
        fill("Password", password)
        click("Sign in")

        click("Default Tenant")
        click("Users")
        search("teammate")
        click("teammate@test-org.com")
        waitFor("Block")
        click("Sign in as the user")
        click("Sign in as the user", last = true)
        waitForTag("search")
        // The top of the list, which is on the screen of a phone on its side too.
        waitFor("Bicycle")
        click("End")

        // Back on the page of the same user, in the administration.
        waitFor("teammate@test-org.com")
        click("Back")
        click("Back")
        click("Failures")
        click("Settings")
        waitFor("Platform administrator")
        click("Sign out")
        click("Sign out", last = true)
        waitFor("Operator email")
    }
}
