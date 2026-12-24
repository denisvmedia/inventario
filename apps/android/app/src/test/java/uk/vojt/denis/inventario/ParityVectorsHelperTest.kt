package uk.vojt.denis.inventario

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Ignore
import org.junit.Test

/** The checks that [ParityVectors] makes, with cases that have a mistake. */
class ParityVectorsHelperTest {
    private fun case(input: String, expect: String = "null") = VectorCase(JSONObject("""{"name": "a", "input": $input, "expect": $expect}""")) {}

    @Test fun aMisspelledNameIsNoticed() {
        assertEquals("the runner does not use wrod", case("""{"text": "x", "wrod": 1}""").mistake { text("text"); null })
    }

    @Test fun aMisspelledNameInsideIsNoticed() {
        val nested = """{"form": {"name": "x", "serail": "7", "more": {"tgas": []}}, "lines": [{"key": "a"}, {"key": "b", "limt": 3}]}"""
        assertEquals("the runner does not use form.serail, form.more.tgas, lines[1].limt", case(nested).mistake {
            part("form").run { text("name") + text("serial", ""); part("more").texts("tags", emptyList()) }
            parts("lines").map { it.text("key") }
            null
        })
    }

    @Test fun aPartThatIsReadTwiceIsUsed() {
        assertEquals(null, case("""{"query": {"area": "a", "type": "t"}}""").mistake { part("query").text("area"); part("query").text("type"); null })
    }

    @Test fun theDataOfTheServerCanHaveAnyName() {
        assertEquals(null, case("""{"answer": {"new": 1}, "rows": [{"new": 1}]}""").mistake { raw("answer"); rawRows("rows"); null })
    }

    @Test fun everyValueOfAListNeedsACase() {
        val cases = listOf(case("""{"failure": "Network"}"""), case("""{"status": 404}"""))
        cases.check(every = mapOf("failure" to listOf("Network"))) { if (has("failure")) text("failure") else number("status"); null }
        val error = assertThrows(AssertionError::class.java) {
            cases.check(every = mapOf("failure" to listOf("Network", "Storage"))) { if (has("failure")) text("failure") else number("status"); null }
        }
        assertEquals("there is no case with the failure Storage", error.message)
    }

    @Test fun anIgnoredRunnerIsNone() {
        assertEquals(listOf("runs"), ParityVectors.runners(Sample::class.java).map { it.name })
    }

    /** It is abstract, so that nobody runs it. */
    abstract class Sample {
        @Test fun runs() = Unit
        @Ignore("A sample of an ignored test") @Test fun ignored() = Unit
        fun helper() = Unit
    }
}
