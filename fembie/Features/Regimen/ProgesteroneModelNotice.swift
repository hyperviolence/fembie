import SwiftUI

struct ProgesteroneModelNotice: View {
    var body: some View {
        Text("""
             Experimental progesterone estimate: an approximation of an approximation, fitted to approximate readings \
             from six postmenopausal women after one fasting 100 mg oral dose. The early fit is poor and its rates \
             are unresolved. Adjustable doses, repeated dosing, and times outside 0.5–24 hours use unvalidated linear \
             scaling, accumulation, and extrapolation. The assumed baseline is added once. Food effects and individual \
             variability are not modeled. Oral capsules only; not applicable to rectal use. Not medical advice.
             """)
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}
