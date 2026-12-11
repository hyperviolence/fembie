import Foundation

nonisolated enum LevelsPredictionError: LocalizedError {
    case unsupportedRegimen
    case invalidCalibration(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedRegimen:
            """
            No prediction model is available for the saved formulation and route. \
            Intramuscular and subcutaneous EEn, EUn, and EV, and transdermal estradiol gel are supported. \
            EUn SC and EV SC estimates use experimental IM-derived assumptions. \
            EV SC is an approximation of an approximation, not fitted to SC data or clinically validated.
            """
        case .invalidCalibration(let message): message
        }
    }
}
