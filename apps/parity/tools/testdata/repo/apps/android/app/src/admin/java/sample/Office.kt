package sample

import androidx.navigation.compose.composable

fun NavGraphBuilder.office(api: InventoryApi) {
    composable("home") { TenantsScreen(api) }
}

@Composable
fun TenantsScreen(api: InventoryApi) {
    val tenants = rememberLoaded { api.call("admin", "tenants") }
}
