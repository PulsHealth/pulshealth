import SwiftUI

/// Something long-running, in a list row: what it is, where it stands, a bar
/// that is determinate when the work can say how far it is and a spinner when
/// it cannot (HealthKit never says how many samples a type holds), and a
/// Cancel when stopping it is an option.
struct ProgressBanner: View {
    let title: String
    var subtitle: String?
    var reservesSubtitleSpace = false
    /// 0…1 for a determinate bar; nil for an indeterminate one.
    var fraction: Double?
    var onCancel: (() -> Void)?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Group {
                        // The longest step names wrap at the largest text sizes.
                        if reservesSubtitleSpace, dynamicTypeSize.isAccessibilitySize {
                            Text(title).lineLimit(2, reservesSpace: true)
                        } else {
                            Text(title)
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    if let subtitle {
                        Group {
                            if reservesSubtitleSpace {
                                // An empty text gives up its reserved lines,
                                // so a hidden one holds the height.
                                Text(verbatim: "A\nA").hidden()
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .overlay(alignment: .topLeading) { Text(subtitle).lineLimit(2) }
                            } else {
                                Text(subtitle)
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                if let onCancel {
                    Button("Cancel", role: .destructive, action: onCancel)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            }
            if let fraction {
                ProgressView(value: min(max(fraction, 0), 1))
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .padding(.vertical, 4)
    }
}
