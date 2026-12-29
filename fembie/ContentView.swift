import SwiftUI

struct ContentView: View {
    @Bindable var navigation: NotificationNavigationModel
    @AppStorage("hasCompletedFirstRunTutorial") private var hasCompletedTutorial = false
    @State private var isPresentingTutorial = false

    var body: some View {
        TabView(selection: $navigation.selectedTab) {
            ForEach(navigation.visibleTabs) { tab in
                Tab(value: tab) {
                    screen(for: tab)
                } label: {
                    Label { Text(tab.title) } icon: { Image(systemName: tab.symbol) }
                }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        // Recreate the tab container when crossing the system More threshold.
        // Otherwise UIKit can display the first tab while SwiftUI still selects Settings.
        .id(navigation.hiddenTabs.isEmpty)
        .sheet(isPresented: $navigation.isCustomizingTabs, onDismiss: navigation.finishCustomization) {
            TabVisibilityView()
        }
        .sheet(item: $navigation.presentedTab) { tab in
            screen(for: tab)
                .safeAreaInset(edge: .bottom) {
                    Button("Done") { navigation.presentedTab = nil }
                        .buttonStyle(.borderedProminent)
                        .padding()
                }
        }
        .environment(navigation)
        .fullScreenCover(isPresented: $isPresentingTutorial) {
            TutorialView {
                hasCompletedTutorial = true
                isPresentingTutorial = false
            }
        }
        .onAppear {
            isPresentingTutorial = !hasCompletedTutorial
        }
    }

    @ViewBuilder
    private func screen(for tab: AppTab) -> some View {
        switch tab {
        case .levels: LevelsView()
        case .stash: StashView()
        case .wellbeing: CheckInView()
        case .labs: LabResultsView()
        case .regimen: RegimenView()
        case .settings: SettingsView(isPresentingTutorial: $isPresentingTutorial)
        }
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        let repository = FileTrackingRepository(
            baseURL: URL.temporaryDirectory.appending(path: "FembiePreview-\(UUID())")
        )
        return ContentView(navigation: NotificationNavigationModel())
            .environment(RegimenViewModel(repository: repository))
            .environment(StashViewModel(repository: repository))
            .environment(CheckInViewModel(repository: repository))
            .environment(LabResultsViewModel(repository: repository))
            .environment(DataExportViewModel(repository: repository))
            .environment(ICloudSyncViewModel(repository: repository))
            .environment(LevelsNotificationViewModel())
            .environment(CheckInReminderViewModel())
            .environment(RegimenNotificationViewModel())
    }
}
