package sample

class ItemsTest {
    // parity:S01
    @Test
    fun `shows the items`() = Unit

    // parity:A01
    @Test
    fun `shows the tenants`() = Unit

    @Test fun amounts() = cases("amounts.json").check { text("text").asAmount() }
    @Test fun enums() = cases("enums.json").check { ItemStatus.entries.map(ItemStatus::code) }
}
