import SwiftUI

struct FolderRowView: View {
    let folder: Folder
    let trackCount: Int
    let canMoveUp: Bool
    let canMoveDown: Bool
    let onRename: () -> Void
    let onChangeColor: () -> Void
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "folder.fill")
                .font(.title2)
                .foregroundColor(TrackColor.forIndex(folder.colorIndex).color)
                .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 2) {
                Text(folder.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)

                Text("\(trackCount) track\(trackCount == 1 ? "" : "s")")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Spacer()

            Menu {
                Button {
                    onRename()
                } label: {
                    Label("Rename Folder", systemImage: "pencil")
                }
                Button {
                    onChangeColor()
                } label: {
                    Label("Change Folder Color", systemImage: "paintpalette")
                }
                Button {
                    onMoveUp()
                } label: {
                    Label("Reorder Folder Up", systemImage: "arrow.up")
                }
                .disabled(!canMoveUp)
                Button {
                    onMoveDown()
                } label: {
                    Label("Reorder Folder Down", systemImage: "arrow.down")
                }
                .disabled(!canMoveDown)
                Divider()
                Button(role: .destructive) {
                    onDelete()
                } label: {
                    Label("Delete Folder", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.body)
                    .foregroundColor(.secondary)
                    .frame(width: 44, height: 44)
            }
        }
        .padding(.vertical, 4)
    }
}
