import SwiftUI

struct ValerateSubcutaneousNotice: View {
    static func applies(ester: EstradiolType, route: EstradiolRoute) -> Bool {
        ester == .estradiolValerate && route == .subcutaneous
    }

    var body: some View {
        Text("""
            Experimental EV SC: an approximation of an approximation. This IM-derived model assumes a \
            10% lower depot release rate; it is not fitted to SC data or clinically validated. \
            Carrier oil is not accounted for.
            """)
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}
