import InventarioApp
import InventarioCore
import SwiftUI

/// A submission stays in its sheet until the server accepts it. The parent decides where to go after deletion.
struct OfficeForm<Fields: View>: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(Office.self) private var office
    @State private var submission = Submission()
    let title: LocalizedStringResource
    var button: LocalizedStringResource?
    var danger = false
    var valid = true
    var after: (() -> Void)?
    @ViewBuilder let fields: Fields
    let submit: () async throws -> Void

    var body: some View {
        NavigationStack {
            Form {
                fields
                if let failure = submission.failure { ErrorText(failure.text) }
                Button(role: danger ? .destructive : nil) {
                    submission.run(submit) {
                        dismiss()
                        office.changed()
                        after?()
                    }
                } label: {
                    HStack {
                        Text(button ?? title)
                        if submission.isBusy { ProgressView() }
                    }
                }
                .disabled(!valid)
                .accessibilityIdentifier("submit")
            }
            .disabled(submission.isBusy)
            .onChange(of: submission.failure) { submission.failure?.text.announce() }
            .navigationTitle(Text(title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(.Shared.cancel, role: .cancel) { dismiss() }.disabled(submission.isBusy)
                }
            }
        }
        .interactiveDismissDisabled(submission.isBusy)
    }
}

extension String {
    var cleaned: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

extension Binding where Value == String {
    func limited(_ count: Int) -> Binding {
        Binding { wrappedValue } set: { wrappedValue = String($0.unicodeScalars.prefix(count)) }
    }
}

struct TenantForm: View {
    @Environment(Office.self) private var office
    let tenant: OfficeRow?
    @State private var name: String
    @State private var slug: String
    @State private var domain: String

    init(tenant: OfficeRow?) {
        self.tenant = tenant
        _name = State(initialValue: tenant?.name ?? "")
        _slug = State(initialValue: tenant?["slug"].text ?? "")
        _domain = State(initialValue: tenant?["domain"].text ?? "")
    }

    var body: some View {
        OfficeForm(
            title: tenant == nil ? .Office.newTenant : .Office.edit, button: .Office.save,
            valid: !name.cleaned.isEmpty && (tenant == nil || !slug.cleaned.isEmpty)
        ) {
            if tenant == nil { NoticeRow(.Office.newTenantText) }
            TextField(.Office.sellerName, text: $name.limited(100))
            Section {
                TextField(.Office.tenantSlug, text: $slug.limited(50))
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
            } footer: {
                Text(tenant == nil ? .Office.tenantSlugOptional : .Office.tenantSlugHint)
            }
            Section {
                TextField(.Office.tenantDomain, text: $domain.limited(255))
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            } footer: {
                Text(.Office.tenantDomainHint)
            }
        } submit: {
            var fields: JSONObject = ["name": .text(name.cleaned)]
            if tenant != nil || !domain.cleaned.isEmpty { fields["domain"] = .text(domain.cleaned) }
            if tenant != nil || !slug.cleaned.isEmpty { fields["slug"] = .text(slug.cleaned) }
            if let tenant {
                _ = try await office.connection.api(OfficeCalls.edit, tenant.id, body: .object(fields))
            } else {
                _ = try await office.connection.api(OfficeCalls.create, body: .object(fields))
            }
        }
    }
}

struct DeleteTenant: View {
    @Environment(Office.self) private var office
    let tenant: OfficeRow
    let after: () -> Void
    @State private var slug = ""

    var body: some View {
        OfficeForm(
            title: .Office.deleteTenant, button: .Office.delete, danger: true, valid: !slug.isEmpty, after: after
        ) {
            Text(.Office.deleteTenantText(tenant.name, tenant["slug"].text))
            TextField(.Office.tenantSlug, text: $slug.limited(50))
                .textInputAutocapitalization(.never).autocorrectionDisabled()
        } submit: {
            guard slug == tenant["slug"].text else { throw Failure.wrongSlug }
            _ = try await office.connection.api(OfficeCalls.delete, tenant.id, query: ["confirm_slug": slug].parameters)
        }
    }
}

struct ReasonSheet: View {
    @Environment(Office.self) private var office
    let row: OfficeRow
    let operation: APIOperation
    let title: LocalizedStringResource
    let explanation: LocalizedStringResource
    @State private var reason = ""

    var body: some View {
        OfficeForm(
            title: title, danger: operation == OfficeCalls.block || operation == OfficeCalls.suspend,
            valid: !reason.cleaned.isEmpty
        ) {
            Text(explanation)
            Section {
                TextField(.Office.reason, text: $reason.limited(500), axis: .vertical)
                    .lineLimit(3...8)
            } footer: {
                Text(.Office.reasonHint)
            }
        } submit: {
            _ = try await office.connection.api(operation, row.id, body: ["reason": .text(reason.cleaned)])
        }
    }
}
