import SwiftUI

struct StashWarningsSection: View {
    @Environment(StashViewModel.self) private var model

    var body: some View {
        if !model.currentWarnings.isEmpty {
            Section("Stash warnings") {
                ForEach(model.currentWarnings) { warning in
                    VStack(alignment: .leading) {
                        Label(warning.title, systemImage: "exclamationmark.triangle.fill").bold()
                        Text(warning.message)
                    }
                    .foregroundStyle(.red)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}
