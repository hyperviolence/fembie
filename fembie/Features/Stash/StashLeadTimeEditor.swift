import SwiftUI

struct StashLeadTimeEditor: View {
    let title: String
    @Binding var lead: StashLeadTime

    var body: some View {
        Stepper(title + ": " + lead.value.formatted(.number), value: $lead.value, in: 0...1_200)
        Picker("Lead unit", selection: $lead.unit) {
            ForEach(StashLeadTime.Unit.allCases, id: \.self) { unit in
                Text(unit.rawValue.capitalized).tag(unit)
            }
        }
    }
}
