import SwiftUI

struct TrackRowView: View {
    let track: Track
    let isSelected: Bool
    let isSelecting: Bool
    var isUnavailable: Bool = false
    let onTap: () -> Void
    let onAddToQueue: () -> Void
    let onChangeColor: () -> Void
    var onAddToFolder: (() -> Void)? = nil
    var onRemoveFromFolder: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 12) {
            // --- Tappable content area (plays the track or toggles selection) ---
            HStack(spacing: 12) {
                if isSelecting {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundColor(isSelected ? .melosPrimary : .secondary)
                }

                Circle()
                    .fill(TrackColor.forIndex(track.colorIndex).color)
                    .frame(width: 36, height: 36)

                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.body.weight(.medium))
                        .lineLimit(1)

                    if isUnavailable {
                        Label("File not found — re-import to re-link", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundColor(.orange)
                            .lineLimit(1)
                    } else {
                        Text(formatDuration(track.duration))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                Spacer()
            }
            .contentShape(Rectangle())
            .onTapGesture {
                onTap()
            }

            // --- Menu button (lives outside the tap gesture) ---
            if !isSelecting {
                Menu {
                    Button {
                        onAddToQueue()
                    } label: {
                        Label("Add to Queue", systemImage: "text.append")
                    }
                    Button {
                        onChangeColor()
                    } label: {
                        Label("Change Color", systemImage: "paintpalette")
                    }
                    if let onAddToFolder = onAddToFolder {
                        Button {
                            onAddToFolder()
                        } label: {
                            Label("Add to Folder", systemImage: "folder.badge.plus")
                        }
                    }
                    if let onRemoveFromFolder = onRemoveFromFolder {
                        Divider()
                        Button {
                            onRemoveFromFolder()
                        } label: {
                            Label("Remove from Folder", systemImage: "folder.badge.minus")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body)
                        .foregroundColor(.secondary)
                        .frame(width: 44, height: 44)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func formatDuration(_ seconds: TimeInterval) -> String {
        let totalSeconds = Int(seconds)
        let mins = totalSeconds / 60
        let secs = totalSeconds % 60
        return String(format: "%d:%02d", mins, secs)
    }
}
