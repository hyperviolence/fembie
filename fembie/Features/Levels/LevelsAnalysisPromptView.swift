import SwiftUI
import UIKit

struct LevelsAnalysisPromptView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var prompt = String(localized: """
        Analyze the attached fembie JSON export for possible relationships between hormone levels and wellbeing. \
        The estradiol and progesterone values are model estimates, not blood measurements. Values after \
        forecastStartsAfter are forecasts. Progesterone is an approximation of an approximation and is not \
        clinically validated. Wellbeing entries have their own timestamps and use a 0–10 scale.

        Explore possible temporal associations, including plausible time lags, and describe which observations \
        support them. Consider missing data, sample timing, small sample sizes, trends, and alternative explanations. \
        Clearly distinguish observations from hypotheses and avoid treating correlation as causation. State the \
        limits of the data and any uncertainty. Do not treat forecasts as observed outcomes or provide medical advice.
        """)
    @State private var copied = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $prompt)
                        .frame(minHeight: 240)
                        .accessibilityLabel("Analysis prompt")
                } footer: {
                    Text("Edit and copy this prompt, then attach the exported JSON when you send it.")
                }
                Button(copied ? "Copied" : "Copy prompt", systemImage: "doc.on.doc") {
                    UIPasteboard.general.string = prompt
                    copied = true
                }
            }
            .navigationTitle("Analysis prompt")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onChange(of: prompt) { copied = false }
        }
    }
}
