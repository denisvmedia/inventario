package uk.vojt.denis.inventario

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.fail
import java.io.File
import java.math.BigDecimal

/** The test vectors that the apps for Android and Apple share. apps/parity/README.md explains their format. */
internal object ParityVectors {
    val directory = File(System.getProperty("inventario.vectors")!!)
    const val MANIFEST = "manifest.json"
    private const val PLATFORM = "android"

    /** What the runners have read so far: the files, and the names of the cases that got an answer. */
    val read = mutableMapOf<String, MutableSet<String>>()

    fun load(file: String) = JSONObject(File(directory, file).readText())

    fun cases(file: String): List<VectorCase> {
        val names = read.getOrPut(file, ::mutableSetOf)
        val (own, foreign) = load(file).getJSONArray("cases").objects().partition {
            !it.has("platforms") || PLATFORM in it.strings("platforms")
        }
        // A case for the other platform is read by passing it over.
        names += foreign.map { it.getString("name") }
        return own.map { VectorCase(it) { name -> names += name } }
    }

    /** What the runners and the manifest say about each other. */
    fun mistakes(): List<String> {
        val manifest = load(MANIFEST)
        val files = directory.list()!!.filter { it.endsWith(".json") && it != MANIFEST }
        return buildList {
            (files - manifest.keyNames()).forEach { add("$it is in the directory and not in $MANIFEST") }
            (manifest.keyNames() - files.toSet()).forEach { add("$it is in $MANIFEST and not in the directory") }
            files.filter(manifest::has).forEach { file ->
                val done = manifest.getJSONObject(file).get(PLATFORM) == "done"
                val names = read[file]
                if (done && names == null) add("$file is done and has no runner")
                if (!done && names != null) add("$file has a runner and is still pending")
                if (names != null) (load(file).getJSONArray("cases").objects().map { it.getString("name") } - names)
                    .forEach { add("$file: no runner read the case \"$it\"") }
            }
        }.sorted()
    }
}

internal fun JSONObject.keyNames(): Set<String> = keys().asSequence().toSet()
internal fun JSONArray.values(): List<Any> = List(length(), ::get)

/** The cases of a file that this app has to answer. */
internal fun cases(file: String) = ParityVectors.cases(file)

/** Compares each expected value with the [answer] of the app. */
internal fun List<VectorCase>.check(answer: VectorCase.() -> Any?) {
    val mistakes = mapNotNull { case -> case.mistake(answer)?.let { "\"${case.name}\": $it" } }
    if (mistakes.isNotEmpty()) fail(mistakes.joinToString("\n"))
}

internal class VectorCase(private val json: JSONObject, private val answered: (String) -> Unit) {
    val name: String = json.getString("name")
    /** Which of the rules of its file the case is about. */
    val rule: String = json.optString("rule")
    private val input = json.getJSONObject("input")
    private val used = mutableSetOf<String>()

    private fun <T> use(key: String, get: (String) -> T): T = get(key).also { used += key }
    fun value(key: String): Any = use(key, input::get)
    fun text(key: String): String = use(key, input::getString)
    fun textOrNull(key: String): String? = use(key) { if (input.isNull(it)) null else input.getString(it) }
    fun number(key: String): Long = use(key, input::getLong)
    fun flag(key: String): Boolean = use(key, input::getBoolean)
    fun fields(key: String): JSONObject = use(key, input::getJSONObject)
    fun rows(key: String): List<JSONObject> = use(key) { input.getJSONArray(it).objects() }
    fun texts(key: String): List<String> = use(key) { input.getJSONArray(it); input.strings(it) }

    fun unknown(): Nothing = error("there is no runner for this rule")

    fun mistake(answer: VectorCase.() -> Any?): String? {
        val actual = runCatching { answer() }.getOrElse { return "the runner failed with $it" }
        answered(name)
        val unused = input.keyNames() - used
        if (unused.isNotEmpty()) return "the runner does not use ${unused.joinToString()}"
        return difference(plain(json.get("expect")), plain(actual))
    }
}

/** A value of JSON or Kotlin in a form that can be compared: 5 and 5.0 are the same, the order of a list counts and that of the keys does not. */
private fun plain(value: Any?): Any? = when (value) {
    null, JSONObject.NULL -> null
    is JSONObject -> value.keyNames().associateWith { plain(value.get(it)) }
    is Map<*, *> -> value.mapValues { plain(it.value) }
    is JSONArray -> value.values().map(::plain)
    is Iterable<*> -> value.map(::plain)
    is Pair<*, *> -> listOf(plain(value.first), plain(value.second))
    is Number -> BigDecimal(value.toString()).stripTrailingZeros()
    is String, is Boolean -> value
    else -> error("a runner cannot answer with ${value.javaClass}")
}

private fun difference(expected: Any?, actual: Any?, at: String = ""): String? = when {
    expected is Map<*, *> && actual is Map<*, *> -> (expected.keys + actual.keys).firstNotNullOfOrNull { key ->
        when (key) {
            !in actual -> "$at$key is missing"
            !in expected -> "$at$key is not expected"
            else -> difference(expected[key], actual[key], "$at$key: ")
        }
    }
    expected == actual -> null
    else -> "${at}expected ${shown(expected)}, got ${shown(actual)}"
}

private fun shown(value: Any?): String = when (value) {
    is Map<*, *> -> value.entries.joinToString(prefix = "{", postfix = "}") { "${it.key}: ${shown(it.value)}" }
    is List<*> -> value.joinToString(prefix = "[", postfix = "]", transform = ::shown)
    is String -> JSONObject.quote(value)
    is BigDecimal -> value.toPlainString()
    else -> value.toString()
}
