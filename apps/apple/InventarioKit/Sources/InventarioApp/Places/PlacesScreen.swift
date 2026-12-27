import InventarioCore
import SwiftUI

/// The root of the tab Places: where things are.
struct PlacesScreen: View {
    @Environment(\.returns) private var returns
    @State private var position = ScrollPosition(edge: .top)
    @State private var edited: PlaceEdit?
    private let workspace: Workspace

    init(_ workspace: Workspace) {
        self.workspace = workspace
    }

    var body: some View {
        let form = PlacesForm(workspace)
        PlacesContent(form: form, workspace: workspace, edit: edit)
            .scrollPosition($position)
            .onChange(of: returns[.places]) { withAnimation { position.scrollTo(edge: .top) } }
            .modifier(PlaceLoading(workspace: workspace))
            .rootBar(.Shell.places)
            .toolbar {
                if let edit {
                    ToolbarItem(placement: .topBarTrailing) {
                        AddPlaceMenu(form: form, edit: edit) { Label(.Uploads.add, systemImage: "plus") }
                            .accessibilityIdentifier("add-place")
                    }
                }
            }
            .modifier(PlaceEditLayer(edited: $edited, workspace: workspace))
    }

    /// Nil for a person who may not change the places.
    private var edit: ((PlaceEdit) -> Void)? {
        workspace.canManagePlaces ? { edited = $0 } : nil
    }
}

/// Loads what is in the places, again after each change, and the places themselves at a pull.
struct PlaceLoading: ViewModifier {
    let workspace: Workspace

    func body(content: Content) -> some View {
        content
            .refreshable {
                workspace.reload()
                await workspace.finishPlaces(workspace.version)
            }
            .task(id: workspace.version) { await workspace.places.loadTotals(workspace) }
    }
}

extension Workspace {
    /// Waits until the places are those of this version, so that the sign of a pull goes away with the old ones.
    func finishPlaces(_ version: Int) async {
        while placesVersion < version {
            guard (try? await Task.sleep(for: .milliseconds(50))) != nil else { return }
        }
    }
}

/// The ways to a new place. Without a location, only a location makes sense.
struct AddPlaceMenu<Title: View>: View {
    let form: PlacesForm
    let edit: (PlaceEdit) -> Void
    @ViewBuilder let title: Title

    var body: some View {
        if case .single(let only) = form {
            Menu {
                area(.Places.areaIn(only.location.name), in: only.id)
                Button {
                    edit(.newLocation)
                } label: {
                    Text(.Places.newLocation)
                    Text(.Places.newLocationHint)
                    Image(systemName: "house")
                }
            } label: {
                title
            }
        } else if case .several = form {
            Menu {
                area(.Items.area, in: "")
                Button(.Places.newLocation, systemImage: "house") { edit(.newLocation) }
            } label: {
                title
            }
        } else {
            Button { edit(.newLocation) } label: { title }.disabled(form == .unknown)
        }
    }

    private func area(_ title: LocalizedStringResource, in location: Location.ID) -> some View {
        Button(title, systemImage: "square.split.bottomrightquarter") { edit(.newArea(location: location)) }
    }
}

/// The locations and areas in the form for their number.
private struct PlacesContent: View {
    @Environment(\.open) private var open
    @Environment(\.frameLayout) private var layout
    let form: PlacesForm
    let workspace: Workspace
    let edit: ((PlaceEdit) -> Void)?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if let failure = workspace.placesFailure {
                    FailureRow(failure) { workspace.reload() }
                } else if form == .unknown {
                    PlaceRows.skeleton.padding(.top, 8)
                }
                switch form {
                case .unknown: EmptyView()
                case .empty: empty
                case .single(let only): single(only)
                case .several(let sections): ForEach(sections, content: section)
                }
            }
            .padding(.horizontal, BarSize.margin)
            .padding(.bottom, 24)
        }
        .background(Color.brandBackground, ignoresSafeAreaEdges: .all)
    }

    private var empty: some View {
        EmptyPlaces(text: .Places.noPlaces) {
            if let edit {
                Button(.Places.addLocation, systemImage: "plus") { edit(.newLocation) }
                    .accessibilityIdentifier("add-first-location")
            }
        }
    }

    // MARK: - One location

    @ViewBuilder private func single(_ only: PlacesForm.Section) -> some View {
        LocationLine(look: PlaceLook(only.location, in: workspace)) { open(.place(.location, id: only.id)) }
            .placeMenu(.location, only.id, areas: only.areas, edit: edit)
        if only.areas.isEmpty {
            EmptyPlaces(text: .Places.noAreas) {
                if let edit {
                    Button(.Places.addArea, systemImage: "plus") { edit(.newArea(location: only.id)) }
                        .accessibilityIdentifier("add-first-area")
                }
            }
        } else {
            LazyVGrid(columns: AreaTile.columns(layout), spacing: GridSize.gap) {
                ForEach(only.areas) { area in
                    AreaTile(look: PlaceLook(area, in: workspace)) { open(.place(.area, id: area.id)) }
                        .placeMenu(.area, area.id, edit: edit)
                }
            }
            .padding(.top, 12)
        }
    }

    // MARK: - Several locations

    private func section(_ section: PlacesForm.Section) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            LocationHeader(location: section.location, look: PlaceLook(section.location, in: workspace)) {
                open(.place(.location, id: section.id))
            }
            .placeMenu(.location, section.id, areas: section.areas, edit: edit)
            if section.areas.isEmpty {
                Text(.Places.noAreas).foregroundStyle(.brandMuted).padding(.horizontal, 4)
            } else {
                PlaceRows(areas: section.areas, workspace: workspace, edit: edit)
            }
        }
        .padding(.top, 20)
    }
}

/// Stands in for places that are not there, with the way to the first one.
struct EmptyPlaces<Action: View>: View {
    let text: LocalizedStringResource
    @ViewBuilder let action: Action

    var body: some View {
        ContentUnavailableView {
            Label { Text(text) } icon: { Image(systemName: "house").foregroundStyle(.tint) }
        } actions: {
            action.modifier(FirstStep())
        }
        .padding(.vertical, 24)
    }
}

/// The button of an empty page, which is the one thing to do there.
struct FirstStep: ViewModifier {
    func body(content: Content) -> some View {
        content
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .fontWeight(.semibold)
            .foregroundStyle(.brandOnAccent)
            .padding(.top, 12)
    }
}
