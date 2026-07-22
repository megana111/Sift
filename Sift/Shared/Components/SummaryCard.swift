import SwiftUI

struct SummaryCard: View {
    let title: String
    let value: String
    let systemImage: String
    var tint: Color = Theme.Colors.accent
    var accessibilityHint: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack {
                Image(systemName: systemImage)
                    .foregroundStyle(tint)
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
            }
            Text(value)
                .font(Theme.Typography.title)
                .foregroundStyle(.primary)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            Text(title)
                .font(Theme.Typography.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .siftCardStyle()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title): \(value)")
        .accessibilityHint(accessibilityHint ?? "")
    }
}

#Preview {
    SummaryCard(title: "Needs Review", value: "3", systemImage: "tray.full")
        .padding()
}
