import SwiftUI

struct FolderNameSheet: View {
    let title: String
    let initialName: String
    let confirmLabel: String
    let onConfirm: (String) -> Void
    let onCancel: () -> Void

    @State private var name: String = ""
    @FocusState private var nameFocused: Bool

    private var trimmed: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationView {
            Form {
                TextField("Folder name", text: $name)
                    .focused($nameFocused)
                    .submitLabel(.done)
                    .onSubmit(submit)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel", action: onCancel)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(confirmLabel, action: submit)
                        .disabled(trimmed.isEmpty)
                }
            }
        }
        .onAppear {
            name = initialName
            nameFocused = true
        }
    }

    private func submit() {
        guard !trimmed.isEmpty else { return }
        onConfirm(trimmed)
    }
}
