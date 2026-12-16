import SwiftUI

struct StashRefreshModifier: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    let regimenModel: RegimenViewModel
    let stashModel: StashViewModel
    let cloudRevision: Int
    let importRevision: Int

    func body(content: Content) -> some View {
        content.task(
            id: StashRefreshInput(
                prediction: LevelsPredictionInput(
                    regimens: regimenModel.regimens, isActive: scenePhase == .active),
                cloudRevision: cloudRevision, importRevision: importRevision)
        ) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                await stashModel.refresh()
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
            }
        }
    }
}
