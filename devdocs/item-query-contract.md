# Item query contract

One representation of an item filter is shared by every surface that lists, searches or counts items. The same query string selects the same items, in the same tenant and group scope, on each of them:

- the items list, `GET /g/{slug}/commodities`, and its `meta.commodities` total;
- the item search, `GET /g/{slug}/search?type=commodities`, and its `meta.total`;
- the tag counts, `GET /g/{slug}/commodities/tag-counts`, behind the items list's Tags menu;
- saved views, `GET /g/{slug}/saved-views` and their counts, `GET /g/{slug}/saved-views/counts`;
- the overview counts, `GET /g/{slug}/commodities/counts`, which take no parameters: they count per type the items of `include_inactive=true` (`CommodityRegistry.CountTypes`) and per warranty status the items of `include_inactive=false` (`CommodityRegistry.CountWarrantyStatuses`), each bucket being what `warranty_status` lists;
- every frontend link that opens a filtered items list.

Features that select items (header search, bulk "select all N matching", the inbox) build on this contract rather than adding parameters of their own. A new filter is added here first, on both sides, and then used.

## Where it lives

| Part | Go | TypeScript |
| ---- | -- | ---------- |
| Parameters, parsing, validation, encoding | `go/services/commodityquery/query.go` (`Query`, `Parse`, `Query.Values`) | `frontend/src/features/commodities/query.ts` (`CommodityQuery`, `parseCommodityQuery`, `writeCommodityQuery`, `listOptionsToParams`) |
| Running a query, totals, match reasons, tag counts | `go/services/commodityquery/run.go` (`Resolve`, `List`, `Explain`, `TagCounts`) | `useCommodities`, `useCommodityTagCounts` in `features/commodities/hooks.ts` |
| What a search term and a tag filter match, how tags are counted | `go/registry/commodity_search.go` (`SplitSearchTerms`, `MatchCommoditySearch`, `CommodityTagFilter`, `CountCommodityTags`) | — |
| Custom field filters, sort and search | `go/services/commodityquery/custom_fields.go` (`cf`, resolving against the group's fields), `go/registry/custom_field_query.go` (`CustomFieldFilter`, `CustomFieldSort`, `CustomFieldSearch`) | — |
| Backends | `go/registry/postgres/commodities.go` and `commodity_custom_fields.go` (SQL), `go/registry/memory/commodities.go` (Go) | — |
| Behavior both backends must share | `go/registry/registrytest/commodity_search.go`, `commodity_counts.go`, `commodity_warranty_dates.go` (`RunCommodityWarrantyDatesContract`) and `custom_fields.go` (run by the memory and postgres test packages) | `features/commodities/__tests__/query.test.ts` |

Handlers do not read filter parameters themselves. They decode the raw query string with `commodityquery.DecodeQuery`, which refuses a pair that `url.URL.Query` would drop (a malformed `%` escape, a `;` separator), and call `commodityquery.Parse` with the names they handle on their own (pagination on the list; `type`, `limit`, `offset` on `/search`; none on `/commodities/tag-counts`, which refuses `page`) and pass the result to `commodityquery.List` or `commodityquery.TagCounts`.

## Parameters

API names, as `GET /commodities` and `GET /search?type=commodities` read them:

| Parameter | Value | Meaning |
| --------- | ----- | ------- |
| `q` | text, at most 200 characters and 10 terms | Free-text search, see below. |
| `type` | repeatable | Item type slug is one of the values. Types are per group and a slug never changes when its type is renamed, so a saved view keeps working. Any value is accepted; an unknown slug matches nothing. Not available on `/search`, where `type` names the entity type. |
| `status` | repeatable, a known status | Item status is one of the values. |
| `area_id` | area id | Item is in that area. |
| `unassigned` | `true`/`false` | Item has no area. Ignored when `area_id` is set. |
| `location_id` | location id | Item is in an area of that location. With `area_id` both apply, so an area of another location matches nothing. An item without an area is in no location, so it cannot be combined with `unassigned=true`. |
| `seller_id` | seller ids, repeatable, at most 50 | Item was bought from one of the sellers. An id no seller of the group has matches nothing, so a link to a deleted seller lists no items instead of failing. |
| `include_inactive` | `true`/`false`, default `true` | `false` hides drafts and, unless `status` is set, items that are not in use. |
| `warranty_status` | repeatable: `active`, `expiring`, `expired`, `none` | Computed warranty status is one of the values. |
| `warranty_expires_before` | `YYYY-MM-DD` | Warranty ends before that day. |
| `warranty_expires_from` | `YYYY-MM-DD` | Warranty ends on that day or later. With `warranty_expires_before`, it must be the earlier day. The Warranties page lists the warranties that expired in the last 90 days with `warranty_status=expired` and this parameter. |
| `lent_out` | `true`/`false` | Item is (or is not) on an open loan. |
| `tags` | slugs, comma-separated or repeated, at most 50 | Tags the item must carry, see `tag_mode`. |
| `tag_mode` | `all` (default) or `any` | `all`: every tag in `tags`; `any`: at least one. |
| `tags_exclude` | slugs, comma-separated or repeated, at most 50 | Item carries none of these tags. |
| `no_tags` | `true`/`false` | Item has no tags. |
| `no_photo` | `true`/`false` | Item has no photo: no live file of type image in the images bucket linked to it as an image, the files the cover resolver picks from. Cannot be combined with `trashed=true`, because the photos of an item in Trash are in Trash too. |
| `no_purchase_price` | `true`/`false` | The purchase price is unknown (`NULL`). A known zero is a price; a current value alone does not fill it. |
| `no_purchase_date` | `true`/`false` | The purchase date is unknown (`NULL` or empty). |
| `cf` | `<field id>:<op>[:<value>]`, repeatable, at most 20 | Custom field condition, see below. |
| `trashed` | `true`/`false`, default `false` | `true` selects the items in Trash instead of the live ones; every other filter applies to them the same way. Cannot be combined with `lent_out` or `no_photo`, because the loans and files of an item in Trash are hidden. |
| `sort` | field, `-` prefix for descending | Order. Not a filter: an unknown field falls back to `name`. An unknown date or price (NULL) comes after every known one in both directions, and a known zero sorts as a value; `registrytest.RunCommoditySearchContract` holds both backends to it. `cf.<field id>` sorts by a custom field, see below. |

All conditions are combined with AND. Within a repeatable parameter the values are combined with OR, except `tags` with `tag_mode=all` and `cf`, whose conditions are each a condition of their own.

Boolean values are `true`/`false` or `1`/`0`, in any case. Tag values are normalized like a tag slug on write, so `tags=Fragile` finds the tag `fragile`.

`no_photo`, `no_purchase_price` and `no_purchase_date` are the missing-data views next to the inbox (#2794). An unknown value counts as missing whether or not the item was reviewed with it: the model stores one unknown state (#2813), so "unknown on purpose" and "not filled in yet" cannot be told apart, and review, which clears an item's draft mark, is the acknowledgement. These filters never put an item in the inbox or in its count. `GET /g/{slug}/inbox/checks` returns each of them, with no location and no tags, as a query of this contract and the total `GET /commodities` reports for it, counted through `commodityquery.CountEach`, so the count next to a link is the number of items the link shows. Postgres resolves `no_photo` in SQL; the memory backend reads the ids of the items with a photo through `FileRegistry.CommodityIDsWithPhotos` first (`registrytest.RunMissingDataContract` holds both to the same answer).

An item in Trash is never selected without `trashed=true`, and `trashed=true` never selects a live item. The Trash page itself reads `GET /g/{slug}/trash/commodities`, which adds what the page shows next to each entry: who deleted it, when it is deleted for good, and the number and size of the files that went with it.

## Free-text search

`q` is split into terms at white space; double quotes keep a phrase together as one term (`"power drill" red` is two terms). Terms are compared without regard to case, and a repeated term counts once.

Every term must match. A term matches an item when one of these holds:

- it is a substring of one of the searched fields: name, short name, brand, model, serial number, extra serial numbers, part numbers, tag slugs, notes (`comments`), warranty notes, status note;
- it is a substring of the label of an item tag the item carries (the labels are looked up per term in the item tag namespace before the query runs; file tags are never consulted);
- it is the item's asset ID (`A-0042`, `a-42`, `A42`, `#42` and `42` all name asset number 42, see `models.ParseAssetID`);
- it is a substring of the item's value of a text, long text or URL custom field, or of the label of the option an item's select field holds (the labels are looked up per term before the query runs, like tag labels). Numbers, dates, money, yes/no and item links are not searched.

`%` and `_` are ordinary characters, as in a plain substring search.

In PostgreSQL most searched fields are joined into the generated column `commodities.search_text` (by the `commodity_search_text` SQL function), which carries a trigram GIN index, so a term is one `ILIKE` on an indexed column. The brand and the model are matched with an `ILIKE` each on their own trigram-indexed columns: putting them into `search_text` would change the function's parameters, which the generated column depends on, and rewriting a generated column's expression in place needs PostgreSQL 17. The memory registry evaluates `MatchCommoditySearch` in Go. `registry.CommoditySearchTextFields` must list the fields of the generated column, and together with `registry.CommodityColumnSearchFields` the same fields as `registry.CommoditySearchFields`; a unit test checks both.

The backends ignore case differently for some non-ASCII letters. The memory registry uses Unicode case folding (`registry.ContainsFold`), so `οδος` finds `ΟΔΟΣ` and `strasse` finds `Straße`. PostgreSQL's `ILIKE` lowercases by the collation of the database, and under the libc collation the `postgres` image initializes with, neither of those matches. The comment on `registry.ContainsFold` lists the differences; the shared registry tests ignore case only in ASCII letters.

Not part of the contract yet: `field:value` syntax (`serial:ABC123`, `tag:fragile`) and the text of attached PDFs. Until they are added, a colon is an ordinary character in a term.

## Why an item matched

With a non-empty `q`, the response carries `meta.matches`, keyed by item id:

```json
"matches": {
  "6c1…": [
    { "field": "serial_number", "value": "SN-1234" },
    { "field": "tags", "value": "power-tools" }
  ]
}
```

`field` is one of `asset_id`, `name`, `short_name`, `brand`, `model`, `serial_number`, `extra_serial_numbers`, `part_numbers`, `tags`, `comments`, `warranty_notes`, `status_note`, `custom_fields`, in that order. A `custom_fields` match also carries `custom_field_id`; its value is the field's value, or the option label of a select field. A list field reports the matching element; a tag reports its slug; a note reports an excerpt of up to 40 characters on each side of the first matching term, with an ellipsis where text was cut. The frontend shows the first match unless the name matched (`primarySearchMatch`), since the name is already the result's title.

## Tag filter

`tags`, `tag_mode`, `tags_exclude` and `no_tags` compare slugs. An item with `NULL` tags is treated as an item with no tags. The filter refuses combinations that cannot select anything:

- `no_tags=true` together with `tags` or `tags_exclude`;
- one tag both in `tags` and in `tags_exclude`.

### Tag counts

`GET /commodities/tag-counts` takes the same parameters as the list, without pagination, and answers:

```json
{ "data": { "tags": { "garage": 12, "fragile": 3 }, "untagged": 40 } }
```

The counts are for the query with its tag filter set aside: `tags[slug]` is the number of items the rest of the query selects that carry the tag, and `untagged` the number with no tags. So the counts do not change while the user picks tags, and a tag's count is the total the list shows when that tag alone is selected. A tag no selected item carries is absent from `tags`. The search, the other filters (`include_inactive` among them) and the group scope apply as on the list. `CountCommodityTags` is the reference: the memory registry calls it, and the shared registry tests check both backends against it applied to the listed items.

## Custom fields

The custom fields of a group (#2803) are named by their definition's ID, which a rename does not change, so a saved query keeps working after a field is renamed.

A `cf` condition is `<field id>:<op>` for `set` and `unset`, and `<field id>:<op>:<value>` for the others. Everything after the second colon is the value, so a text value may contain colons. The comparisons a field type takes:

| Type | Comparisons | Value |
| ---- | ----------- | ----- |
| text, long text, URL | `set`, `unset`, `eq`, `contains` | text; `eq` ignores case, `contains` is a substring test without regard to case |
| number, money | `set`, `unset`, `eq`, `gte`, `lte` | a decimal number; money compares the amount whatever its currency |
| date | `set`, `unset`, `eq`, `gte`, `lte` | `YYYY-MM-DD`, year 1 or later |
| yes/no | `set`, `unset`, `eq` | `true`/`false` or `1`/`0` |
| select | `set`, `unset`, `eq`, `in` | option ids; `eq` takes one, `in` a comma-separated list |
| link to another item | `set`, `unset`, `eq` | an item id |

`set` keeps items with a value and `unset` items without one. A value of zero, `false` or empty text is a value: `set` keeps it, and `eq:0` or `eq:false` finds it.

`commodityquery.Parse` checks the shape of a condition, the comparison name, that a range value is a number or a date, and that the condition has no NUL character, which PostgreSQL text cannot hold. `commodityquery.Resolve` reads the group's fields and checks the rest; a comparison the field's type does not take, or a value it cannot read, is a 400 like any other parameter error. A condition on a field the group does not have, or an option the field no longer has, matches nothing, the way a deleted tag or seller does: a saved view that names a deleted field lists no items instead of failing.

`sort=cf.<field id>` orders by the field's value: text without regard to case, numbers and money by amount, dates by day, `false` before `true`, select options in the order the field lists them. Items without a value come last in both directions. Long text and item links do not sort, and a sort by them, or by a field the group does not have, falls back to `name`.

In PostgreSQL each condition is an `EXISTS` on `commodity_custom_field_values`, which has one typed column per type and an index on `(field_id, value_x)` for each; the sort is a correlated subquery on the same table. The memory registry evaluates `registry.CustomFieldFilter.Matches` and `registry.CustomFieldSort.Compare`. `registrytest.RunCustomFieldContract` holds both backends to the same results.

## Errors

A parameter the endpoint does not know, a value it cannot read or decode, a contradiction or a limit exceeded is answered with 400 and never ignored, because a list that silently drops a condition looks like a list that applied it:

```json
{
  "errors": [{
    "status": "Bad Request",
    "code": "query.invalid_parameter",
    "meta": { "parameter": "status", "reason": "unknown status" }
  }]
}
```

Next to these members, `error` carries the message as for any API error. The items list page shows this as an alert that names the parameter, with a Clear filters button.

## Saved views

A saved view stores a query string of this contract, in the API names, without paging. `commodityquery.ParseSaved` reads it: `Parse` limited to `SavedParams`, the filters and the sort the items list shows and edits. It refuses `warranty_expires_before` and `warranty_expires_from`, absolute dates that a view meant to stay current must not keep (`warranty_status` is computed on every run instead), and `lent_out=false`, which the list has no control for. A view opens as the items list, so a condition the list cannot show would either be dropped on the way, which broadens the view, or stay invisible to the person looking at it.

The service validates the query on every write and stores `Query.Encode()`, the canonical form (sorted keys, and sorted values in the set-like lists: types, statuses, warranty statuses, included and excluded tags, custom field conditions and the options of an `in` condition), with a query version (`models.SavedViewQueryVersion`). A stored query that no longer parses, or carries another version, is reported per view as `query_error` with the parameter and the reason; such a view has no count and is never run, so a contract change cannot silently broaden or change a view. The counts endpoint counts the views the requesting member placed in their sidebar or on their dashboard with `commodityquery.CountEach`: each query goes through `Resolve` and the WHERE clause of the items list (`CommodityRegistry.CountEach`), in one transaction and without reading rows, so the sidebar badge, the dashboard card and the opened list agree.

Placement is per member: `saved_view_placements` holds, per view and member, `show_in_sidebar` and `show_on_dashboard`. Any member who sees a view may place it; sharing a view places it for nobody else, and unsharing drops the placements of everyone but the creator.

Renaming an item tag's slug rewrites every view of the group that names it (`Query.RenameTag`). A deleted tag, area or location stays in the query: the view still applies the condition and shows what still matches, and the frontend names what no longer exists.

Custom field conditions name a field and its options by id, so renaming a field or an option changes no view. On a write the service also checks each condition against the group's fields with `commodityquery.CheckCustomFields`, which refuses what `Resolve` would refuse; a field's type never changes, so a stored view keeps resolving. A deleted field or option stays in the query and matches nothing, as described under [Custom fields](#custom-fields).

On the frontend, `commodityQueryToApiQuery` writes the stored form (sort and `include_inactive` always written) and `commodityQueryFromApiQuery` reads it back, an absent `include_inactive` being the server default. `sameCommodityQuery` compares two queries in that form, which is how the items list tells that an open view was changed.

## Frontend: page URL and API

The items list page keeps its query in the page URL under names that predate the contract, so saved links keep working. `writeCommodityQuery` replaces only these names and leaves the parameters the list owns (`page`, `per_page`, `view`) as they are; `parseCommodityQuery` reads them back. Defaults are left out of the URL. A page number counts pages of `per_page` items, 24 when it is absent (see `frontend/src/features/commodities/listContext.ts`).

| Page URL | API |
| -------- | --- |
| `q` | `q` |
| `type`, `status` (repeated) | `type`, `status` |
| `area` | `area_id` |
| `location` | `location_id` |
| `unassigned=1` | `unassigned=true` |
| `seller` (repeated) | `seller_id` |
| `inactive=1` | `include_inactive=true`; absent sends `include_inactive=false` |
| `warranty` (repeated) | `warranty_status` |
| `lent_out=1` | `lent_out=true` |
| `tags`, `tags_exclude` (comma-separated) | same |
| `tag_mode=any` | same, sent only with `tags`; the page URL keeps it without tags so the mode picked before the first tag survives |
| `no_tags=1` | `no_tags=true` |
| `no_photo=1`, `no_purchase_price=1`, `no_purchase_date=1` | same names, `=true` |
| `cf` (repeated) | `cf`, kept as written |
| `sort` | `sort`; `cf.<field id>` is kept in `CommodityQuery.customFieldSort` |

`trashed` has no page-URL name: the items list page shows live items only. `ListCommoditiesOptions.trashed` sends it for a caller that lists Trash through the contract.

`listOptionsToParams` is the only place that writes API parameters for the list. It sorts set-like lists, so two queries that select the same items produce the same string, which the TanStack Query key relies on. Links to a filtered list are built with `commodityListHref(slug, partialQuery)`.

Filter values are kept as written when the page URL is parsed, so a value the server does not support reaches it and comes back as a 400 the page can explain. The page-URL booleans (`unassigned`, `inactive`, `lent_out`, `no_tags`, `no_photo`, `no_purchase_price`, `no_purchase_date`) and `tag_mode` are read into a boolean or a mode, but a value that is not one the server reads (`1`/`true`, `0`/`false` in any case, absent; `all`/`any`) is kept in `CommodityQuery.unreadable`, written back to the URL and sent to the server as written. The sort is the exception, as on the server. An edit in the Tags menu goes through `withTagFilter`, which drops an unreadable `tag_mode` or `no_tags`; the menu counts them as active conditions so its Clear button is offered for them.

The item page walks the list it was opened from (`?from=`) through `features/commodities/listContext.ts`, which parses that list URL with `parseCommodityQuery` too, so the page and the walk ask the same question under the same query key.

The search page links "see all" to the list with `inactive=1`, because `/search` includes drafts and inactive items and the list it opens has to show the same items. For the same reason the links that open the list for one tag (`commodityTagHref`, used on the item page and the Tags page) or one seller (`commoditySellerHref`, used on the item page and the Sellers page) and the item page's area and type links carry `inactive=1`: the usage count of a tag or a seller includes inactive items, and the item the link sits on may be inactive itself. A tag pill on an item card in the list is different: it adds the tag to the list's current query with `withIncludedTag`, keeping every other condition.

## Bulk actions on a query

The bulk endpoints (`POST /commodities/bulk-update`, `bulk-move`, `bulk-delete`) take the items as `ids` or as `query` with `expected_count` and `expected_digest`. `query` is the API query string of the contract without `page` and `per_page`; the frontend builds it with `commodityQueryParam(query)`, which is `listOptionsToParams` of the list options, so the request names exactly what the list shows. The server decodes it with `commodityquery.DecodeQuery` and `Parse`, so an unknown parameter or an unreadable value fails with the 400 described under Errors, and `trashed=true` is refused the same way: bulk actions apply to live items only.

`expected_digest` names the items the user saw. `GET /commodities` returns it as `meta.selection_digest` for every query a bulk action can take: one that matches at least one and at most `MaxBulkQueryItems` items, without `trashed=true`. It is `commodityquery.Digest` of the ids of every matching item, on every page: the hex SHA-256 of the ids sorted and joined with commas, so it depends on neither `sort` nor `page`. The list computes it from the page it already read when that page holds every match, and otherwise reads the ids alone (`CommodityRegistry.ListIDs`, with the same options as the list). When that read returns another number of ids than the total the list counted (an item changed between the two reads), or fails, the list omits the digest and still returns the page: the digest is optional, and a missing one only means the frontend offers no bulk action on the query. The frontend keeps the total and the digest from the moment the user chooses "Select all N matching" and sends both, not the values of a later refetch.

`services.ResolveBulkSelection` runs the query when the request arrives, in the list's order. When it matches more than `MaxBulkQueryItems` (500) items the request fails with 422 `bulk.too_many` (`meta.matched`, `meta.max`). This check comes first, so a confirmed set that grew past 500 gives 422, not 409. When it matches a different number than `expected_count`, or as many items whose digest is not `expected_digest` (one left the query and another joined it), it fails with 409 `bulk.selection_changed` (`meta.expected`, `meta.matched`; equal values mean a swapped item). None of these changes anything, so a filter edited in another tab or an item someone else added or changed cannot widen or shift an action the user confirmed for a given set of items.

Bulk update and move write each item through `CommodityRegistry.Patch`, in its own transaction with the checks of a single change. Patch reads the item under its row lock and writes only the columns a bulk action edits (tags, type, status, status date and note, sale price, area), so an edit someone saves while the action runs is kept rather than overwritten by a row the action read earlier. The bulk tag change of files goes through `FileRegistry.PatchTags` the same way. A single edit writes the whole item as its form loaded it, together with `attributes.revision`, the revision the form loaded. `CommodityRegistry.Update` compares it with the item's revision under the row lock (`registry.WithExpectedRevision`) and refuses a stale one with 409 `commodity.revision_conflict`, so the edit cannot undo a bulk change saved after the form was opened: Patch moves the revision on, as does every other write of a column the form sends back. A save without a revision is not checked. The server's own writes of a whole item (the cover photo action, the clearing of a cover photo removed from the item, and the area delete that leaves the area's items without one) name the revision they read too; when refused, `services.RewriteCommodity` reads the item again and retries, up to three times. A file's edit has no such check: it writes the whole file as its form loaded it, so it can undo a bulk tag change saved after the form was opened.
