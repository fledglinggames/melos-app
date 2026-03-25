import SwiftUI

struct ProgressBarView: View {
    let currentTime: TimeInterval
    let duration: TimeInterval
    let onSeek: (TimeInterval) -> Void

    @State private var isDragging = false
    @State private var dragValue: Double = 0
    @State private var isSettling = false // iOS 26: holds dragValue briefly after finger lifts
    @State private var gestureActive = false // iOS 26: tracks real finger contact on slider

    private var progress: Double {
        guard duration > 0 else { return 0 }
        return (isDragging || isSettling) ? dragValue : currentTime / duration
    }

    var body: some View {
        VStack(spacing: 4) {
            slider
                .accentColor(.melosPrimary)

            HStack {
                Text(formatTime((isDragging || isSettling) ? dragValue * duration : currentTime))
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .monospacedDigit()

                Spacer()

                Text("-\(formatTime(duration - ((isDragging || isSettling) ? dragValue * duration : currentTime)))")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .monospacedDigit()
            }
        }
    }

    @ViewBuilder
    private var slider: some View {
        if #available(iOS 26, *) {
            // iOS 26 workaround: use DragGesture to track real finger contact
            // instead of onEditingChanged, which has spurious callbacks (FB20283439).
            // Also suppresses value "twitch" from the glass thumb animation.
            Slider(
                value: Binding(
                    get: { progress },
                    set: { newValue in
                        // Only accept values when the finger is down and
                        // the Slider is actually moving the thumb (not a
                        // track drag or post-release twitch).
                        if gestureActive && !isSettling {
                            isDragging = true
                            dragValue = newValue
                        }
                    }
                ),
                in: 0...1
            )
            .simultaneousGesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { _ in
                        gestureActive = true
                        isSettling = false
                    }
                    .onEnded { _ in
                        gestureActive = false
                        if isDragging {
                            isDragging = false
                            isSettling = true
                            onSeek(dragValue * duration)
                            // Let Slider's glass thumb animation settle before
                            // switching back to live currentTime
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                                isSettling = false
                            }
                        }
                    }
            )
        } else {
            Slider(
                value: Binding(
                    get: { progress },
                    set: { newValue in
                        isDragging = true
                        dragValue = newValue
                    }
                ),
                in: 0...1,
                onEditingChanged: { editing in
                    if !editing {
                        onSeek(dragValue * duration)
                        isDragging = false
                    }
                }
            )
        }
    }

    private func formatTime(_ seconds: TimeInterval) -> String {
        let totalSeconds = max(0, Int(seconds))
        let mins = totalSeconds / 60
        let secs = totalSeconds % 60
        return String(format: "%d:%02d", mins, secs)
    }
}
