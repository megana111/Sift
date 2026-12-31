import SwiftUI

struct PriorityBadge: View {
    let priority: Priority

    private var tint: Color {
        switch priority {
        case .low: return .secondary
        case .medium: return .blue
        case .high: return .orange
        case .urgent: return .red
        }
    }

    private var symbol: String {
        switch priority {
        case .low: return "arrow.down"
        case .medium: return "equal"
        case .high: return "arrow.up"
        case .urgent: return "exclamationmark.2"
        }
    }

    var body: some View {
        Label(priority.displayName, systemImage: symbol)
            .labelStyle(.chip)
            .font(Theme.Typography.caption.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, Theme.Spacing.xs)
            .padding(.vertical, Theme.Spacing.xxs)
            .background(tint.opacity(0.12), in: Capsule())
            .accessibilityLabel("Priority \(priority.displayName)")
    }
}

#Preview {
    PriorityBadge(priority: .high)
}
