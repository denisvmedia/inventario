package uk.vojt.denis.inventario

import org.junit.Assert.*
import org.junit.Test

class CatalogQueryTest {
    @Test fun aSavedViewComesBackAsItWas() {
        val query = CatalogQuery(search = "drill & bits", area = "a1", type = "tools", status = "in_use", sort = "-name",
            warranty = "expiring", lent = true, seller = "s1", tags = listOf("work", "home"), missing = setOf("no_photo", "no_tags"), active = false)
        assertEquals(query, CatalogQuery.parse(query.text()))
        assertEquals(10, query.filters)
    }

    @Test fun readsAnAddressOfTheWebApp() {
        assertEquals(CatalogQuery(search = "red bike", unassigned = true, sort = "name", active = false),
            CatalogQuery.parse("?q=red+bike&unassigned=true&sort=name&page=3&per_page=50"))
        assertEquals("the server lists everything unless it is told otherwise", CatalogQuery(active = false), CatalogQuery.parse(""))
    }

    @Test fun keepsConditionsThePhoneHasNoControlFor() {
        val text = "type=tools&type=toys&price_min=100&lent_out=false"
        val query = CatalogQuery.parse(text)
        assertEquals("two types are not shown as one", "", query.type)
        assertEquals("the statuses it does not limit count too", 5, query.filters)
        assertEquals(CatalogQuery.parse(text), CatalogQuery.parse(query.text()))
        assertEquals(text.split('&').toSet(), query.text().split('&').toSet())
    }

    @Test fun theUsualListLeavesTheArchiveOut() {
        assertEquals(listOf("include_inactive" to "false"), CatalogQuery().parameters())
        assertEquals(CatalogQuery(), CatalogQuery.parse(CatalogQuery().text()))
        assertEquals(0, CatalogQuery().filters)
    }

    @Test fun theArchiveIsEveryStatusButInUse() {
        val archive = CatalogQuery(area = "a1", search = "tv").archive!!
        assertEquals(listOf("sold", "lost", "disposed", "written_off", "donated", "stolen"),
            archive.parameters().filter { it.first == "status" }.map { it.second })
        assertEquals(archive, CatalogQuery.parse(archive.text()))
        assertTrue(archive.isSubject)
        assertNull("the archive has no archive", archive.archive)
        assertNull("a list of one status shows all of it", CatalogQuery(status = "sold").archive)
        assertEquals("one status narrows the archive", listOf("sold"),
            archive.copy(status = "sold").parameters().filter { it.first == "status" }.map { it.second })
    }

    @Test fun aListKeepsWhatItWasOpenedFor() {
        val start = CatalogQuery(area = "a1")
        assertTrue(start.isSubject)
        assertFalse(start.narrows(start))
        assertEquals("a1", CatalogQuery(type = "tools").within(start).area)
        assertEquals(start.copy(search = "tv"), start.copy(search = "tv", type = "tools").withoutFilters(start))
        assertFalse("two conditions are filters", start.copy(type = "tools").isSubject)
    }

    @Test fun aSavedViewStaysInsideTheListItIsChosenIn() {
        val tools = CatalogQuery(tags = listOf("tools"))
        val any = CatalogQuery.parse("tags=work,home&tag_mode=any")
        assertTrue("the whole list takes every view", any.fits(CatalogQuery()))
        assertFalse(any.fits(tools))
        val work = CatalogQuery.parse("tags=work&tag_mode=any")
        assertTrue(work.fits(tools))
        assertEquals(listOf("tags" to "tools,work"), work.within(tools).parameters())

        assertFalse("the server refuses a tag together with items without tags", CatalogQuery.parse("no_tags=true").fits(tools))
        assertFalse(CatalogQuery.parse("tags_exclude=work,tools").fits(tools))
        assertFalse(CatalogQuery.parse("tags_exclude=work&tags_exclude=tools").fits(tools))
        assertTrue(CatalogQuery.parse("tags_exclude=work").fits(tools))

        val garage = CatalogQuery(area = "garage")
        assertTrue(CatalogQuery.parse("area_id=garage&type=tool").fits(garage))
        assertFalse(CatalogQuery.parse("area_id=attic").fits(garage))
        assertFalse(CatalogQuery.parse("unassigned=true").fits(garage))
        assertFalse("a second type would widen the list", CatalogQuery.parse("type=tool&type=book").fits(CatalogQuery(type = "tool")))

        val archive = CatalogQuery(archived = true)
        assertFalse(CatalogQuery.parse("status=in_use").fits(archive))
        assertFalse(CatalogQuery.parse("status=sold&status=in_use").fits(archive))
        val sold = CatalogQuery.parse("status=sold&status=lost")
        assertTrue(sold.fits(archive))
        assertEquals(listOf("status" to "sold", "status" to "lost"), sold.within(archive).parameters())
    }

    @Test fun tagsAndItemsWithoutTagsReplaceEachOther() {
        val view = CatalogQuery.parse("tags=work&tag_mode=any&tags_exclude=old,home&no_photo=true")
        assertEquals(setOf("no_photo" to "true", "no_tags" to "true", "include_inactive" to "false"),
            view.copy(active = true).lacking(view.missing + "no_tags").parameters().toSet())
        val untagged = CatalogQuery.parse("no_tags=true&no_photo=true")
        assertEquals(setOf("no_photo"), untagged.tagged(listOf("work")).missing)
        assertEquals("taking the last tag away changes nothing else", untagged, untagged.tagged(emptyList()))
        assertEquals(listOf("tags" to "work,home", "no_photo" to "true", "tag_mode" to "any", "tags_exclude" to "old"),
            view.tagged(listOf("work", "home")).parameters())
    }

    @Test fun clearingTheFiltersKeepsTheSearchAndTheOrder() {
        assertEquals(CatalogQuery(search = "tv", sort = "-value"),
            CatalogQuery(search = "tv", sort = "-value", lent = true, tags = listOf("x")).withoutFilters())
    }
}
