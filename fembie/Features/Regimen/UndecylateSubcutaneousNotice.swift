import SwiftUI

struct UndecylateSubcutaneousNotice: View {
    var body: some View {
        Text("""
            Experimental EUn SC estimate. This IM-derived model is not fitted to SC data or clinically validated. \
            Carrier oil is not accounted for.
            """)
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}
