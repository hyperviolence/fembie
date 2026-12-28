import SwiftUI

struct SettingsTabsSection: View {
    @Environment(NotificationNavigationModel.self) private var navigation

    var body: some View {
        Section {
            Button("Customize tabs", systemImage: "slider.horizontal.3") {
                navigation.selectedTab = .settings
                navigation.isCustomizingTabs = true
            }
        }

        if !navigation.hiddenTabs.isEmpty {
            Section("Hidden tabs") {
                ForEach(AppTab.allCases.filter { navigation.hiddenTabs.contains($0) }) { tab in
                    Button {
                        navigation.open(tab)
                    } label: {
                        Label { Text(tab.title) } icon: { Image(systemName: tab.symbol) }
                    }
                }
            }
        }
    }
}
