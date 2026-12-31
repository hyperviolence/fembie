import Foundation

nonisolated enum LabTest: String, Codable, CaseIterable, Identifiable, Sendable {
    case estradiol = "E2"
    case testosterone = "Testosterone"
    case luteinizingHormone = "LH"
    case shbg = "SHBG"

    var id: Self { self }

    var unit: [String] {
        switch self {
        case .estradiol: ["pg/mL", "pmol/L"]
        case .testosterone: ["ng/dL", "pg/mL"]
        case .luteinizingHormone: ["mIU/mL", "mlE/ml"]
        case .shbg: ["nmol/L"]
        }
    }

    func standardizedValue(_ value: Double, from inputUnit: String) -> (value: Double, unit: String) {
        guard self == .estradiol, inputUnit == "pmol/L" else {
            return (value, inputUnit)
        }

        return (value * 0.27238, "pg/mL")
    }
}
