import SwiftUI

struct FolderPickerSheet: View {
    let folders: [Folder]
    let onSelect: (UUID) -> Void
    let onCancel: () -> Void

    var body: some View {
        NavigationView {
            Group {
                if folders.isEmpty {
                    VStack(spacing: 12) {
                        Spacer()
                        Image(systemName: "folder")
                            .font(.system(size: 40))
                            .foregroundColor(.secondary)
                        Text("No Folders Yet")
                            .font(.headline)
                        Text("Create a folder in the Library first.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                        Spacer()
                    }
                } else {
                    List {
                        ForEach(folders) { folder in
                            Button {
                                onSelect(folder.id)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "folder.fill")
                                        .font(.title3)
                                        .foregroundColor(TrackColor.forIndex(folder.colorIndex).color)
                                        .frame(width: 28, height: 28)
                                    Text(folder.name)
                                        .foregroundColor(.primary)
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Add to Folder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel", action: onCancel)
                }
            }
        }
        .navigationViewStyle(.stack)
    }
}
