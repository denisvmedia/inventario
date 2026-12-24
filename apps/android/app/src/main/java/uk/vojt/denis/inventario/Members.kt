package uk.vojt.denis.inventario

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch

internal val roles = linkedMapOf(
    "viewer" to (R.string.role_viewer to R.string.role_viewer_hint), "user" to (R.string.role_user to R.string.role_user_hint),
    "admin" to (R.string.role_admin to R.string.role_admin_hint), "owner" to (R.string.role_owner to R.string.role_owner_hint),
)

@Composable
internal fun roleName(role: String) = roles[role]?.let { stringResource(it.first) } ?: role

/** The roles that a member can get. Only an [owner] makes another one. */
internal fun rolesToGive(owner: Boolean) = roles.keys.filter { it != "owner" || owner }

/** The roles of an invitation, which makes nobody an owner. */
internal val rolesToInvite = roles.keys - "owner"

@Composable
internal fun roleChoices(keys: Collection<String>) = keys.map { key ->
    val (name, hint) = roles.getValue(key)
    Choice(key, stringResource(name), description = stringResource(hint))
}

@Composable
internal fun MembersScreen(
    group: Group, me: Account, endpoint: Endpoint, api: InventoryApi, message: SnackbarHostState, back: () -> Unit,
) {
    val context = LocalContext.current
    val resources = LocalResources.current
    val scope = rememberCoroutineScope()
    val (members, failure, reload) = rememberLoaded { api.records("groups", group.id, "members") }
    val (invites, inviteFailure, reloadInvites) = rememberLoaded {
        if (group.canManagePlaces) api.records("groups", group.id, "invites").filter { it.text("used_at").isBlank() } else emptyList()
    }
    var chosen by remember { mutableStateOf<Record?>(null) }
    var invite by remember { mutableStateOf<Record?>(null) }
    var inviting by rememberSaveable { mutableStateOf(false) }
    var step by rememberSaveable { mutableStateOf("") }
    val mutation = rememberMutation()
    fun link(record: Record) = endpoint.site("invite", record.text("token")).toString()
    fun close() { chosen = null; invite = null; inviting = false; step = ""; mutation.reset() }
    fun finish(text: Int) { close(); reload(); reloadInvites(); scope.launch { message.showSnackbar(resources.getString(text)) } }
    // After a refusal the members on the screen may be old.
    fun change(done: Int, action: suspend () -> Unit) = mutation.run({ finish(done) }) {
        try { action() } catch (error: AppError) { reload(); throw error }
    }

    AppScreen(
        { ScreenTitle(stringResource(R.string.members)) }, back = back,
        fab = {
            if (group.canManagePlaces) ExtendedFloatingActionButton(onClick = { mutation.reset(); inviting = true }, text = { Text(stringResource(R.string.invite)) },
                icon = { GlyphIcon(Glyph.PersonAdd, description = stringResource(R.string.invite)) })
        },
    ) { padding ->
        LazyColumn(Modifier.fillMaxSize(), contentPadding = padding.withButton()) {
            item {
                FailureRow(failure ?: inviteFailure, { reload(); reloadInvites() })
                if (members == null && failure == null) SkeletonRows(4)
            }
            items(members.orEmpty(), key = Record::id) { member ->
                val user = member.values.optJSONObject("user")
                val own = member.text("member_user_id") == me.id
                val name = user?.text("name").orEmpty().ifBlank { user?.text("email").orEmpty() }
                val editable = group.canChangeMember(member.text("role"), own)
                ListItem(
                    headlineContent = { Text(if (own) stringResource(R.string.member_you, name) else name) },
                    supportingContent = { Text(user?.text("email").orEmpty()) },
                    leadingContent = { Avatar(name, 40.dp, "", own = own) },
                    trailingContent = { Text(roleName(member.text("role")), style = MaterialTheme.typography.labelLarge) },
                    modifier = Modifier.clickable(enabled = editable) { mutation.reset(); step = ""; chosen = member },
                )
            }
            if (!invites.isNullOrEmpty()) item { SectionLabel(stringResource(R.string.pending_invites)) }
            items(invites.orEmpty(), key = { "invite-${it.id}" }) { record ->
                ListItem(
                    headlineContent = { Text(record.text("invitee_email").ifBlank { stringResource(R.string.invite_link) }) },
                    supportingContent = {
                        Text(stringResource(R.string.invite_details, roleName(record.text("role").ifBlank { "user" }), trackingDate(record.text("expires_at"))))
                    },
                    leadingContent = { GlyphTile(Glyph.Mail) },
                    modifier = Modifier.clickable { mutation.reset(); invite = record },
                )
            }
        }
    }
    val member = chosen?.let { old -> members?.find { it.id == old.id } ?: old }
    when {
        inviting -> FormSheet(stringResource(R.string.invite), listOf(
            FormLine("role", R.string.role, Input.Choice, required = true, choices = roleChoices(rolesToInvite), glyph = Glyph.Group),
            FormLine("email", R.string.invite_email, Input.Email, limit = 254, hint = R.string.invite_email_hint),
        ), mapOf("role" to "user"), mutation, ::close, R.string.create_invite) { values ->
            mutation.run({ finish(R.string.invite_created) }) {
                val fields = obj("role" to values["role"])
                if (values["email"].orEmpty().isNotBlank()) fields.put("email", values["email"])
                val made = Record.of(api.call("groups", group.id, "invites", method = "POST",
                    body = obj("data" to obj("type" to "invites", "attributes" to fields))).resource())
                if (values["email"].orEmpty().isBlank()) shareText(context, link(made))
            }
        }
        member != null && step == "role" -> ChoiceSheet(stringResource(R.string.role), roleChoices(rolesToGive(group.isOwner)), member.text("role"), ::close) { role ->
            step = ""
            change(R.string.changes_saved) {
                api.call("groups", group.id, "members", member.text("member_user_id"), method = "PATCH",
                    body = obj("data" to obj("type" to "memberships", "attributes" to obj("role" to role))))
            }
        }
        member != null && step == "remove" -> ConfirmInventoryAction(R.string.remove_member,
            stringResource(R.string.remove_member_confirmation, member.values.optJSONObject("user")?.text("email").orEmpty()),
            mutation.busy, mutation.failure, ::close) {
            change(R.string.member_removed) { api.remove("groups", group.id, "members", member.text("member_user_id")) }
        }
        member != null -> AppSheet(::close, member.values.optJSONObject("user")?.text("name")) {
            Box(Modifier.padding(horizontal = 24.dp)) { ErrorText(mutation.failure) }
            SheetAction(Glyph.Key, stringResource(R.string.change_role), roleName(member.text("role")), enabled = !mutation.busy) { mutation.reset(); step = "role" }
            SheetAction(Glyph.Delete, stringResource(R.string.remove_member), danger = true, enabled = !mutation.busy) { mutation.reset(); step = "remove" }
        }
        invite != null -> AppSheet(::close, stringResource(R.string.invite)) {
            val record = invite!!
            SheetAction(Glyph.Share, stringResource(R.string.share_link)) { shareText(context, link(record)); close() }
            if (record.text("invitee_email").isNotBlank()) SheetAction(Glyph.Mail, stringResource(R.string.resend_invite), enabled = !mutation.busy) {
                mutation.run({ finish(R.string.invite_sent) }) { api.call("groups", group.id, "invites", record.id, "resend", method = "POST") }
            }
            SheetAction(Glyph.Delete, stringResource(R.string.revoke_invite), danger = true, enabled = !mutation.busy) {
                mutation.run({ finish(R.string.invite_revoked) }) { api.remove("groups", group.id, "invites", record.id) }
            }
            Box(Modifier.padding(horizontal = 24.dp)) { ErrorText(mutation.failure) }
        }
    }
}

internal fun shareText(context: android.content.Context, text: String) {
    val send = android.content.Intent(android.content.Intent.ACTION_SEND).setType("text/plain")
        .putExtra(android.content.Intent.EXTRA_TEXT, text)
    context.startActivity(android.content.Intent.createChooser(send, null))
}
