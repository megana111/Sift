import SwiftUI

struct ConfidenceBadge: View {
    let confidence: Double
    var label: String = "Confidence"

    private var percent: Int {
        Int((confidence.clamped(to: 0...1) * 100).rounded())
    }

    private var tone: Color {
        switch confidence {
        case 0.8...: return Theme.Colors.success
        case 0.5..<0.8: return Theme.Colors.warning
        default: return Theme.Colors.danger
        }
    }

    private var levelText: String {
        switch confidence {
        case 0.8...: return "High"
        case 0.5..<0.8: return "Medium"
        default: return "Low"
        }
    }

    var body: some View {
        HStack(spacing: Theme.Spacing.xxs) {
            Image(systemName: "gauge.with.dots.needle.33percent")
                .imageScale(.small)
            Text("\(percent)%")
                .font(Theme.Typography.caption.weight(.semibold))
        }
        .foregroundStyle(tone)
        .padding(.horizontal, Theme.Spacing.xs)
        .padding(.vertical, Theme.Spacing.xxs)
        .background(tone.opacity(0.12), in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) \(levelText), \(percent) percent")
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}

#Preview {
    ConfidenceBadge(confidence: 0.86)
}
