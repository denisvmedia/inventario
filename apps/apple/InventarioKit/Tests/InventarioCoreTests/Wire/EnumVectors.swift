import Foundation
import InventarioCore

final class EnumVectors: VectorRunner {
    override static var file: String { "enums.json" }

    override static func answer(_ vector: VectorCase) throws -> VectorValue {
        let list = try vector.text("list")
        if let values = lists[list] { return VectorValue(values) }
        switch list {
        case "reminder days":
            return numbers(ReminderNotice.days)
        case "activity filters":
            let name = try vector.text("of")
            guard let activity = Activity(rawValue: name) else { throw VectorProblem("there is no activity \(name)") }
            return VectorValue(activity.filters)
        case "label sheets":
            return .list(LabelSheet.allCases.map {
                .list([.text($0.rawValue), .number(Decimal($0.columns)), .number(Decimal($0.rows))])
            })
        case "page sizes":
            return numbers(["scrolled": PageSize.scrolled, "records": PageSize.records, "whole": PageSize.whole])
        case "limits":
            return numbers([
                "changedRecords": ChangeLimit.records, "scannedFiles": ScanLimit.files,
                "scannedBytes": ScanLimit.bytesOfFile
            ])
        default:
            throw VectorProblem("there is no list \"\(list)\"")
        }
    }

    private static let lists: [String: [String]] = [
        "item statuses": values(of: ItemStatus.self),
        "roles": values(of: Role.self),
        "item orders": values(of: ItemOrder.self),
        "gaps": values(of: ItemGap.self),
        "warranty states": values(of: WarrantyState.self),
        "file kinds": values(of: FileKind.self),
        "care kinds": values(of: CareKind.self),
        "repeat units": values(of: RepeatUnit.self),
        "tag colors": values(of: TagColor.self),
        "custom field kinds": values(of: CustomFieldKind.self),
        "inbox reasons": values(of: InboxReason.self),
        "activities": values(of: Activity.self),
        "sections": values(of: InventorySection.self),
        "token scopes": values(of: TokenScope.self),
        "restore ways": values(of: RestoreWay.self),
        "recognition modes": values(of: RecognitionMode.self),
        "recognition efforts": values(of: RecognitionEffort.self),
        "feedback kinds": values(of: FeedbackKind.self)
    ]

    private static func values<List: CaseIterable & RawRepresentable<String>>(of list: List.Type) -> [String] {
        list.allCases.map(\.rawValue)
    }

    private static func numbers(_ values: [Int]) -> VectorValue {
        .list(values.map { .number(Decimal($0)) })
    }

    private static func numbers(_ values: [String: Int]) -> VectorValue {
        .object(values.mapValues { .number(Decimal($0)) })
    }
}
