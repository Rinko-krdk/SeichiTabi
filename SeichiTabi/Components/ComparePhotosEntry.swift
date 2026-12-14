import SwiftUI

/// Shared entry point for the Compare Photos screen.
struct ComparePhotosEntry: View {
    enum Style {
        case card
        case formRow
    }

    var style: Style = .card
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "square.on.square")
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 36, height: 36)
                    .background(Color.accentColor.opacity(0.12),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Compare Photos")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)

                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(style == .card ? 14 : 0)
            .background {
                if style == .card {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Color(.secondarySystemGroupedBackground))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Compare Photos")
        .accessibilityHint("Compare the anime reference with your photo.")
    }
}
