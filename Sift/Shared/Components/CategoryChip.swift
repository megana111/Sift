import SwiftUI

struct CategoryChip: View {
    let category: ItemCategory
    var isSelected: Bool = false

    var body: some View {
        Label(category.displayName, systemImage: category.iconName)
            .labelStyle(.chip)
            .font(Theme.Typography.caption.weight(.medium))
            .foregroundStyle(isSelected ? Color.white : .primary)
            .padding(.horizontal, Theme.Spacing.sm)
            .padding(.vertical, Theme.Spacing.xs)
            .background(
                isSelected ? Theme.Colors.accent : Theme.Colors.secondaryFill,
                in: Capsule()
            )
            .accessibilityLabel("Category \(category.displayName)")
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Keeps icon and text together. Inside a List, the default style reserves a wide icon column that squashes the text.
struct ChipLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Theme.Spacing.xxs) {
            configuration.icon
            configuration.title.lineLimit(1)
        }
    }
}

extension LabelStyle where Self == ChipLabelStyle {
    static var chip: ChipLabelStyle { ChipLabelStyle() }
}

#Preview {
    HStack {
        CategoryChip(category: .application)
        CategoryChip(category: .event, isSelected: true)
    }
}
