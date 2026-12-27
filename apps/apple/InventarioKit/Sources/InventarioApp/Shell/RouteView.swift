import SwiftUI

/// The screen of each route. A screen is in the folder of its feature, and its initializer is final, so a feature is
/// built without a change here.
struct RouteView: View {
    private let route: Route
    private let workspace: Workspace

    init(_ route: Route, in workspace: Workspace) {
        self.route = route
        self.workspace = workspace
    }

    // One line for each case is easy to read, and the compiler finds a case that is missing.
    @ViewBuilder var body: some View {
        switch route {
        case .items(let query): ItemsScreen(workspace, query: query)
        case .item(let id): ItemScreen(workspace, id: id)
        case .history(let item): HistoryScreen(workspace, item: item)
        case .newItem(let start): NewItemScreen(workspace, start: start)
        case .editItem(let id): EditItemScreen(workspace, id: id)
        case .draft(let id): DraftScreen(workspace, id: id)
        case .scan(let area): ScanScreen(workspace, area: area)
        case .batch(let id): BatchScreen(workspace, id: id)
        case .place(let kind, let id): PlaceScreen(workspace, kind: kind, id: id)
        case .viewer(let files, let start, let item):
            ViewerScreen(workspace, files: files, start: start, item: item)
        case .labels(let target): LabelsScreen(workspace, target: target)
        case .insurance(let scope): InsuranceScreen(workspace, scope: scope)
        case .reports: ReportsScreen(workspace)
        case .inventory: InventoryScreen(workspace)
        case .members: MembersScreen(workspace)
        case .storage: StorageScreen(workspace)
        case .failedJobs: FailedJobsScreen(workspace)
        case .collectionSet: CollectionSetScreen(workspace)
        case .notifications: NotificationsScreen(workspace)
        case .recognition: RecognitionScreen(workspace)
        case .currency: CurrencyScreen(workspace)
        case .delivery: DeliveryScreen(workspace)
        case .tags: TagsScreen(workspace)
        case .sellers: SellersScreen(workspace)
        case .itemTypes: ItemTypesScreen(workspace)
        case .customFields: CustomFieldsScreen(workspace)
        case .savedViews: SavedViewsScreen(workspace)
        case .trash: TrashScreen(workspace)
        case .backups: BackupsScreen(workspace)
        case .backup(let id): BackupScreen(workspace, id: id)
        case .settings: SettingsScreen(workspace)
        case .account: AccountScreen(workspace)
        case .twoStep: TwoStepScreen(workspace)
        case .devices: DevicesScreen(workspace)
        case .signInHistory: SignInHistoryScreen(workspace)
        case .accessTokens: AccessTokensScreen(workspace)
        case .connectedAccounts: ConnectedAccountsScreen(workspace)
        case .personalExport: PersonalExportScreen(workspace)
        case .appLock: AppLockScreen(workspace)
        case .about: AboutView()
        }
    }
}
