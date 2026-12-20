import SwiftUI

struct SettingsTabsSection: View {
    @Environment(NotificationNavigationModel.self) private var navigation

    var body: some View {
        Section {
            NavigationLink {
                Form {
                    Section {
                        ForEach(AppTab.allCases.filter { $0 != .settings }) { tab in
                            Toggle(isOn: Binding(
                                get: { !navigation.hiddenTabs.contains(tab) },
                                set: { navigation.setVisible($0, for: tab) }
                            )) {
                                Label { Text(tab.title) } icon: { Image(systemName: tab.symbol) }
                            }
                        }
                    } footer: {
                        Text("Open hidden tabs from Settings. Settings always stays visible.")
                    }
                }
                .navigationTitle("Customize tabs")
            } label: {
                Label("Customize tabs", systemImage: "slider.horizontal.3")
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
