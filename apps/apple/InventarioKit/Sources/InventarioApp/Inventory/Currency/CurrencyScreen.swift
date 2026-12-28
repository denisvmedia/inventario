import InventarioCore
import SwiftUI

struct CurrencyScreen: View {
    @Environment(Home.self) private var home
    @State private var history: PageLoader<[CurrencyMigration]>
    @State private var submission = Submission()
    @State private var code = ""
    @State private var rate = ""
    @State private var preview: CurrencyPreview?
    @State private var refreshing = false
    private let workspace: Workspace

    init(_ workspace: Workspace) {
        self.workspace = workspace
        _history = State(initialValue: PageLoader {
            try await workspace.connection.currencyHistory(in: workspace.inventory)
        })
    }

    private var running: Bool { history.value?.contains(where: \.running) == true }

    var body: some View {
        if workspace.inventory.canManagePlaces {
            AccountPage(title: .Conversion.changeCurrency, workspace: workspace, loader: history) { rows in
                Section {
                    Text(.Conversion.changeCurrencyIntro(workspace.inventory.currency))
                    if running || refreshing {
                        Text(.Inventory.currencyChanging)
                        ProgressLine()
                    } else if history.failure == nil {
                        if let preview { confirmation(preview) } else { fields }
                    }
                    if let failure = submission.failure { ErrorRow(failure.text) }
                }
                Section {
                    ForEach(rows) { row in
                        VStack(alignment: .leading) {
                            Text(verbatim: "\(row.from) → \(row.target)")
                            Text(row.label).font(.note)
                            if let date = row.date { Text(verbatim: date.moment).font(.note) }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .disabled(submission.isBusy)
            .task(id: running) { if running { await follow() } }
            .onChange(of: workspace.inventory.currency) {
                preview = nil
                code = ""
                rate = ""
            }
        }
    }

    @ViewBuilder private var fields: some View {
        let change = CurrencyChange(workspace.inventory, to: code, rate: rate)
        TextField(.Conversion.newCurrency, text: $code)
            .textInputAutocapitalization(.characters)
            .autocorrectionDisabled()
            .keyboardType(.asciiCapable)
            .accessibilityIdentifier("new-currency")
            .onChange(of: code, submission.reset)
        TextField(.Conversion.exchangeRate, text: $rate)
            .keyboardType(.decimalPad)
            .accessibilityIdentifier("exchange-rate")
            .onChange(of: rate, submission.reset)
        if let change { Text(verbatim: change.equation) }
        MainButton(.Conversion.showResult, isBusy: submission.isBusy) {
            guard let change else { return }
            submission.run {
                try await workspace.connection.preview(change)
            } onSuccess: { preview = $0 } onFailure: { refused($0) }
        }
        .disabled(change == nil)
    }

    @ViewBuilder private func confirmation(_ result: CurrencyPreview) -> some View {
        Text(.Account.itemCount(result.count))
        Text(verbatim: result.change.equation)
        Text(verbatim: result.before.money(in: result.change.from)
            + " → " + result.after.money(in: result.change.target))
            .font(.headline)
        NoticeRow(.Conversion.changeCurrencyWarning)
        Button(.Common.back) {
            preview = nil
            submission.reset()
        }
        MainButton(.Conversion.convert, isBusy: submission.isBusy) {
            submission.run {
                try await workspace.connection.convert(result)
            } onSuccess: { refresh() } onFailure: { refused($0) }
        }
    }

    private func refused(_ failure: Failure) {
        if [.currencyPreview, .currencyChanging, .conflict].contains(failure) { refresh() }
    }

    private func refresh() {
        refreshing = true
        preview = nil
        Task {
            await history.load()
            await home.load()
            refreshing = false
        }
    }

    private func follow() async {
        preview = nil
        while running {
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            await history.load()
        }
        await home.load()
    }
}

private extension CurrencyMigration {
    var label: LocalizedStringResource {
        switch status {
        case "completed": .Account.jobDone
        case "failed": .Account.jobFailed
        case "running": .Account.jobRunning
        default: .Account.jobWaiting
        }
    }
}
