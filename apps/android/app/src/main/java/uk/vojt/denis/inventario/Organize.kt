package uk.vojt.denis.inventario

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import org.json.JSONArray
import org.json.JSONObject
import java.text.Normalizer

/** Names behind the IDs an item keeps: tags, sellers and the inventory's own fields. */
internal data class ItemLookups(
    val tags: List<Record> = emptyList(), val sellers: List<Record> = emptyList(), val fields: List<Record> = emptyList(),
    val views: List<Record> = emptyList(), val movable: Boolean = false, val fieldsFailure: Failure? = null,
) {
    fun tagLabel(slug: String) = tags.firstOrNull { it.text("slug") == slug }?.text("label") ?: slug
}

// As in NormalizeTagSlug, a combining mark belongs to a preceding letter or number.
private val tagWord = Regex("""[\p{L}\p{N}][\p{L}\p{N}\p{M}]*""")

internal fun tagAttributes(label: String, color: String, newKind: String?): JSONObject {
    val fields = obj("label" to label, "color" to color)
    if (newKind != null) {
        val lower = Normalizer.normalize(label, Normalizer.Form.NFC).lowercase()
        val words = tagWord.findAll(Normalizer.normalize(lower, Normalizer.Form.NFC))
        fields.put("kind", newKind).put("slug", words.joinToString("-") { it.value })
    }
    return fields
}

internal suspend fun InventoryApi.tags(group: String, kind: String = "commodity"): List<Record> {
    val found = mutableListOf<Record>()
    var page = 1
    do {
        val part = recordPage("g", group, "tags", page = page, count = "tags", query = mapOf("kind" to kind, "include" to "usage"))
        found += part.entries
    } while (part.hasMore && page++ < 20)
    return found
}

internal val tagColors = linkedMapOf(
    "muted" to Color(0xFF8D8178), "red" to Color(0xFFD9534F), "orange" to Color(0xFFE58A3C), "amber" to Color(0xFFD9A514),
    "green" to Color(0xFF5E9A55), "blue" to Color(0xFF4F86C6),
)

@Composable
internal fun TagDot(color: String, modifier: Modifier = Modifier) =
    Box(modifier.size(12.dp).background(tagColors[color] ?: tagColors.getValue("muted"), CircleShape))

/** A list the user keeps in order: every row opens its form, the button adds one. */
@Composable
private fun <T> KeptList(
    title: Int, glyph: Glyph, empty: Int, emptyHint: Int, add: Int, rows: List<T>?, failure: Failure?, canWrite: Boolean, reload: () -> Unit,
    back: () -> Unit, create: () -> Unit, top: @Composable () -> Unit = {}, key: (T) -> Any, row: @Composable (T) -> Unit,
) {
    AppScreen(
        { ScreenTitle(stringResource(title)) }, back = back,
        fab = {
            if (canWrite && rows != null) ExtendedFloatingActionButton(onClick = create,
                icon = { GlyphIcon(Glyph.Add, description = stringResource(add)) }, text = { Text(stringResource(add)) })
        },
    ) { padding ->
        LazyColumn(Modifier.fillMaxSize(), contentPadding = padding.withButton()) {
            item(key = "top") {
                top()
                FailureRow(failure, reload)
                when {
                    rows == null && failure == null -> SkeletonRows(6)
                    rows?.isEmpty() == true -> EmptyInventory(glyph, stringResource(empty), stringResource(emptyHint))
                }
            }
            items(rows.orEmpty(), key = key) { Box(Modifier.animateItem(fadeInSpec = null)) { row(it) } }
        }
    }
}

/** A value from the server. [answers] counts the requests that ended, so that two equal answers are still two. */
internal class Loaded<T>(val value: T?, val failure: Failure?, val answers: Int, val reload: () -> Unit) {
    operator fun component1() = value
    operator fun component2() = failure
    operator fun component3() = reload

