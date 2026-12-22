package uk.vojt.denis.inventario

import org.junit.Assert.*
import org.junit.Test

class CatalogQueryTest {
    @Test fun aSavedViewComesBackAsItWas() {
        val query = CatalogQuery(search = "drill & bits", area = "a1", type = "tools", status = "in_use", sort = "-name",
            warranty = "expiring", lent = true, seller = "s1", tags = listOf("work", "home"), missing = setOf("no_photo", "no_tags"), active = true)
        assertEquals(query, CatalogQuery.parse(query.text()))
        assertEquals(10, query.filters)
    }

    @Test fun readsAnAddressOfTheWebApp() {
        assertEquals(CatalogQuery(search = "red bike", unassigned = true, sort = "name"),
            CatalogQuery.parse("?q=red+bike&unassigned=true&sort=name&page=3&per_page=50"))
        assertEquals(CatalogQuery(), CatalogQuery.parse(""))
    }

    @Test fun keepsConditionsThePhoneHasNoControlFor() {
        val text = "type=tools&type=toys&price_min=100&lent_out=false"
        val query = CatalogQuery.parse(text)
        assertEquals("two types are not shown as one", "", query.type)
        assertEquals(4, query.filters)
        assertEquals(CatalogQuery.parse(text), CatalogQuery.parse(query.text()))
        assertEquals(text.split('&').toSet(), query.text().split('&').toSet())
    }

    @Test fun clearingTheFiltersKeepsTheSearchAndTheOrder() {
        assertEquals(CatalogQuery(search = "tv", sort = "-value"),
            CatalogQuery(search = "tv", sort = "-value", lent = true, tags = listOf("x")).withoutFilters())
    }
}
