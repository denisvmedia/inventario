package uk.vojt.denis.inventario

import android.content.Intent
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.core.net.toUri
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import org.json.JSONObject
import java.time.LocalDate
import java.time.ZoneId

private const val DELIVERY_GUIDE =
    "https://denisvmedia.github.io/inventario/edge/documents-from-other-systems/#choose-when-and-where-to-send"

/** The webhook parameters of Paperless-ngx: the field of the intake endpoint and the template that fills it. */
private val paperlessFields = listOf(
    "title" to "{{doc_title}}",
    "document_id" to "{{doc_id}}",
    "source_system" to "paperless-ngx",
    "source_name" to "Paperless-ngx",
    "source_url" to "{{doc_url}}",
    "seller" to "{{correspondent}}",
    "purchase_date" to "{{created}}",
    "asset_id" to "{{ custom_fields | get_cf_value(\"Inventario asset ID\", \"\") }}",
    "amount" to "{{ custom_fields | get_cf_value(\"Price\", \"\") }}",
    "warranty_expires_at" to "{{ custom_fields | get_cf_value(\"Warranty until\", \"\") }}",
    "document_type" to "{% if document_type == \"Invoice\" %}invoice{% elif document_type == \"Warranty\" %}warranty" +
        "{% elif document_type == \"Manual\" %}manual{% endif %}",
    "serial_number" to "{{ custom_fields | get_cf_value(\"Serial number\", \"\") }}",
    "notes" to "{{ custom_fields | get_cf_value(\"Inventario notes\", \"\") }}",
)

internal val tokenScopes = listOf("read_only" to R.string.token_read, "read_write" to R.string.token_write, "intake" to R.string.token_intake)

/**
 * A new access token, from the request for it until the person has copied it. The server shows the secret once, so it and the request that
 * brings it stay when the system builds the screen again. It is only in memory.
 */
internal class NewToken : ViewModel() {
    val mutation = Mutation(viewModelScope)
    var id = ""
        private set
    var secret by mutableStateOf("")
        private set
    var copied by mutableStateOf(false)
    /** Whether the page asks if it may go without a copy. */
    var leaving by mutableStateOf(false)

    /** Whether the secret would be lost with the page. */
    val unsaved get() = secret.isNotEmpty() && !copied

    fun create(api: InventoryApi, body: JSONObject) = mutation.run({}) {
        val answer = api.call("users", "me", "api-tokens", method = "POST", body = body)
        id = answer.getJSONObject("token").text("id")
        secret = answer.getString("secret")
    }

    fun forget() { id = ""; secret = ""; copied = false; leaving = false }
}

/**
 * The way [back] from a page with a new [token]. It asks first while the secret is not copied: an accidental gesture would cost a new token
 * and leave one behind that nobody can use. [hold] takes the rail of a wide screen away until then, because it leads past the question.
 */
@Composable
internal fun wayBack(token: NewToken, hold: (Boolean) -> Unit, back: () -> Unit): () -> Unit {
    DisposableEffect(token.unsaved) { hold(token.unsaved); onDispose { hold(false) } }
    fun leave() { if (token.unsaved) token.leaving = true else back() }
    BackHandler(token.unsaved, ::leave)
    if (token.leaving) AlertDialog(
        onDismissRequest = { token.leaving = false },
        title = { Text(stringResource(R.string.leave_token)) },
        text = { Text(stringResource(R.string.leave_token_hint)) },
        confirmButton = { TextButton({ token.forget(); back() }) { Text(stringResource(R.string.leave)) } },
        dismissButton = { TextButton({ token.leaving = false }) { Text(stringResource(R.string.cancel)) } },
    )
    return ::leave
}

