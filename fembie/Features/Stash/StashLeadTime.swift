import Foundation

nonisolated struct StashLeadTime: Codable, Equatable, Sendable {
    enum Unit: String, Codable, CaseIterable, Sendable {
        case days, weeks, months
        var component: Calendar.Component {
            switch self {
            case .days: .day
            case .weeks: .weekOfYear
            case .months: .month
            }
        }
    }

    var value = 7
    var unit: Unit = .days

    func date(before date: Date, calendar: Calendar) -> Date? {
        calendar.date(byAdding: unit.component, value: -value, to: date)
    }

    func validate() throws {
        guard (0...1_200).contains(value) else { throw StashError.invalidData }
    }
}
