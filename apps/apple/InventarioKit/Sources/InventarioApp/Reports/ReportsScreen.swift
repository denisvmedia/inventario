import Charts
import InventarioCore
import SwiftUI

struct ReportsScreen: View {
    @Environment(\.open) private var open
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var loader: PageLoader<InventoryReport>
    @State private var byArea = false
    private let workspace: Workspace

    init(_ workspace: Workspace) {
        self.workspace = workspace
        _loader = State(initialValue: PageLoader { try await workspace.connection.report(in: workspace.inventory) })
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if let failure = loader.failure {
                    FailureRow(failure) { workspace.reload() }
                } else if loader.value == nil {
                    ProgressView().frame(maxWidth: .infinity)
                }
                if let report = loader.value {
                    summary(report)
                    warranties(report)
                    VStack(spacing: 16) {
                        PageRow(.Paper.webInsurance, hint: .Reports.insuranceHint, symbol: "printer") {
                            open(.insurance(.inventory))
                        }
                        .accessibilityIdentifier("report-insurance")
                        Divider()
                        CSVExport(workspace: workspace)
                    }
                    .padding()
                    .background(.brandSurface, in: .rect(cornerRadius: 16))
                    if !report.locations.isEmpty || !report.areas.isEmpty { places(report) }
                    types(report)
                }
            }
            .frame(maxWidth: 720)
            .padding()
            .frame(maxWidth: .infinity)
        }
        .pageBackground()
        .navigationTitle(Text(.Reports.reports))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: workspace.version) { await loader.load() }
        .refreshable { await loader.load() }
    }

    private func summary(_ report: InventoryReport) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(.Reports.recordedInventoryValue).foregroundStyle(.brandMuted)
            Group {
                if report.valued == 0 {
                    Text(.Reports.unknownValue)
                } else {
                    Text(verbatim: report.value.price(in: workspace.inventory.currency))
                }
            }
            .font(.largeTitle.bold())
            Text(.Reports.reportValueCoverage(report.valued, report.unknown)).font(.note).foregroundStyle(.brandMuted)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func warranties(_ report: InventoryReport) -> some View {
        let large = typeSize.isAccessibilitySize
        let outer = large ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(alignment: .top))
        let inner = large ? AnyLayout(HStackLayout()) : AnyLayout(VStackLayout(alignment: .leading))
        Text(.Reports.reportWarranty).font(.headline).accessibilityAddTraits(.isHeader)
        outer {
            ForEach(WarrantyState.allCases, id: \.self) { state in
                Button {
                    show { $0.warranty = state.rawValue }
                } label: {
                    inner {
                        Text(report.warranties[state, default: 0], format: .number).font(.title2.bold())
                        Text(state.label).font(.note).foregroundStyle(.brandMuted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(.brandSurface, in: .rect(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("report-\(state.rawValue)")
            }
        }
    }

    @ViewBuilder
    private func places(_ report: InventoryReport) -> some View {
        Text(.Reports.reportValueByPlace).font(.headline).accessibilityAddTraits(.isHeader)
        Picker(selection: $byArea) {
            Text(.Reports.backupPlaces).tag(false)
            Text(.Reports.areas).tag(true)
        } label: {
            Text(.Reports.reportValueByPlace)
        }
        .pickerStyle(.segmented)
        let places = byArea ? report.areas : report.locations
        let high = max(places.first?.value ?? 0, 1)
        ForEach(places) { place in
            ReportBar(
                name: place.name, symbol: byArea ? "square.grid.2x2" : "house",
                amount: place.value.price(in: workspace.inventory.currency),
                fraction: NSDecimalNumber(decimal: place.value / high).doubleValue
            ) {
                show { query in
                    if byArea { query.area = place.id } else { query.location = place.id }
                }
            }
        }
    }

    @ViewBuilder
    private func types(_ report: InventoryReport) -> some View {
        if !report.types.isEmpty {
            Text(.Reports.reportCountsByType).font(.headline).accessibilityAddTraits(.isHeader)
            let total = report.types.reduce(0.0) { $0 + Double($1.count) }
            ForEach(report.types) { bucket in
                ReportBar(
                    name: bucket.type?.label ?? bucket.id,
                    symbol: bucket.type?.symbol ?? ItemType.symbol(of: bucket.id),
                    amount: bucket.count.formatted(), fraction: Double(bucket.count) / total
                ) {
                    show {
                        $0.type = bucket.id
                        $0.isActiveOnly = false
                    }
                }
            }
        }
    }

    private func show(_ filter: (inout CatalogQuery) -> Void) {
        var query = CatalogQuery()
        filter(&query)
        open(.items(query: query.text))
    }
}

private struct ReportBar: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let name: String
    let symbol: String
    let amount: String
    let fraction: Double
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                Image(systemName: symbol).frame(width: 26).foregroundStyle(.tint).accessibilityHidden(true)
                VStack(spacing: 8) {
                    let layout = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
                    layout {
                        Text(verbatim: name).frame(maxWidth: .infinity, alignment: .leading)
                        Text(verbatim: amount).fontWeight(.semibold)
                    }
                    Chart {
                        BarMark(x: .value("Share", fraction), y: .value("Row", name), height: .ratio(1))
                            .foregroundStyle(Color.accentColor)
                    }
                    .chartXScale(domain: 0...1)
                    .chartXAxis(.hidden)
                    .chartYAxis(.hidden)
                    .frame(height: 7)
                    .background(.quaternary)
                    .clipShape(Capsule())
                    .accessibilityHidden(true)
                }
                PageArrow()
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: name))
        .accessibilityValue(Text(verbatim: amount))
    }
}