    /** Reads the value again while the server is [working] on it, and then calls [done]. */
    @Composable
    fun Watch(working: Boolean, done: () -> Unit = {}) {
        var watched by remember { mutableStateOf(false) }
        LaunchedEffect(answers) {
            if (working) {
                watched = true
                kotlinx.coroutines.delay(2_000)
                reload()
            } else if (watched) {
                watched = false
                done()
            }
        }
    }
}

/** Loads a value again whenever [keys] change and keeps the old one on the screen until then. */
@Composable
internal fun <T> rememberLoaded(vararg keys: Any?, load: suspend () -> T): Loaded<T> {
    var value by remember { mutableStateOf<T?>(null) }
    var failure by remember { mutableStateOf<Failure?>(null) }
    var turn by remember { mutableIntStateOf(0) }
    var answers by remember { mutableIntStateOf(0) }
    val latest by rememberUpdatedState(load)
    LaunchedEffect(*keys, turn) {
        failure = null
        attempt({ failure = it }) { value = latest() }
        answers++
    }
    return Loaded(value, failure, answers) { turn++ }
}

@Composable
internal fun itemCount(count: Int) = pluralStringResource(R.plurals.item_count, count, count)

@Composable
internal fun TagsScreen(
    group: Group, api: InventoryApi, back: () -> Unit, changed: () -> Unit, showItems: (String) -> Unit,
) {
    var kind by rememberSaveable { mutableStateOf("commodity") }
    val (rows, failure, reload) = rememberLoaded(kind) { kind to api.tags(group.slug, kind) }
    val shown = rows?.takeIf { it.first == kind }?.second
    var editing by remember { mutableStateOf<Record?>(null) }
    var creating by rememberSaveable { mutableStateOf(false) }
    fun usage(tag: Record) = tag.values.optJSONObject("meta")?.optJSONObject("usage")
        ?.optInt(if (kind == "commodity") "commodities" else "files") ?: 0
    KeptList(R.string.web_tags, Glyph.Tag, R.string.tags_empty, R.string.tags_empty_hint, R.string.add_tag, shown, failure, group.canWrite,
        reload, back, { creating = true }, top = {
            Row(Modifier.padding(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                FilterChip(kind == "commodity", { kind = "commodity" }, { Text(stringResource(R.string.items)) })
                FilterChip(kind == "file", { kind = "file" }, { Text(stringResource(R.string.files)) })
            }
        }, key = Record::id) { tag ->
        val count = usage(tag)
        ListItem(
            headlineContent = { Text(tag.text("label")) },
            supportingContent = { Text(if (kind == "commodity") itemCount(count) else pluralStringResource(R.plurals.file_count, count, count)) },
            leadingContent = { TagDot(tag.text("color")) },
            trailingContent = if (kind == "commodity" && count > 0) {
                { TextButton({ showItems(tag.text("slug")) }) { Text(stringResource(R.string.show)) } }
            } else null,
            modifier = Modifier.clickable(enabled = group.canWrite) { editing = tag },
        )
    }
    val tag = editing
    if (tag != null || creating) {
        val mutation = rememberMutation()
        fun close() { editing = null; creating = false; mutation.reset() }
        fun finish() { close(); reload(); changed() }
        RemovableForm(
            stringResource(if (tag == null) R.string.add_tag else R.string.edit_tag),
            listOf(FormLine("label", R.string.tag_name, required = true, limit = 64),
                FormLine("color", R.string.color, Input.Choice, required = true, glyph = Glyph.Palette,
                    choices = tagColors.keys.map { Choice(it, colorName(it), Glyph.Tag) })),
            mapOf("label" to tag?.text("label").orEmpty(), "color" to (tag?.text("color") ?: "muted")), mutation, ::close,
            tag?.let { stringResource(R.string.delete_tag_confirmation, it.text("label"), usage(it)) },
            { mutation.run(::finish) { api.remove("g", group.slug, "tags", tag!!.id, query = mapOf("force" to "true")) } },
        ) { values ->
            mutation.run(::finish) {
                val fields = tagAttributes(values.getValue("label"), values.getValue("color"), kind.takeIf { tag == null })
                api.saveRecord("tags", tag?.id, fields, "g", group.slug, "tags")
            }
        }
    }
}

@Composable
private fun colorName(key: String) = stringResource(when (key) {
    "red" -> R.string.color_red
    "orange" -> R.string.color_orange
    "amber" -> R.string.color_amber
    "green" -> R.string.color_green
    "blue" -> R.string.color_blue
    else -> R.string.color_gray
})

/** A form whose record can be deleted after a question. [question] is null for a new record. */
@Composable
internal fun RemovableForm(
    title: String, lines: List<FormLine>, initial: Map<String, String>, mutation: Mutation, close: () -> Unit, question: String?,
    remove: () -> Unit, save: (Map<String, String>) -> Unit,
) {
    var asking by rememberSaveable { mutableStateOf(false) }
    if (asking && question != null) ConfirmInventoryAction(R.string.delete, question, mutation.busy, mutation.failure,
        { mutation.reset(); asking = false }, remove)
    else FormSheet(title, lines, initial, mutation, close, remove = if (question == null) null else { { mutation.reset(); asking = true } }, save = save)
}

internal val sellerLines = listOf(
    FormLine("name", R.string.seller_name, required = true, limit = 100),
    FormLine("website", R.string.website, Input.Url, limit = 2048),
    FormLine("contact", R.string.contact, limit = 500),
    FormLine("note", R.string.notes, Input.Notes, limit = 2000),
)

@Composable
internal fun SellersScreen(
    group: Group, api: InventoryApi, back: () -> Unit, changed: () -> Unit, showItems: (String) -> Unit,
) {
    val (rows, failure, reload) = rememberLoaded { api.records("g", group.slug, "sellers") }
    var editing by remember { mutableStateOf<Record?>(null) }
    var creating by rememberSaveable { mutableStateOf(false) }
    KeptList(R.string.web_sellers, Glyph.Store, R.string.sellers_empty, R.string.sellers_empty_hint, R.string.add_seller, rows, failure,
        group.canWrite, reload, back, { creating = true }, key = Record::id) { seller ->
        val count = seller.int("item_count")
        ListItem(
            headlineContent = { Text(seller.text("name")) },
            supportingContent = { Text(listOf(itemCount(count), seller.text("contact")).filter(String::isNotBlank).joinToString(" · "), maxLines = 1) },
            leadingContent = { GlyphTile(Glyph.Store) },
            trailingContent = if (count > 0) { { TextButton({ showItems(seller.id) }) { Text(stringResource(R.string.show)) } } } else null,
            modifier = Modifier.clickable(enabled = group.canWrite) { editing = seller },
        )
    }
    val seller = editing
    if (seller != null || creating) {
        val mutation = rememberMutation()
        fun close() { editing = null; creating = false; mutation.reset() }
        fun finish() { close(); reload(); changed() }
        RemovableForm(
            stringResource(if (seller == null) R.string.add_seller else R.string.edit_seller), sellerLines,
            sellerLines.associate { it.key to seller?.text(it.key).orEmpty() }, mutation, ::close,
            seller?.let { pluralStringResource(R.plurals.delete_seller_confirmation, it.int("item_count"), it.text("name"), it.int("item_count")) },
            { mutation.run(::finish) { api.remove("g", group.slug, "sellers", seller!!.id) } },
        ) { values -> mutation.run(::finish) { api.saveRecord("sellers", seller?.id, JSONObject(values), "g", group.slug, "sellers") } }
    }
}

@Composable
internal fun ItemTypesScreen(group: Group, api: InventoryApi, back: () -> Unit, changed: () -> Unit, showItems: (String) -> Unit) {
    val (rows, failure, reload) = rememberLoaded { api.records("g", group.slug, "item-types") }
    var editing by remember { mutableStateOf<Record?>(null) }
    var creating by rememberSaveable { mutableStateOf(false) }
    KeptList(R.string.web_item_types, Glyph.Category, R.string.types_empty, R.string.types_empty_hint, R.string.add_type, rows, failure,
        group.canWrite, reload, back, { creating = true }, key = Record::id) { type ->
        val count = type.int("item_count")
        ListItem(
            headlineContent = { Text(itemTypeLabel(ItemType(type.text("slug"), type.text("name")))) },
            supportingContent = { Text(itemCount(count)) },
            leadingContent = { GlyphTile(typeIcons[type.text("icon")] ?: itemGlyph(type.text("slug"))) },
            trailingContent = if (count > 0) { { TextButton({ showItems(type.text("slug")) }) { Text(stringResource(R.string.show)) } } } else null,
            modifier = Modifier.clickable(enabled = group.canWrite) { editing = type },
        )
    }
    val type = editing
    if (type != null || creating) TypeSheet(group, api, type, rows.orEmpty(), { editing = null; creating = false }) {
        editing = null
        creating = false
        reload()
        changed()
    }
}

@Composable
private fun TypeSheet(group: Group, api: InventoryApi, type: Record?, all: List<Record>, close: () -> Unit, done: () -> Unit) {
    val mutation = rememberMutation()
    val shownName = type?.let { itemTypeLabel(ItemType(it.text("slug"), it.text("name"))) }.orEmpty()
    var name by rememberSaveable { mutableStateOf(shownName) }
    var icon by rememberSaveable { mutableStateOf(type?.text("icon") ?: "package") }
    var removing by rememberSaveable { mutableStateOf(false) }
    val inUse = type != null && type.int("item_count") + type.int("trashed_item_count") + type.int("draft_count") > 0
    if (removing && type != null) {
        fun remove(target: String?) = mutation.run(done) {
            api.remove("g", group.slug, "item-types", type.id, query = target?.let { mapOf("reassign_to" to it) }.orEmpty())
        }
        if (inUse) ChoiceSheet(stringResource(R.string.move_type_items, shownName), all.filter { it.id != type.id }.map {
            Choice(it.id, itemTypeLabel(ItemType(it.text("slug"), it.text("name"))), typeIcons[it.text("icon")] ?: itemGlyph(it.text("slug")))
        }, null, { removing = false }, mutation) { remove(it) }
        else ConfirmInventoryAction(R.string.delete, stringResource(R.string.delete_named_confirmation, shownName), mutation.busy,
            mutation.failure, { removing = false }) { remove(null) }
        return
    }
    AppSheet(close, stringResource(if (type == null) R.string.add_type else R.string.edit_type), mutation.busy) {
        Column(Modifier.padding(horizontal = 24.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            OutlinedTextField(name, { name = it.takeRunes(50) }, Modifier.fillMaxWidth(), enabled = !mutation.busy, singleLine = true,
                label = { Text(stringResource(R.string.type_name)) }, shape = MaterialTheme.shapes.medium)
            LazyVerticalGrid(GridCells.Adaptive(52.dp), Modifier.fillMaxWidth().heightIn(max = 260.dp),
                horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                items(typeIcons.entries.toList(), key = { it.key }) { (key, glyph) ->
                    val on = key == icon
                    val colors = MaterialTheme.colorScheme
                    Box(
                        Modifier.size(52.dp).clip(RoundedCornerShape(14.dp))
                            .background(if (on) colors.primary else colors.surfaceContainerHigh)
                            .semantics { selected = on; contentDescription = key.replace('-', ' ') }.clickable { icon = key },
                        contentAlignment = Alignment.Center,
                    ) { GlyphIcon(glyph, tint = if (on) colors.onPrimary else colors.onSurfaceVariant) }
                }
            }
            ErrorText(mutation.failure)
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                if (type != null && all.size > 1) OutlinedButton({ mutation.reset(); removing = true }, enabled = !mutation.busy,
                    colors = ButtonDefaults.outlinedButtonColors(contentColor = MaterialTheme.colorScheme.error)) { Text(stringResource(R.string.delete)) }
                Button({
                    mutation.run(done) {
                        // A built-in type keeps its translated name until the user writes another one.
                        val fields = typeAttributes(type, shownName, name, icon)
                        api.saveRecord("item_types", type?.id, fields, "g", group.slug, "item-types")
                    }
                }, Modifier.weight(1f), enabled = !mutation.busy && name.isNotBlank()) {
                    Text(stringResource(if (mutation.busy) R.string.saving else R.string.save))
                }
            }
        }
    }
}

internal val fieldTypes = linkedMapOf(
    "text" to R.string.field_text, "long_text" to R.string.field_long_text, "number" to R.string.field_number, "date" to R.string.field_date,
    "boolean" to R.string.field_boolean, "select" to R.string.field_select, "url" to R.string.field_url, "money" to R.string.field_money,
    "item_link" to R.string.field_item_link,
)

@Composable
internal fun CustomFieldsScreen(group: Group, api: InventoryApi, types: List<ItemType>, back: () -> Unit, changed: () -> Unit) {
    val (rows, failure, reload) = rememberLoaded { api.records("g", group.slug, "custom-fields") }
    var editing by remember { mutableStateOf<Record?>(null) }
    var creating by rememberSaveable { mutableStateOf(false) }
    KeptList(R.string.web_custom_fields, Glyph.Fields, R.string.fields_empty, R.string.fields_empty_hint, R.string.add_field, rows, failure,
        group.canWrite, reload, back, { creating = true }, key = Record::id) { field ->
        ListItem(
            headlineContent = { Text(field.text("name")) },
            supportingContent = {
                Text(listOfNotNull(fieldTypes[field.text("type")]?.let { stringResource(it) }, itemCount(field.int("item_count"))).joinToString(" · "))
            },
            leadingContent = { GlyphTile(Glyph.Fields) },
            modifier = Modifier.clickable(enabled = group.canWrite) { editing = field },
        )
    }
    val field = editing
    if (field != null || creating) {
        val mutation = rememberMutation()
        fun close() { editing = null; creating = false; mutation.reset() }
        fun finish() { close(); reload(); changed() }
        val options = field?.values?.optJSONArray("options")?.objects().orEmpty()
        // A saved choice keeps its server ID throughout an edit. A pasted or newly typed
        // line never inherits a removed ID, even if it has exactly the same spelling.
        var saved by rememberSaveable(field?.id) {
            mutableStateOf(options.map { it.text("id") to it.text("label") })
        }
        val templates = field?.values?.optJSONArray("templates")?.objects().orEmpty()
        val used = field?.let { it.int("item_count") + it.int("trashed_item_count") + it.int("draft_count") } ?: 0
        var losing by remember { mutableStateOf<Map<String, String>?>(null) }
        val none = Choice("", stringResource(R.string.no_value))
        // A new field can still become any type, so each type has its own line for the value an item starts with.
        val defaults = types.flatMap { type ->
            val title = stringResource(R.string.field_default, itemTypeLabel(type))
            fieldTypes.keys.filter { kind -> kind != "item_link" && (if (field == null) kind != "select" else kind == field.text("type")) }.map { kind ->
                // A default value follows the rules of the field.
                val itself = Record.of(obj("id" to kind, "type" to kind))
                FormLine(defaultKey(kind, type.id), R.string.field_default, when (kind) {
                    "long_text" -> Input.Notes
                    "number", "money" -> Input.Decimal
                    "date" -> Input.Date
                    "url" -> Input.Url
                    "boolean", "select" -> Input.Choice
                    else -> Input.Text
                }, limit = 10_000, title = title, glyph = Glyph.Fields, keepSpaces = kind == "long_text",
                    details = limitsOf(kind), choices = when (kind) {
                    "boolean" -> listOf(none, Choice("true", stringResource(R.string.yes)), Choice("false", stringResource(R.string.no)))
                    "select" -> listOf(none) + saved.map { (id, label) -> Choice(id, label.trim()) }
                    else -> emptyList()
                }, check = { text ->
                    if (kind in setOf("boolean", "select")) null else itself.problem(obj(kind to customValue(kind, text, group.currency)))
                }) { it["type"] == kind && type.id in it["templates"].orEmpty().lines() }
            }
        }
        fun kept(values: Map<String, String>) = editedChoices(saved, values["options"].orEmpty())
        fun save(values: Map<String, String>) = mutation.run(::finish) {
            val kind = field?.text("type") ?: values["type"].orEmpty()
            val body = obj("name" to values["name"], "type" to kind)
            if (kind == "select") body.put("options", JSONArray(kept(values).map { (id, label) ->
                obj("label" to label).apply { if (id != null) put("id", id) }
            }))
            body.put("templates", JSONArray(values["templates"].orEmpty().lines().filter(String::isNotEmpty).map { type ->
                val before = templates.firstOrNull { it.text("item_type_id") == type }
                val text = values[defaultKey(kind, type)].orEmpty()
                obj("item_type_id" to type, "default_value" to when {
                    kind == "text" || kind == "long_text" -> textDefault(text, before?.opt("default_value"))
                    text.isBlank() || kind == "select" && kept(values).none { it.first == text } -> null
                    kind == "boolean" -> text.toBooleanStrict()
                    kind == "money" -> obj("amount" to text.asAmount(),
                        "currency" to (before?.optJSONObject("default_value")?.text("currency")?.ifBlank { null } ?: group.currency))
                    kind == "number" -> text.asAmount()
                    else -> text
                })
            }))
            api.saveRecord("custom_fields", field?.id, body, "g", group.slug, "custom-fields")
        }
        val lines = listOfNotNull(
            FormLine("name", R.string.field_name, required = true, limit = 60),
            FormLine("type", R.string.field_type, Input.Choice, required = true, glyph = Glyph.Fields,
                choices = fieldTypes.map { (key, label) -> Choice(key, stringResource(label)) }).takeIf { field == null },
            FormLine("options", if (options.isEmpty()) R.string.field_options else R.string.field_add_choices,
                Input.Notes, required = saved.isEmpty(), limit = 10_000, hint = R.string.field_options_hint,
                before = { enabled ->
                    SavedChoices(saved, enabled) { saved = it; mutation.reset() }
                }, checkBlank = true, check = { added ->
                    if (validChoices(editedChoices(saved, added))) null else R.string.field_distinct_choices
                }) { it["type"] == "select" },
            FormLine("templates", R.string.field_types_shown, Input.Options, choices = types.map { Choice(it.id, itemTypeLabel(it)) }),
        ) + defaults
        RemovableForm(
            stringResource(if (field == null) R.string.add_field else R.string.edit_field), lines,
            mapOf("name" to field?.text("name").orEmpty(), "type" to (field?.text("type") ?: "text"),
                "options" to "", "templates" to templates.joinToString("\n") { it.text("item_type_id") }) + templates.associate {
                    val value = customValues(listOf(field!!), obj(field.id to it.opt("default_value")), group.currency)
                    defaultKey(field.text("type"), it.text("item_type_id")) to (value.optJSONObject(field.id)?.text("amount") ?: value.text(field.id))
                },
            mutation, ::close, field?.let { pluralStringResource(R.plurals.delete_field_confirmation, used, it.text("name"), used) },
            {
                mutation.run(::finish) {
                    api.remove("g", group.slug, "custom-fields", field!!.id,
                        query = if (used > 0) mapOf("delete_values" to "true", "expected_values" to used.toString()) else emptyMap())
                }
            },
        ) { values ->
            val ids = kept(values).map { it.first }
            if (field?.text("type") == "select" && options.any { it.text("id") !in ids && it.optInt("item_count") > 0 }) losing = values
            else save(values)
        }
        losing?.let { values ->
            val ids = kept(values).map { it.first }
            val removed = options.filter { it.text("id") !in ids }
            val items = removed.sumOf { it.optInt("item_count") }
            ConfirmInventoryAction(R.string.save, pluralStringResource(R.plurals.removed_options, items,
                removed.filter { it.optInt("item_count") > 0 }.joinToString(", ") { it.text("label") }, items), mutation.busy, mutation.failure,
                { losing = null; mutation.reset() }) { save(values) }
        }
    }
}

internal fun editedChoices(saved: List<Pair<String, String>>, added: String): List<Pair<String?, String>> =
    saved.map { (id, label) -> id to label.trim() } +
        added.lines().map(String::trim).filter(String::isNotEmpty).map { null to it }

internal fun validChoices(choices: List<Pair<String?, String>>): Boolean {
    val seen = mutableSetOf<String>()
    return choices.all { (_, label) -> label.isNotBlank() && seen.add(Normalizer.normalize(label, Normalizer.Form.NFC)) }
}

@Composable
private fun SavedChoices(rows: List<Pair<String, String>>, enabled: Boolean, change: (List<Pair<String, String>>) -> Unit) {
    rows.forEachIndexed { index, (id, label) ->
        key(id) {
            fun move(to: Int) = change(rows.toMutableList().apply { add(to, removeAt(index)) })
            OutlinedTextField(label, { input ->
                change(rows.toMutableList().apply { this[index] = id to input.replace("\n", " ").replace("\r", " ").takeRunes(10_000) })
            }, Modifier.fillMaxWidth(), enabled = enabled, label = { Text(stringResource(R.string.field_choice)) },
                singleLine = true, shape = MaterialTheme.shapes.medium, trailingIcon = {
                    Row {
                        IconButton({ move(index - 1) }, enabled = enabled && index > 0) {
                            GlyphIcon(Glyph.Down, Modifier.rotate(180f), description = stringResource(R.string.field_move_up))
                        }
                        IconButton({ move(index + 1) }, enabled = enabled && index < rows.lastIndex) {
                            GlyphIcon(Glyph.Down, description = stringResource(R.string.field_move_down))
                        }
                        IconButton({ change(rows.filterNot { it.first == id }) }, enabled = enabled) {
                            GlyphIcon(Glyph.Delete, description = stringResource(R.string.delete))
                        }
                    }
                })
        }
    }
}

internal fun typeAttributes(type: Record?, shownName: String, name: String, icon: String): JSONObject = JSONObject().apply {
    if (type == null || icon != type.text("icon")) put("icon", icon)
    if (type == null || name.trim() != shownName) put("name", name.trim())
}

// Empty text is a value on the server. An empty field without an existing empty default clears it.
internal fun textDefault(text: String, before: Any?): String? = text.takeIf { it.isNotEmpty() || before == "" }

private fun defaultKey(kind: String, type: String) = "default/$kind/$type"

/**
 * The values of an item with the ones its type starts with. A value that is there already stays.
 */
internal fun withDefaults(fields: List<Record>, type: String, values: JSONObject): JSONObject = JSONObject(values.toString()).apply {
    fields.forEach { field ->
        val template = field.values.optJSONArray("templates")?.objects()?.firstOrNull { it.text("item_type_id") == type } ?: return@forEach
        if (text(field.id).isBlank() && !template.isNull("default_value")) put(field.id, template.get("default_value"))
    }
}

/** Matches the written lines to the options there were: by text first, then a renamed line by its place. */
internal fun keepOptions(before: List<Pair<String, String>>, written: List<String>): List<Pair<String?, String>> {
    val byLabel = before.associate { (id, label) -> label to id }
    val taken = written.mapNotNull(byLabel::get).toMutableSet()
    return written.mapIndexed { index, label ->
        val id = byLabel[label] ?: before.getOrNull(index)?.first?.takeIf { written.size >= before.size && it !in taken }
        if (id != null) taken += id
        id to label
    }
}

/** The value of an own field as text, or an empty string when the item has none. */
@Composable
internal fun customFieldText(field: Record, values: JSONObject, lookups: ItemLookups): String {
    if (values.isNull(field.id)) return ""
    val value = values.text(field.id)
    return when (field.text("type")) {
        "boolean" -> stringResource(if (value == "true") R.string.yes else R.string.no)
        "date" -> trackingDate(value)
        "select" -> field.values.optJSONArray("options")?.objects().orEmpty().firstOrNull { it.text("id") == value }?.text("label") ?: value
        "money" -> values.optJSONObject(field.id)?.let { money(it.text("amount"), it.text("currency")) } ?: value
        "item_link" -> stringResource(R.string.linked_item)
        else -> value
    }
}

@Composable
internal fun SavedViewsScreen(group: Group, api: InventoryApi, back: () -> Unit, changed: () -> Unit, open: (Record) -> Unit) {
    val (rows, failure, reload) = rememberLoaded { api.records("g", group.slug, "saved-views") }
    var editing by remember { mutableStateOf<Record?>(null) }
    AppScreen({ ScreenTitle(stringResource(R.string.saved_views)) }, back = back) { padding ->
        LazyColumn(Modifier.fillMaxSize(), contentPadding = padding) {
            item {
                FailureRow(failure, reload)
                when {
                    rows == null && failure == null -> SkeletonRows(5)
                    rows?.isEmpty() == true -> EmptyInventory(Glyph.Bookmark, stringResource(R.string.views_empty), stringResource(R.string.views_empty_hint))
                }
            }
            items(rows.orEmpty(), key = Record::id) { view ->
                ListItem(
                    headlineContent = { Text(view.text("name")) },
                    supportingContent = { Text(stringResource(if (view.flag("shared")) R.string.view_shared else R.string.view_private)) },
                    leadingContent = { GlyphTile(Glyph.Bookmark) },
                    trailingContent = if (view.flag("can_edit")) {
                        { IconButton({ editing = view }) { GlyphIcon(Glyph.Edit, description = stringResource(R.string.edit_view)) } }
                    } else null,
                    modifier = Modifier.animateItem(fadeInSpec = null).clickable(enabled = view.values.isNull("query_error")) { open(view) },
                )
            }
        }
    }
    editing?.let { view ->
        ViewForm(group, api, view, view.text("query"), { editing = null }) { editing = null; reload(); changed() }
    }
}

/** Keeps the filters of the list under a name, or changes a kept view. */
@Composable
internal fun ViewForm(group: Group, api: InventoryApi, view: Record?, query: String, close: () -> Unit, done: () -> Unit) {
    val mutation = rememberMutation()
    RemovableForm(
        stringResource(if (view == null) R.string.save_view else R.string.edit_view),
        listOfNotNull(FormLine("name", R.string.view_name, required = true, limit = 60),
            FormLine("shared", R.string.view_share, Input.Switch, hint = R.string.view_share_hint).takeIf { group.canWrite }),
        mapOf("name" to view?.text("name").orEmpty(), "shared" to (view?.flag("shared") == true).toString()), mutation, close,
        view?.takeIf { it.flag("can_delete") }?.let { stringResource(R.string.delete_named_confirmation, it.text("name")) },
        { mutation.run(done) { api.remove("g", group.slug, "saved-views", view!!.id) } },
    ) { values ->
        mutation.run(done) {
            val fields = obj("name" to values["name"], "shared" to (values["shared"] == "true"))
            if (view == null) fields.put("query", query).put("show_in_sidebar", true)
            api.saveRecord("saved_views", view?.id, fields, "g", group.slug, "saved-views")
        }
    }
}
