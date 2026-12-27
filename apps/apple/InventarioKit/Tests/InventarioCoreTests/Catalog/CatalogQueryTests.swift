import Testing

@testable import InventarioCore

struct CatalogQueryTests {
    /// The server shows the items of every type that it is asked for.
    @Test(arguments: [
        ("type=book&type=tool", "type=tool"), ("status=sold&status=lost", "status=lost"),
        ("seller_id=a&seller_id=b", "seller_id=b"),
        ("warranty_status=none&warranty_status=active", "warranty_status=none"),
        ("lent_out=false", "lent_out=true"), ("include_inactive=true", "include_inactive=false"),
        ("sort=name&sort=-name", "sort=-name"), ("no_photo=false", "no_photo=true")
    ])
    func aChosenFilterTakesThePlaceOfThoseOfAView(view: String, choice: String) {
        let view = CatalogQuery(text: view + "&brand=Northwind")
        let choice = CatalogQuery(text: choice)
        var query = view
        query.type = choice.type
        query.status = choice.status
        query.seller = choice.seller
        query.warranty = choice.warranty
        query.isLent = choice.isLent
        query.isActiveOnly = choice.isActiveOnly
        query.sort = choice.sort
        query.missing = choice.missing

        #expect(query.within(CatalogQuery()).parameters.contains(CatalogQuery.Condition("brand", "Northwind")))
        #expect(query.within(CatalogQuery()).other == [CatalogQuery.Condition("brand", "Northwind")])
        // A view that nobody has changed keeps all that it asks for.
        #expect(view.within(CatalogQuery()) == view)
    }

    @Test
    func theListOfOneTypeAsksForNoOther() {
        let query = CatalogQuery(text: "type=book&type=tool").within(CatalogQuery { $0.type = "tool" })
        #expect(query.parameters.filter { $0.name == "type" } == [CatalogQuery.Condition("type", "tool")])
    }
}
