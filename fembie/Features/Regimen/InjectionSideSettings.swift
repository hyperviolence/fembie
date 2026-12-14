import SwiftUI

struct InjectionSideSettings: View {
    @Bindable var model: RegimenViewModel

    var body: some View {
        Toggle("Track injection sides", isOn: $model.tracksInjectionSides)
        if model.tracksInjectionSides {
            Picker("First injection side", selection: $model.firstInjectionSide) {
                ForEach(InjectionSide.allCases) { side in
                    Text(side.label).tag(side)
                }
            }
            Text("Suggestions alternate after recorded injections. "
                 + "Skipped and assumed doses do not change the next side.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
