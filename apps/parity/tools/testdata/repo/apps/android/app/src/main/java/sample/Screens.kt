package sample

import androidx.navigation.compose.composable

const val ITEM = "item/{id}"

enum class Tab(val route: String, val label: Int) {
    Items("items", R.string.items),
}

fun NavGraphBuilder.screens(api: InventoryApi) {
    composable(Tab.Items.route) { ItemsScreen(api, "home") }
    composable(ITEM) { ItemForm(api, "home", it.id) }
}

@Composable
fun ItemsScreen(api: InventoryApi, group: String) {
    val items = rememberLoaded { api.call("g", group, "items") }
}

@Composable
fun ItemForm(api: InventoryApi, group: String, id: String) {
    val item = rememberLoaded { api.call("g", group, "items", id) }
    Button({ scope.launch { api.save(id, item.fields, "g", group, "items") } })
    Button({ scope.launch { api.remove("g", group, "items", id) } })
}
