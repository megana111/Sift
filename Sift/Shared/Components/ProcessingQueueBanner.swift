import SwiftUI

struct ProcessingQueueBanner: View {
    let queued: Int
    let processing: Int
    let completed: Int
    let failed: Int
    let isPaused: Bool
    var onPauseResume: () -> Void
    var onRetryFailed: (() -> Void)? = nil

    private var isActive: Bool {
        queued + processing + failed > 0
    }

    var body: some View {
        if isActive {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                HStack {
                    Label(isPaused ? "Queue paused" : "Processing queue", systemImage: isPaused ? "pause.circle.fill" : "arrow.triangle.2.circlepath")
                        .font(Theme.Typography.headline)
                    Spacer()
                    Button(isPaused ? "Resume" : "Pause", action: onPauseResume)
                        .buttonStyle(.bordered)
                        .accessibilityLabel(isPaused ? "Resume processing queue" : "Pause processing queue")
                }

                HStack(spacing: Theme.Spacing.md) {
                    metric("Queued", queued)
                    metric("Active", processing)
                    metric("Done", completed)
                    metric("Failed", failed)
                }

                if failed > 0, let onRetryFailed {
                    Button("Retry failed", action: onRetryFailed)
                        .font(Theme.Typography.caption.weight(.semibold))
                        .accessibilityLabel("Retry all failed items")
                }
            }
            .siftCardStyle()
            .accessibilityElement(children: .contain)
        }
    }

    private func metric(_ title: String, _ value: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)")
                .font(Theme.Typography.headline)
            Text(title)
                .font(Theme.Typography.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityLabel("\(title): \(value)")
    }
}

#Preview {
    ProcessingQueueBanner(
        queued: 4,
        processing: 1,
        completed: 12,
        failed: 2,
        isPaused: false,
        onPauseResume: {},
        onRetryFailed: {}
    )
    .padding()
}
