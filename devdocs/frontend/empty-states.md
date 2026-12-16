# Empty states in the inventory

Use this checklist for #3280 and for new collection surfaces. Each checked
row identifies the state, who sees it, a way forward and where to check it.
Page and component names refer to the adjacent frontend tests. The last
column also identifies manual checks and Playwright specs. It does not imply
that every combination is in the browser suite.

## What to check

- [x] Wait for the current group's response. Keep loading, failed requests,
  hidden sections and missing access distinct from a successful zero.
- [x] On first use give one useful starting point. Use `GuidedEmpty` for a
  whole page and compact guidance beside an existing form or action.
- [x] Keep history reachable when work is complete. For a miss keep the query
  visible and give a way to clear it. A zero on one tab says nothing about
  another tab.
- [x] Use role-aware actions and translate examples in English, Czech and
  Russian. Check keyboard operation, wrapping, focus and horizontal overflow
  in light and dark themes at phone and desktop widths (`empty-states.spec.ts`).

## Inventory and organization

| Checked surface | State and audience | Next step | Coverage |
| --- | --- | --- | --- |
| [x] Group switcher and profile groups | No memberships, signed-in member | Create or join a group | No-group and group creation flows |
| [x] All Items | First item, editor or viewer | Add an item, or ask an editor | CommoditiesListPage, empty-states.spec.ts, #3248 |
| [x] Item browser and area contents | Filters, inactive items or empty area | Clear filters, reveal inactive items or add in this area | item-browser.spec.ts, #3253 |
| [x] Locations and location areas | First place or search miss | Owners and admins add a place, others open items. Clear a search to see all | LocationsListPage, LocationDetailPage, empty-states.spec.ts |
| [x] Global search and recent records | New search, no recent entries or no matches | Type a query, clear or refine it | SearchPage |
| [x] Saved views | No personal or shared filters | Open items, filter and save | SavedViewsPage |
| [x] Tags and usage by kind | New tag collection, unused tag or filter miss | Add a tag if permitted, filter items by tag or clear search | TagsListPage, #3279 |
| [x] Sellers and item types | No entries or search miss | Editors create one, viewers open items. Clear a miss | SellersListPage, ItemTypesListPage |
| [x] Custom fields | No definitions | Explain a field with an example and offer creation to editors | CustomFieldsListPage, #3283 |
| [x] Trash | No deleted items or no separately deleted files | Open the source collection or switch tabs | TrashPage, empty-states.spec.ts |

## Work and records

| Checked surface | State and audience | Next step | Coverage |
| --- | --- | --- | --- |
| [x] Inbox and missing details | No work, no results for a reason, or no optional gaps | Open items, show all reasons, omit resolved checks | InboxPage, #3276 |
| [x] Loans and service | First use, no open records, no overdue records | Open items, or show all including completed records | TrackingList, #3278, #3281 |
| [x] Warranties | No dates anywhere or no matches on one tab | Open items to view or enter a date, switch status | WarrantiesListPage |
| [x] Upcoming | Nothing in this period or category | Change period, show all categories or open items | UpcomingPage |
| [x] Maintenance | No schedules or no work due | Start a schedule where allowed or return to all schedules | MaintenanceListPage, #3282 |
| [x] Item reminders, supplies and maintenance | No entries for this item | Editors add a date, supply link or schedule, viewers read guidance | CommodityRemindersSection, SuppliesTab, empty-states.spec.ts |
| [x] Item loan and service tabs | No events, viewer or bundle restriction | Start a loan or repair on an eligible item, explain restrictions | LendTab, ServiceTab |
| [x] Item details, history and optional properties | No event or value | Show available facts, edit where permitted | CommodityDetailPage, #3257–#3262 |
| [x] Library, attachment tabs and file picker | Empty library, nothing linked, or no match | Upload or attach if allowed, clear search, return to the record | File flows in #3271, #3274 and #3284 |
| [x] Intake and upload queues | No files selected | Select or drop files | IntakeUploadDialog and file upload flows |
| [x] Reports and analytics | No inventory, deadlines or saved charts | Open items or choose a report | ReportsLandingPage, InventoryOverview, #3249 |
| [x] Insurance report and label print | No selection or selection gone | Pick an item or location, return to the source list | InsuranceReportPage, LabelPrintPage |

## Group and account

| Checked surface | State and audience | Next step | Coverage |
| --- | --- | --- | --- |
| [x] Backup and restore | No exports, including deleted history | Owners and admins create or import, others ask an owner. Keep Show deleted | ExportsListPage |
| [x] Restore history, log and selection | No restores, log entries or chosen items | Stay on the export, close the log or choose items | RestoreHistoryList, RestoreLogDialog, SelectedItemsPicker |
| [x] Members and invitations | No invitations or member rows | Invite if allowed, check group membership | MembersPage |
| [x] Currency changes and failed jobs | No past changes or outstanding jobs | Keep settings available and omit idle rows | GroupSettingsPage |
| [x] API tokens and sign-in activity | No personal tokens or recent events | Create a token if eligible or return to account settings | ApiTokensPage, ProfilePage |
| [x] What's new | A build without published releases | Explain publication status, keep navigation available | WhatsNewPage |

Operator-only administration screens are outside the inventory review.
