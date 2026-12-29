import Foundation

@MainActor
struct LevelsAnalysisExportPreparer {
    enum PreparationError: LocalizedError {
        case busy
        case unavailable(String)

        var errorDescription: String? {
            switch self {
            case .busy: "Data is still updating. Please try again."
            case .unavailable(let message): message
            }
        }
    }

    func makeFile(regimens: RegimenViewModel, checkIns: CheckInViewModel,
                  labResults: LabResultsViewModel, now: Date = Date()) async throws -> DataExportFile {
        guard !checkIns.isBusy else { throw PreparationError.busy }
        await checkIns.loadCheckIns()
        if let message = checkIns.historyError { throw PreparationError.unavailable(message) }
        let recordedCheckIns = checkIns.checkIns
        if labResults.useLatestE2ResultForCalibration {
            await labResults.load(force: true)
            if let message = labResults.message { throw PreparationError.unavailable(message) }
            guard labResults.hasLoaded else { throw PreparationError.busy }
        }
        guard regimens.hasLoaded, regimens.loadError == nil else {
            throw PreparationError.unavailable(regimens.loadError ?? "Regimens are still loading.")
        }
        let input = LevelsPredictionInput(regimens: regimens.regimens,
            calibrationEnabled: labResults.useLatestE2ResultForCalibration,
            calibrationResult: labResults.useLatestE2ResultForCalibration ? labResults.latestE2Result : nil)
        let predictions = LevelsViewModel()
        await predictions.refresh(input: input, now: now)
        try Task.checkCancellation()
        if let message = predictions.progesteroneMessage { throw PreparationError.unavailable(message) }
        if input.regimens.contains(where: { $0.treatment == .estradiol }), let message = predictions.message {
            throw PreparationError.unavailable(message)
        }
        return try LevelsAnalysisExport(generatedAt: now,
            estradiolModel: predictions.modelIdentifier, calibration: predictions.calibrationMessage,
            estradiol: predictions.points, progesterone: predictions.progesteronePoints,
            wellbeing: recordedCheckIns).makeFile()
    }
}
