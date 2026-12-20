---
title: API tokens for scripts
description: Let a script or another app call the Inventario API with a personal token you can limit and revoke.
---

A personal API token lets a script call the API as you without your password,
a login step or a refresh loop. Create one under **Preferences → Privacy &
security → API tokens**; [Settings & account](../settings-and-account/#api-tokens)
walks through the form. The token is shown once and starts with `inv_pat_`,
which makes a leaked one easy to search for.

![The API Tokens page shows Read only, Read and write, and Deliver documents only tokens. Each card shows the scope, group, expiry and revoke action.](../../assets/screenshots/api-tokens.png)

Send it in the `Authorization` header of every request:

```sh
curl -H "Authorization: Bearer $INVENTARIO_TOKEN" \
  https://inventario.example.com/api/v1/groups
```

- **No CSRF token and no cookie.** Writes work with the header alone, because
  nothing the browser sends on its own is involved. Send exactly one
  `Authorization` header: a request with two is refused.
- **Read only** tokens may use `GET`, `HEAD` and `OPTIONS`. **Read and write**
  tokens may use every method, but your role in the group still decides: a
  viewer's token cannot change anything, whatever its access.
- **A token limited to one group** gets 403 `api_token.group_not_allowed` for
  any other group. With **Read only** or **Read and write**, `GET /api/v1/groups` lists its group.
- **Deliver documents only** (`intake`) may call `POST /api/v1/g/{groupSlug}/intake` for one selected group. Your role must allow adding items there. Find the group slug in the browser address after `/g/`.
  Leaving the group revokes its group-scoped tokens. Further requests with those tokens return 401 `api_token.invalid`.
- **Rate limits** apply per address and per token. The default is 1,000
  requests an hour each; the operator sets it with
  `INVENTARIO_RUN_GLOBAL_RATE_LIMIT` and `INVENTARIO_RUN_GLOBAL_RATE_WINDOW`.
  Over the limit the answer is 429 with a `Retry-After` header.

## Which endpoints to script against

The API is the app's own and not a stable integration contract: it changes
when the app changes, so pin the Inventario version your script was written
against and read the
[changelog](https://github.com/denisvmedia/inventario/blob/master/CHANGELOG.md)
before upgrading. The [API reference](../api/) lists every endpoint. These are
the parts a token is meant for, and the ones least likely to move:

- `GET /api/v1/groups`, to find the slug of each group the token can reach,
  and `GET /api/v1/groups/{groupID}`, `…/members`,
  `…/members/{userID}/avatar` and `…/collection-set` for one group's details,
  members, their photos and its
  [Collection set](../groups-and-sharing/#add-the-collection-set). Nothing
  else under `/api/v1/groups` accepts a token, reads included.
- The group data under `/api/v1/g/{groupSlug}/`: `locations`, `areas`,
  `commodities` (items), `files`, `tags`, `loans`, `services`, `maintenance`,
  `search` and `exports`, plus `uploads` for adding files.
- `GET /document-references?commodity_id=<id>[,<id>]` under the group path
  lists external links and the IDs of all items sharing each one. The
  response metadata includes the items' names and whether they are in Trash.
  Use `POST /commodities/{id}/document-references` to attach a URL,
  `PATCH /document-references/{referenceID}` to rename it, and
  `DELETE /commodities/{id}/document-references/{referenceID}` to unlink it.
  Reading works with a read-only token. Writes require an item editor and a
  read-and-write token. An intake token cannot read or change references.
  Inventario keeps the URL in group backups and never fetches it. Two URLs
  for the same document on different hostnames create separate references.
  Anyone with a valid [Paperless share link](https://docs.paperless-ngx.com/usage/#share-links)
  can open it without signing in to Paperless.
  For a preview before attaching, send the URL in the body to
  `POST /document-references/preview` with a read-and-write token. It returns
  the title and number of linked items without saving the reference.
- `POST /api/v1/g/{groupSlug}/intake`, which turns a document from another
  system into a draft in the inbox and accepts only a token. See
  [Documents from other systems](../documents-from-other-systems/).
- File downloads: a file's response carries short-lived signed URLs. Fetch
  those without the `Authorization` header.

For example, to list the items in the group with the slug `home-x7k2`:

```sh
curl -H "Authorization: Bearer $INVENTARIO_TOKEN" \
  https://inventario.example.com/api/v1/g/home-x7k2/commodities
```

Everything about the account itself refuses a token with 403
`api_token.endpoint_not_allowed`, even a valid one: sign-in, sign-out and
`/auth/me`, two-factor settings, `/users/me` (profile, sessions, and the
token endpoints, so a token cannot create another), creating, leaving or
administering groups, a group's invitations (listing them included, since an
invite link lets its holder join), accepting invitations, the admin area and
the back office. Do those in the browser.

## Errors

| Status | Code | Meaning |
| --- | --- | --- |
| 401 | `api_token.invalid` | The token is unknown, malformed, revoked or expired, or its owner's account is inactive. The response does not say which. |
| 401 | `api_token.ambiguous_credentials` | The request had more than one `Authorization` header. |
| 403 | `api_token.read_only` | A read-only token tried to change something. |
| 403 | `api_token.scope_not_allowed` | A token-enabled endpoint refused a delivery-only token because the request was outside the delivery route. |
| 403 | `api_token.group_not_allowed` | The token is limited to another group. |
| 403 | `api_token.endpoint_not_allowed` | Tokens are not accepted on this endpoint. |
| 422 | `api_token.group_required` | Creating a delivery-only token requires a group. |
| 429 | `api_token.rate_limited` | Too many requests. Wait for `Retry-After` seconds. |

Each token's use is recorded in the server's audit log (at most once every five
minutes per token), and so are its creation and revocation.
