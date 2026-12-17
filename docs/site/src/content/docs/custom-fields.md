---
title: Custom fields
description: Add your group's own fields to items, such as a license plate, a lens mount or a contract number, and fill them in on each item.
---

Items come with a fixed set of fields: name, brand, purchase date, serial
number, and so on. **Custom fields** add the ones your group needs on top of
those, such as a car's license plate, a camera's lens mount, or the number of a
warranty contract. Each item fills in only the custom fields that apply to it.

Custom fields belong to a group, like [item types](../item-types/) and
[tags](../tags/). Every member of the group sees the same fields, and members
who may edit items may add, rename, and delete fields (see
[Groups & sharing](../groups-and-sharing/)). A field stays with the group when
the member who added it leaves or deletes their account.

A group admin can add the [Collection set](../groups-and-sharing/#add-the-collection-set),
which creates fields collectors track, such as **Condition**, **Provenance**,
and **Appraised value**, and offers them on the set's item types. They are
ordinary fields you can rename or delete. When the group already has a field or
type of the same name, the set offers that field on its types, or its fields on
that type. Removing the set keeps those links; change them under
[Offer a field on item types](#offer-a-field-on-item-types).

## Open the Custom fields page

Click **Custom fields** in the **Catalog** section of the sidebar (click
**Catalog** to unfold it when it is folded), or search for
"Custom fields" in the search window at the top of every page.

When your group has no fields, choose **Create field** or **Back to items**.
Viewers can read the examples and return to the group's items.

![The first custom field screen with examples and a link back to items](../../assets/screenshots/custom-fields-first.png)

The page lists the group's fields by name. Each row shows the field's name, its
type, and the number of items that have a value for it. Items in the
[Trash](../trash/) are counted on their own, as "N in Trash". A **Select**
field also shows how many options it has.

Type in the search box to keep the fields whose name contains the text. Upper
and lower case don't matter. Choose **Clear search** if nothing matches.

![The Custom fields page listing six fields with their types and item counts](../../assets/screenshots/custom-fields.png)

## Add a field

1. Click **Create field** for the first field or **New field** for the next one.
2. Enter a **Name**, up to 60 characters. Each name is used once in the group:
   "plate" and "Plate" count as the same name.
3. Pick a **Type**. The type cannot be changed later.
4. For a **Select** field, add its options: click **Add option** for each one
   and type its label. A select field needs at least one option and keeps up to
   100, each with a label of up to 100 characters and used once in the field.
5. Click **Create field**.

To enter a value, click **Back to items**, open the item and click **Edit**.
In **Custom fields**, choose **Add field** and select the field you created.

A group keeps up to 200 custom fields. When it has that many, delete a field
before you add another.

The types and the values they take:

| Type | Value |
| --- | --- |
| **Text** | Up to 200 characters. |
| **Long text** | Up to 10,000 characters, on several lines. |
| **Number** | Up to 15 digits before the decimal point and 10 after it. |
| **Money** | An amount with its currency, up to 13 digits before the decimal point and 2 after it. |
| **Date** | A calendar date. |
| **Yes/no** | Yes or no. |
| **Select** | One of the field's options. |
| **Web address** | A link starting with `http://` or `https://`, up to 2,048 characters. |
| **Link to an item** | Another item of the group. |

## Offer a field on item types

A field can be offered on the items of some [item types](../item-types/): a
license plate on vehicles, a frame number on bicycles. In the field's dialog,
tick the types under **Item types**. For each type you tick you can fill in
**Default (optional)**, the value the item form fills in for it.

When you pick one of those types in an item form, the form shows the field,
filled in with the default when the item has no value for it yet:

- A value the item already has is kept; a default never replaces it.
- Picking another type keeps the fields of the type picked before, with their
  values, and adds the fields of the new one.
- Opening the form on an item changes nothing; only picking a type does.

A default is a value like any other once you save the item. A **Link to an
item** field takes no default. A **Select** field's default is one of its
options, so save the options before you pick one as a default.

## Rename a field or change its options

Click the pencil beside the field. Items keep their values when you rename a
field or an option, so they show the new name at once. Filters, saved views,
list columns and item type defaults name a field by its identity, not its
name, so they keep working too.

On a select field you can rename options, add options, and remove them. An
option that items have shows how many, Trash included. Removing an option clears it from those
items when you save; the dialog says how many items that is before you click
**Save changes**.

![The Edit custom field dialog for a select field, with its options, the item count next to the option in use, and the item types it is offered on](../../assets/screenshots/custom-field-dialog.png)

## Delete a field

Click the trash icon beside the field.

- When no item and no [draft](../items/#save-as-draft) has a value for the
  field, confirm and the field is removed. A field a draft shows empty does not
  count, and that draft is left as it is: a member editing it can keep going.
- When items or drafts have a value, the dialog says how many items, Trash
  included, and how many drafts. Tick **Delete the values too** and click
  **Delete field**: the field and every one of its values are deleted, and the
  drafts lose theirs. This cannot be undone.

If another member gives an item or a draft a value for the field while the
dialog is open, the dialog shows the new count and asks you to confirm again.

## Fill in custom fields on an item

Open an item and click **Edit**. When the group has custom fields, the form has
a **Custom fields** section after **Notes & Tags**:

- The fields the item has a value for are listed with their values.
- **Add field** lists the group's other fields. Pick one to add it to the item.
- The **×** next to a field clears its value when you save.

The step-by-step form that **Add item** and **All fields** open has the same
section on its **Extras** step. A [draft of a new item](../items/#drafts-of-a-new-item)
keeps the values typed there, and the item the draft becomes gets them.

A field that is not on an item has no value, which is not the same as an empty
one: a number field can hold 0 and a yes/no field can hold "No". Clearing a
text field's text removes its value.

Each value is checked when you save, and a value the field does not take is
shown under the field.

### Link to another item

A **Link to an item** field names another item of the same group. Pick it from the
list, or type to search the group's items. An item cannot link to itself, and a
new link must name an item that is not in the Trash.

When the linked item is moved to the Trash later, the link stays and the item
page marks it "in Trash". When the linked item is deleted for good, the value
is removed.

## See custom fields on the item page

The item's **Details** tab lists the custom fields the item has a value for,
in the group's order, after the item's other fields and before **Date Added**
and **Last Edited**. A link to another item
opens that item's page; a linked item in the Trash is shown by name with an
"in Trash" mark.

## Find items by their custom fields

On **All Items** (see [Items](../items/#the-all-items-page-search-filter-sort)):

- The **search box** finds items by the text of their text, long text and web
  address fields and by the option of a select field. The line under a result
  names the field the text was found in.
- **Fields** in the toolbar narrows the list by custom field values. Pick a
  field, a comparison and a value, then click **Add condition**. Each
  condition is listed in the menu with a button to remove it, and an item has
  to meet all of them. A list takes up to 20 conditions.
- **Sort by** lists the custom fields after the built-in sorts. Pick a field
  once to sort by it, and again to reverse the order. Items without a value
  come last in both directions. Long text and **Link to an item** fields do
  not sort.
- In **List**, choose **Columns** to show up to four custom fields. One or
  two fields can fit alongside the item on wide screens. With more fields or
  less room, their labels and values appear below each item. The choice is
  kept on this device for each group and applies inside areas too.

The comparisons a field offers depend on its type:

| Type | Comparisons |
| --- | --- |
| **Text**, **Long text**, **Web address** | contains, is, has a value, has no value |
| **Number**, **Money**, **Date** | is, is at least, is at most, has a value, has no value |
| **Yes/no** | is (yes or no), has a value, has no value |
| **Select** | is one of, has a value, has no value |
| **Link to an item** | has a value, has no value |

"Is" and "contains" ignore upper and lower case. A money comparison looks at
the amount, whatever its currency. To find a range, add two conditions: "is at
least" and "is at most".

"Has no value" is not the same as zero or "No": a number field holding 0 has a
value, and "is 0" finds it.

The conditions and the sort are part of the page URL and of a
[saved view](../items/#saved-views). When a view or a link names a field that
was deleted since, it still applies the condition, which then matches no item.
The condition reads **Deleted field** in the **Fields** menu and on the
**Saved views** page, so you can remove it.

## Custom fields read by AI

When [Fill with AI](../files-and-photos/#scan-an-item-from-a-photo-or-pdf-with-ai)
reads a photo or a document, it can also fill in up to 25 of your group's
custom fields. **Money** and **Link to an item** fields are not filled in. The
values it read appear in the review list under the field's name, and only the
ones you keep ticked are filled in.

A batch of [files added for the AI scan](../items/#add-items-from-files) reads
the same fields for each product. The values are listed after the item fields
under **N fields used** on the review page, and each draft gets the ones you
keep ticked. A value the field cannot hold, such as a date that is not a real
date, is not listed. Neither is a value of a field deleted after the scan, or a
choice removed from its field since, and no draft gets it.

## Custom fields in reports and backups

The single-item [insurance report](../reports/) lists the custom fields the
item has a value for under **Item Details**.

A backup carries the group's custom fields and each item's values, and a
restore matches them to the fields of the group it restores into (see
[Backup & restore](../backup-and-restore/#custom-fields)).
