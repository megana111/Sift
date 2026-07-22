import SwiftUI

struct CategoryChip: View {
    let category: ItemCategory
    var isSelected: Bool = false

    var body: some View {
        Label(category.displayName, systemImage: category.iconName)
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

#Preview {
    HStack {
        CategoryChip(category: .application)
        CategoryChip(category: .event, isSelected: true)
    }
}
