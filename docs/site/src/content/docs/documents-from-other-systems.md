---
title: Documents from other systems
description: Send documents to the Inventario inbox or attach them directly to existing items by asset ID.
---

Another system that keeps your documents, such as
[Paperless-ngx](https://docs.paperless-ngx.com/), can send each invoice or
receipt to Inventario. A document sent without an asset ID can become a
[draft of a new item](../items/#drafts-of-a-new-item) in the group's
[Inbox](../inbox/), with the document attached and the details the other
system knows already filled in. You finish the draft like any other. Groups
can also [scan delivered attachments](#scan-delivered-documents) before making drafts.

The other system calls one endpoint with a [personal API token](../api-tokens/).
Inventario never calls the other system back: it does not open the document's
address, and it does not need to reach the other system at all.

## What the draft holds

| Sent field | Becomes |
| --- | --- |
| `title` | The draft's name. |
| `source_url` | The first of the draft's **Links**. |
| `seller` | The draft's seller: set when the group already has a seller of that name, otherwise offered on the **Purchase** step of the draft, where you can create it. |
| `purchase_date` | The purchase date. |
| `amount`, `currency` | The original price and its currency. |
| `warranty_expires_at` | The warranty end date. |
| `serial_number` | The serial number. |
| `notes` | The draft's **Notes**. |
| `document_type` | The kind tag on the attached file. The file category comes from its MIME type. |
| `file` | The document itself, attached to the draft as a file of the group. |

A delivery that goes straight to a draft fills only the fields the sender
provides. You can fill in the remaining fields when you finish the item.
Look for this delivery under **Inbox → Drafts**. **Added from files** lists
file uploads and scanned deliveries.

The draft's row in the inbox says where it came from, for example **From
Paperless-ngx**, and links to the document there when its address was sent.
The item you make from the draft keeps that link as its **Source** on the
**Details** tab.

When the delivery includes `source_url`, the document also appears under
**Files → Linked documents** after you finish the draft. If a scan produces
several items, each has the same document link. Paste that address on another
item to share the link, then use **Also on** to find the other items.
See [Link an external document](../files-and-photos/#link-an-external-document).

![The Drafts tab of the inbox with a draft marked From Paperless-ngx](../../assets/screenshots/inbox-drafts.png)

![An item made from a delivered draft, with Paperless-ngx as its Source on the Details tab](../../assets/screenshots/item-source.png)

## Attach to an existing item

Send `asset_id` with the item's **Asset ID**, for example `A-0042`. Inventario
attaches the file under **Files** and adds the `document_type` tag when
provided. An address sent as `source_url` appears under **Linked documents**.
You can send either one or both. The item keeps its values, and the delivery
creates no inbox draft or scan.

Enter the asset ID before the first delivery. If you send the same document
again with another ID, Inventario keeps the original association. To correct
an attachment, link the file or address to the right item, then remove its
link from the wrong one. See [Files and photos](../files-and-photos/).

## Set it up

1. In Inventario, open **Group settings → Documents from other systems** in
   the group that should receive the documents. Click **Create delivery token**
   and confirm your credentials. The token can deliver documents to this group.
2. Copy the full **Authorization** value while it is displayed. The secret
   is shown once. Copy the **Webhook URL** and use the provided switches and
   parameters to [configure the Paperless-ngx webhook](#configure-the-webhook).
3. After the first delivery, refresh **Delivery token activity** and check
   the token's last-used time. Open the **Inbox** to review the resulting draft.

![Group settings with the delivery token action, Paperless-ngx instructions, and token activity](../../assets/screenshots/group-document-delivery-setup.png)

For a manual setup or a different sender:

1. In Inventario, create a token under **Preferences → Privacy & security →
   API tokens** (see [Settings & account](../settings-and-account/#api-tokens)).
   Choose **Deliver documents only** access and limit it to the group the documents
   belong in. The account the token belongs to needs a role in that group that
   can add items, so not **Viewer**.
2. Find the group's slug in the browser. It is the part after `/g/` in
   the address of any page in the group.
3. Point the other system at
   `https://inventario.example.com/api/v1/g/<group slug>/intake` with the
   header `Authorization: Bearer <token>`, and send the fields below.

## Paperless-ngx

This recipe requires [Paperless-ngx 3.6.2](https://github.com/paperless-ngx/paperless-ngx/releases/tag/v3.6.2) or later.
Paperless-ngx sends the request to Inventario. A Paperless server on your
home network can send to a hosted Inventario instance at its public HTTPS
address. Inventario stores the delivered fields and any attached file.

### Choose when and where to send

1. In **Workflows**, create one workflow per Inventario group. The group
   slug in the webhook address determines the destination.
2. Use a **Manual** trigger. When a document has been reviewed and its
   fields are ready, choose **Actions → Run workflow** on the document or
   select several documents and run it from the list.
3. Filter the trigger to keep each group's deliveries separate. For
   example, tag documents for the Home group with `inventario-home` and
   select that tag under **Any Tags**. You can also filter by document
   type, correspondent, storage path, or a custom field query.
4. Keep trigger filters enabled when running the workflow. From a single
   document, clear the option to ignore those filters. The document list
   applies them by default.

Use **Document Added** to deliver when a document arrives. Use **Document
Updated** to keep an untouched draft current when you correct values in
Paperless-ngx. [Sending a document again](#sending-a-document-again) explains
which edits Inventario applies. **Consumption Started** offers filters for a
file name, path, or mail rule before Paperless-ngx reads the document metadata.

### Configure the webhook

- Set **Webhook url** to
  `https://inventario.example.com/api/v1/g/<group slug>/intake`.
- Turn on **Use parameters for webhook body**.
- Turn on **Include document** and turn off **Send webhook payload as JSON**
  to send the original file.
- Under **Webhook headers**, add `Authorization` with the value
  `Bearer inv_pat_…` using the token limited to this group.

Paperless-ngx shares workflows across users with permission to manage them.
Those users can see webhook headers and their tokens. Create a token for
each workflow and revoke it when you remove the workflow. See
[Workflow permissions](https://docs.paperless-ngx.com/usage/#workflow-permissions).

Add the **Webhook params** in the order shown. When Paperless-ngx cannot
render a value, it can omit that field and the fields after it.

| Name | Value |
| --- | --- |
| `title` | `{{doc_title}}` |
| `document_id` | `{{doc_id}}` |
| `source_system` | `paperless-ngx` |
| `source_instance` | A fixed name for this Paperless installation, for example `home` |
| `source_name` | `Paperless-ngx` |
| `source_url` | `{{doc_url}}` |
| `seller` | `{{correspondent}}` |
| `purchase_date` | `{{created}}` |

To use the same workflow for documents that belong to an existing item,
create a text custom field named **Inventario asset ID** in Paperless-ngx.
Add the webhook param `asset_id` after `purchase_date`, with value
`{{ custom_fields | get_cf_value("Inventario asset ID", "") }}`.
Fill in the asset ID on the Paperless document before running the workflow.
Leave the field empty to use the inbox.

Keep `source_instance` stable. Changing it gives each document a new identity
in Inventario. If a workflow already sends documents without it, keep that
field omitted to preserve their identities.

Set `PAPERLESS_URL` to the address people use to open Paperless-ngx.
If that setting is missing, omit `source_url` from the parameters.
For Inventario on your local network, keep the default
`PAPERLESS_WEBHOOKS_ALLOW_INTERNAL_REQUESTS=true`. If you set
`PAPERLESS_WEBHOOKS_ALLOWED_PORTS`, include Inventario's port.

To deliver a price from a monetary custom field named **Price**, add
`amount` with the value `{{ custom_fields | get_cf_value("Price", "") }}`.
The value arrives with its currency, for example `EUR12.30`.

To send more fields, add these parameters after the required ones. Match
the names of your Paperless-ngx custom fields and document types.

- For `warranty_expires_at`, use a date field such as **Warranty until**
  with `{{ custom_fields | get_cf_value("Warranty until", "") }}`.
- For `document_type`, map your document type names to the accepted kinds.
  For example, use
  `{% if document_type == "Invoice" %}invoice{% elif document_type == "Warranty" %}warranty{% elif document_type == "Manual" %}manual{% endif %}`.
- For `serial_number`, use a text field such as **Serial number** with
  `{{ custom_fields | get_cf_value("Serial number", "") }}`.
- For `notes`, use a long-text field such as **Inventario notes** with
  `{{ custom_fields | get_cf_value("Inventario notes", "") }}`.
  Paperless-ngx has no workflow placeholder for its built-in document notes.

Paperless-ngx 3.6.2 keeps an identifier such as `A-0042`. In a long-text test
it replaced slashes and colons with dashes, removed line breaks and kept
the first 255 characters. Use a short note or finish editing it in Inventario.
Adding these fields to a workflow can update an untouched draft the next
time Paperless-ngx sends the document. See
[Sending a document again](#sending-a-document-again).

### Keep a copy or deliver a link

With **Include document** on, the draft contains a copy of the original file.
The copy counts toward group storage and stays available if the document is
deleted from Paperless-ngx. Open it in the file preview when its format is supported.

For a link-only draft, turn **Include document** off and keep `source_url`.
You can turn **Send webhook payload as JSON** on in this mode. The draft
shows the link without a file preview or thumbnail. Members who follow it
need access to the document in Paperless-ngx.

To use the address on an existing item or share it across items, see
[Link an external document](../files-and-photos/#link-an-external-document).

On the finished item, you can rename or remove that link under
**Linked documents**. Resending the delivery preserves your name and
any link you removed from the item.

After an export and import into a fresh Paperless-ngx database, a new document
can reuse the number of a document permanently deleted before export. If the
restored server uses the same address, check links to documents deleted before
export. An old link can open a different document.

### Handle timeouts and large batches

Paperless-ngx allows five seconds for each step such as connecting,
sending a part of the request, or waiting for the response. Enter the final
Inventario address, since the webhook does not follow redirects. An HTTP
error can trigger up to three retries. Paperless-ngx logs timeouts and
connection errors without retrying.

Once Inventario has received the complete request and stored any attached
file, it has up to two minutes to finish the delivery, even if Paperless-ngx
stops waiting. An interrupted upload creates no draft. If Paperless-ngx logs
a timeout, check the inbox and resend the document if its draft is still
missing. Sending the same fields and file again makes no second draft.
See [Sending a document again](#sending-a-document-again).

A manual run sends one request per document. By default the token allows
1,000 requests per hour. If a selection can exceed the limit, split it
into smaller batches and wait for quota before running the next batch.
Over the limit Inventario returns HTTP 429. See [API tokens](../api-tokens/).

## Fields

The endpoint takes the fields as a form (`application/x-www-form-urlencoded`),
as a multipart form (`multipart/form-data`) with the document in a part named
`file`, or as a flat JSON object without a document. A field sent twice is
refused, and so is an unknown field, so a typo shows up in the other system's
log instead of being dropped. In JSON a field is a string; `document_id`,
`source_system` and `source_instance` may also be whole numbers, which are
read as their digits.

| Field | Required | Format |
| --- | --- | --- |
| `title` | yes | Up to 255 characters. |
| `source_system` | yes | The system's id: letters, digits, dots, dashes and underscores, starting with a letter or a digit, up to 255 bytes, for example `paperless-ngx`. Letter case does not matter. |
| `document_id` | yes | The document's id in that system, up to 255 bytes. |
| `source_instance` | no | Tells two installations of one system apart, for example `home` and `office`, up to 255 bytes. Leave it out when you have one. |
| `source_name` | no | How the system is shown, for example `Paperless-ngx`, up to 100 characters. Without it the inbox shows `source_system`. |
| `source_url` | no | The document's address there: an absolute `http` or `https` address without a user name or password, up to 2048 characters. It is stored and shown, never opened by Inventario. |
| `seller` | no | Up to 100 characters. |
| `purchase_date` | no | `YYYY-MM-DD`, or a date and time in RFC 3339 form, of which the date is kept. |
| `asset_id` | no | The Asset ID of an existing item in the token's group, for example `A-0042`. Also accepts `a-42`, `A42`, `#42`, or `42` as text. |
| `amount` | no | A number of zero or more with up to 13 digits before the decimal point and up to two after it, for example `129.90`, optionally after a currency code (`EUR129.90`). |
| `currency` | no | A three-letter code such as `EUR`. When `amount` starts with a code, the two must agree. |
| `warranty_expires_at` | no | A date as `YYYY-MM-DD` or RFC 3339. Only the date is kept. |
| `serial_number` | no | The item's serial number as text. |
| `notes` | no | Up to 1,000 UTF-16 code units, as counted by the item editor. |
| `document_type` | no | `invoice`, `receipt`, `manual`, `warranty`, `photo`, or `other`, regardless of case. A receipt uses the invoice tag. Choose `other` to skip tagging. A delivery without a file has no file to tag. |
| `file` | no | The document, in a multipart form only. Any file type the app accepts as an upload, up to the server's upload limit. |

Every field is text without NUL characters. A byte is one character for the
letters, digits and signs of plain ASCII; an accented letter takes two bytes
or more. The fields other than the file may be 64 KiB together. A curl call
that sends
a document looks like this:

```sh
curl -H "Authorization: Bearer $INVENTARIO_TOKEN" \
  -F title="Invoice 2024-117" -F source_system=paperless-ngx \
  -F document_id=117 -F source_url=https://paperless.example.com/documents/117/ \
  -F amount=EUR129.90 -F file=@invoice-117.pdf \
  https://inventario.example.com/api/v1/g/home-x7k2/intake
```

## Scan delivered documents

Group administrators can turn on **Scan documents from other systems** in
[Group settings → AI](../groups-and-sharing/#choose-the-groups-ai-scanning).
The group must have a scan provider. Compatible attachments then appear in
the inbox under **Added from files**, labeled with the sender. Open the batch
to review the products the scan found and make a draft for each one you keep.
The delivery answers 201 with state `batch`; creation of the drafts waits for review.

The delivered seller, purchase date, and currency take precedence on every
product. The delivered amount, serial number, and warranty date apply when
there is one product. A scanned price in a different currency stays blank
unless the sender supplied a price for that product.
The scan's product name takes precedence over the
document title. You can rescan a batch while it has no drafts. A changed
delivery after queuing is ignored with `ignored_reason: "scanned"`.

A delivery creates an ordinary draft if scanning is off, the attachment is
absent or unsupported, the group has no available provider, or its scan
queue is full.

## Sending a document again

`source_system`, `source_instance` and `document_id` identify the document
in the group. A repeat reuses the same delivery. The response includes a
`delivery` value:

| Delivery | HTTP status | What Inventario did |
| --- | --- | --- |
| `created` | 201 | Accepted the first delivery. A direct attachment returns `state: "item"` and the item's `commodity_id`. |
| `unchanged` | 200 | Recognized a repeat with the same fields and file. A pending delivery can finish on a repeat. |
| `updated` | 200 | Applied the new fields to an untouched draft or finished a pending delivery with the new fields. |
| `ignored` | 200 | Kept the previous delivery. `ignored_reason` explains what prevented the update. |

Only an open draft that still has the revision, attachment links, and file
details left by the last delivery can be updated. Fields omitted from the new
delivery are cleared. A different file replaces the delivered attachment,
and the previous file moves to Trash if nothing else links it. A delivery
without a file keeps the current attachment. If the same file is sent with
a corrected document type, Inventario updates its tag. When other records
also use that file, they keep the original and the draft gets the corrected copy.

If someone has the draft open when an update lands, the dialog reports a
stale revision on their next save. A draft restored from a backup that has
no delivery revision is treated as edited.

The `ignored_reason` is `draft_edited` for changes to the draft or its file,
`item` once the draft became an item, `removed` once the draft or item was
removed, or `scanned` for a delivery queued for AI scanning. A repeated ignored payload still answers `ignored`. To start a new
draft for the same document, send a different `source_instance`.

A change to a document delivered directly to an item is ignored with reason
`item`. Adding `asset_id` to an earlier draft delivery returns
`target_changed` while the draft is open.

The answer's `state` says what became of the document: `pending` while the
delivery has not made its draft yet, `batch` for the scanned delivery's batch,
`draft` while its draft waits in the
inbox, `item` once the draft became an item, and `removed` when the draft was
discarded or the item deleted. `removed` is also the state of a document whose
batch was deleted from the inbox before its draft was made; sending it again
does not bring it back.

A [full group backup](../backup-and-restore/#what-a-backup-includes) carries what Inventario
remembers about the documents it received, so a document sent again after a
restore makes no second draft either. See
[Documents from other systems](../backup-and-restore/#documents-from-other-systems)
there for what each restore strategy does with it.

## Errors

| Status | Code | Meaning |
| --- | --- | --- |
| 401 | `api_token.invalid` | The token is unknown, malformed, revoked or expired, or its owner's account is inactive. |
| 403 | `intake.api_token_required` | The request came from a browser session. The endpoint takes an API token only. |
| 403 | `api_token.read_only` | The token may only read. |
| 403 | `api_token.group_not_allowed` | The token is limited to another group. |
| 403 | | The token's account has the **Viewer** role in the group. |
| 409 | `intake.document_conflict` | A batch in the inbox or a draft carries the document, but the group has no record of the delivery that made it. The refused delivery keeps nothing, the file it carried included. Delete that batch and discard that draft, then send the document again, or send it with another `source_instance`. |
| 413 | | The document or the fields are larger than allowed. |
| 415 | | The body is not a form, a multipart form or JSON. |
| 422 | | A field is missing, unknown, sent twice or malformed; the answer names it. |
| 422 | `intake.asset_not_found` | The asset ID does not match an available item in the group. Items in Trash are unavailable. |
| 422 | `intake.nothing_to_attach` | A delivery to an existing item carries neither a file nor `source_url`. |
| 423 | | A currency migration is running in the group. Send the document again later. |
| 429 | | Too many requests, or too many uploads at once. |
