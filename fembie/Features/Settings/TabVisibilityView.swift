import SwiftUI

struct TabVisibilityView: View {
    @Environment(NotificationNavigationModel.self) private var navigation
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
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
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
