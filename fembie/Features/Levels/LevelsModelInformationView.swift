import SwiftUI
import EstradiolPK

struct LevelsModelInformationView: View {
    let model: LevelsViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if !model.progesteronePoints.isEmpty {
                    Section("Progesterone · oral micronized capsule") {
                        ProgesteroneModelNotice()
                        if let url = URL(string: "https://doi.org/10.1016/S0015-0282(99)00553-1") {
                            Link("Levine & Watson (2000) · source study", destination: url)
                        }
                        Text("""
                             Progesterone is plotted on its own ng/mL axis and is never adjusted by an E2 lab result \
                             or used for E2 level alerts.
                             """)
                    }
                }
                if model.modelIdentifier != nil {
                Section("Estradiol model") {
                        Text(
                            """
                            Estimates include recorded history only, with untouched past doses assumed taken. \
                            Earlier doses and individual variability are not included.
                            """
                        )
                        .foregroundStyle(.secondary)
                    if let modelIdentifier = model.modelIdentifier {
                        Text(modelIdentifier)
                            .font(.caption)
                    }
                    if model.modelIdentifier == TransdermalGelModel().modelIdentifier {
                        GelModelInformationSection()
                    } else {
                        if let sourceURL = URL(string: "https://estrannai.se") {
                            Link(model.modelSource, destination: sourceURL)
                        }
                        DisclosureGroup("MIT license · Copyright © 2025 alix") {
                            Text(EstrannaiseAttribution.license)
                                .font(.caption)
                        }
                    }
                    Text("Modeled estimates are not blood test measurements.")
                        .foregroundStyle(.secondary)
                }
                }
            }
            .navigationTitle("Model information")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
