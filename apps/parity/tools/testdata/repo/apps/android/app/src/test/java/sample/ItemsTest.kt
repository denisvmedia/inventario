package sample

class ItemsTest {
    @Test
    fun `shows the items`() = Unit

    @Test fun amounts() = cases("amounts.json").check { text("text").asAmount() }
    @Test fun enums() = cases("enums.json").check { ItemStatus.entries.map(ItemStatus::code) }
}
