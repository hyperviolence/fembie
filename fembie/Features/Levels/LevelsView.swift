import SwiftUI
import EstradiolPK

struct LevelsView: View {
    @Environment(RegimenViewModel.self) private var regimenModel
    @Environment(CheckInViewModel.self) private var checkInModel
    @Environment(LabResultsViewModel.self) private var labResultsModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = LevelsViewModel()
    @State private var showWellbeing: Bool = false
    @State private var showModelInformation = false
    @State private var showAnalysisPrompt = false

    var body: some View {
        NavigationStack {
            List {
                StashWarningBanner()
                if !regimenModel.regimens.isEmpty {
                    Section {
                        Picker("Mode", selection: $showWellbeing) {
                            Text("Levels").tag(false)
                            Text("Levels + Wellbeing").tag(true)
                        }
                        .pickerStyle(.segmented)
                    }
                }
                if regimenModel.regimens.isEmpty
                    || regimenModel.regimens.contains(where: { $0.treatment == .estradiol }) {
                    LevelsEstradiolSection(model: model, showWellbeing: showWellbeing,
                                            checkIns: checkInModel.checkIns,
                                            loadError: regimenModel.loadError,
                                            calibrationEnabled: labResultsModel.useLatestE2ResultForCalibration)
                }
                if regimenModel.regimens.contains(where: { $0.treatment == .progesterone }) {
                    LevelsProgesteroneSection(model: model, showWellbeing: showWellbeing,
                                               checkIns: checkInModel.checkIns)
                }
                if regimenModel.regimens.contains(where: { $0.treatment == .estradiol }) {
                    LevelsRateSection(model: model, showWellbeing: showWellbeing,
                                      checkIns: checkInModel.checkIns)
                }
                LevelsAnalysisExportSection(showPrompt: $showAnalysisPrompt)
                LevelsNotificationSection()
                Section {
                    Button("Model information", systemImage: "info.circle") {
                        showModelInformation = true
                    }
                }
            }
            .navigationTitle("Levels")
            .navigationDestination(for: LevelsChartKind.self) { kind in
                LevelsChartDetailView(
                    input: LevelsPredictionInput(regimens: regimenModel.regimens,
                        calibrationEnabled: labResultsModel.useLatestE2ResultForCalibration,
                        calibrationResult: labResultsModel.useLatestE2ResultForCalibration
                            ? labResultsModel.latestE2Result : nil),
                    now: model.current?.timestamp ?? model.currentProgesterone?.timestamp ?? Date(),
                    kind: kind, showWellbeing: showWellbeing)
            }
        }
        .sheet(isPresented: $showAnalysisPrompt) {
            LevelsAnalysisPromptView()
        }
        .sheet(isPresented: $showModelInformation) {
            LevelsModelInformationView(model: model)
        }
        .task(id: showWellbeing) {
            if showWellbeing { await checkInModel.loadCheckIns() }
        }
        .task {
            if !regimenModel.hasLoaded { await regimenModel.load() }
        }
        .task(id: LevelsPredictionInput(regimens: regimenModel.regimens,
                                       isActive: scenePhase == .active,
                                       calibrationEnabled: labResultsModel.useLatestE2ResultForCalibration,
                                       calibrationResult: labResultsModel.useLatestE2ResultForCalibration ? labResultsModel.latestE2Result : nil)) {
            let input = LevelsPredictionInput(regimens: regimenModel.regimens,
                                             isActive: scenePhase == .active,
                                       calibrationEnabled: labResultsModel.useLatestE2ResultForCalibration,
                                       calibrationResult: labResultsModel.useLatestE2ResultForCalibration ? labResultsModel.latestE2Result : nil)
            guard input.isActive else { return }
            while !Task.isCancelled {
                await model.refresh(input: input)
                do { try await Task.sleep(for: .seconds(60)) }
                catch { return }
            }
        }
    }
}
