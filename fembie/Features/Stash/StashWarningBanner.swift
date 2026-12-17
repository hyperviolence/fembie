import SwiftUI

struct StashWarningBanner: View {
    @Environment(StashViewModel.self) private var model
    @Environment(NotificationNavigationModel.self) private var navigation

    var body: some View {
        if !model.currentWarnings.isEmpty {
            Section {
                Button {
                    navigation.selectedTab = .stash
                } label: {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                        VStack(alignment: .leading) {
                            Text("\(model.currentWarnings.count.formatted(.number)) Stash warnings")
                                .foregroundStyle(.primary)
                            Text("Review Stash").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.secondary)
                    }
                }
                .accessibilityLabel(
                    "\(model.currentWarnings.count.formatted(.number)) Stash warnings. Review " +
                        "Stash.")
            }
        }
    }
}