/** Creates [token]. [only] fixes it to deliveries into one inventory. The sheet closes when the server has sent the secret. */
@Composable
internal fun TokenSheet(api: InventoryApi, groups: List<Group>, only: Group?, name: String, token: NewToken, close: () -> Unit) {
    val mutation = token.mutation
    LaunchedEffect(token.secret) { if (token.secret.isNotEmpty()) close() }
    val (me, _, reloadMe) = rememberLoaded { Record.of(api.call("auth", "me")) }
    val (mfa) = rememberLoaded { api.call("auth", "mfa", "status") }
    // The server also says that it wants a code when the app could not find out.
    var codeWanted by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(mutation.failure) {
        if (mutation.failure == Failure.WrongCode) codeWanted = true
        // The account has got a password since the profile was loaded.
        if (mutation.failure == Failure.WrongPassword && me?.hasPassword == false) reloadMe()
    }
    FormSheet(stringResource(R.string.create_token), listOfNotNull(
        FormLine("name", R.string.token_name, required = true, limit = 100),
        FormLine("scope", R.string.token_scope, Input.Choice, required = true, glyph = Glyph.Key,
            choices = tokenScopes.map { (key, label) -> Choice(key, stringResource(label)) }).takeIf { only == null },
        // The server binds a delivery token to one inventory. For the others the limit is optional.
        FormLine("group_id", R.string.token_inventory, Input.Choice, required = true, glyph = Glyph.Box,
            choices = groups.filter(Group::canWrite).map { Choice(it.id, it.name, Glyph.Box) }, refused = setOf(Failure.TokenInventory),
            shown = { it["scope"] == "intake" && only == null }),
        FormLine("expires_at", R.string.token_expiry, Input.Date),
        FormLine("current_password", R.string.current_password, Input.Password, required = me != null,
            refused = setOf(Failure.WrongPassword)).takeIf { me?.hasPassword != false },
        secondStepLine().takeIf { codeWanted || mfa?.text("state") == "active" },
    ), mapOf("name" to name, "scope" to if (only == null) "read_only" else "intake", "group_id" to only?.id.orEmpty(),
        "expires_at" to LocalDate.now().plusDays(90).toString()), mutation, { mutation.reset(); close() }, R.string.create) { values ->
        val fields = if (values["scope"] == "intake") values else values - "group_id"
        val body = JSONObject((fields - SECOND_STEP).filterValues(String::isNotBlank))
        values[SECOND_STEP]?.takeIf(String::isNotBlank)?.let { code -> body.put(secondStepField(code), code) }
        values["expires_at"]?.takeIf(String::isNotBlank)?.let { day ->
            body.put("expires_at", LocalDate.parse(day).plusDays(1).atStartOfDay(ZoneId.systemDefault()).toInstant().toString())
        }
        token.create(api, body)
    }
}

/** What another program needs to send receipts and invoices to the inbox of this inventory. */
@Composable
internal fun DeliveryScreen(group: Group, api: InventoryApi, message: SnackbarHostState, hold: (Boolean) -> Unit, back: () -> Unit) {
    val context = LocalContext.current
    var creating by rememberSaveable { mutableStateOf(false) }
    val new = viewModel { NewToken() }
    val (tokens, failure, reload) = rememberLoaded(new.secret) {
        api.call("users", "me", "api-tokens").optJSONArray("tokens")?.objects().orEmpty().map(Record::of)
            .filter { it.text("scope") == "intake" && it.text("group_id") == group.id }
    }
    // parity-ops: none, the address is shown for the program that delivers the documents
    val address = api.connection.endpoint.api("g", group.slug, "intake").toString()
    val title = stringResource(R.string.delivery)
    AppScreen({ ScreenTitle(title) }, back = wayBack(new, hold, back), actions = {
        // Paperless is set up on a computer, so the texts have to get there.
        IconButton({
            shareText(context, (listOf("URL" to address, "Authorization" to "Bearer <token>") + paperlessFields)
                .joinToString("\n") { (key, value) -> "$key: $value" })
        }) { GlyphIcon(Glyph.Share, description = stringResource(R.string.share)) }
    }) { padding ->
        LazyColumn(Modifier.fillMaxSize(), contentPadding = padding) {
            item {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Text(stringResource(R.string.delivery_intro), color = MaterialTheme.colorScheme.onSurfaceVariant)
                    if (new.secret.isNotEmpty()) {
                        Text(stringResource(R.string.token_once))
                        SecretRow("Authorization", "Bearer ${new.secret}", message) { new.copied = true }
                    }
                    Button({ new.forget(); creating = true }, Modifier.fillMaxWidth(), enabled = !new.unsaved) { Text(stringResource(R.string.delivery_token)) }
                    SecretRow(stringResource(R.string.delivery_address), address, message)
                }
                FailureRow(failure, reload)
            }
            items(tokens.orEmpty(), key = Record::id) { token ->
                val used = token.text("last_used_at")
                ListItem(headlineContent = { Text(token.text("name")) }, leadingContent = { GlyphTile(Glyph.Key) }, supportingContent = {
                    Text(if (used.isBlank()) stringResource(R.string.token_unused) else stringResource(R.string.token_used, momentText(used)))
                })
            }
            item {
                SectionTitle("Paperless-ngx")
                Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(stringResource(R.string.delivery_paperless), color = MaterialTheme.colorScheme.onSurfaceVariant)
                    TextButton({
                        runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, DELIVERY_GUIDE.toUri())) }
                    }, contentPadding = PaddingValues(0.dp)) { Text(stringResource(R.string.delivery_guide)) }
                }
            }
            items(paperlessFields, key = { it.first }) { (key, value) ->
                Box(Modifier.padding(horizontal = 16.dp, vertical = 4.dp)) { SecretRow(key, value, message) }
            }
        }
    }
    if (creating) TokenSheet(api, listOf(group), group, "Paperless-ngx, ${group.name}".takeRunes(100), new) { creating = false }
}
