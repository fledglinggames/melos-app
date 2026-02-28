import SwiftUI

struct ColorPickerSheet: View {
    let currentColorIndex: Int
    let onSelect: (Int) -> Void
    let onCancel: () -> Void

    var body: some View {
        NavigationView {
            VStack(spacing: 24) {
                Text("Choose a Color")
                    .font(.headline)
                    .padding(.top, 20)

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: 4), spacing: 16) {
                    ForEach(TrackColor.allCases, id: \.rawValue) { trackColor in
                        Button {
                            onSelect(trackColor.rawValue)
                        } label: {
                            Circle()
                                .fill(trackColor.color)
                                .frame(width: 56, height: 56)
                                .overlay(
                                    Circle()
                                        .strokeBorder(Color.melosPrimary, lineWidth: trackColor.rawValue == currentColorIndex ? 3 : 0)
                                )
                                .overlay(
                                    Group {
                                        if trackColor.rawValue == currentColorIndex {
                                            Image(systemName: "checkmark")
                                                .font(.body.weight(.bold))
                                                .foregroundColor(.primary)
                                        }
                                    }
                                )
                        }
                    }
                }
                .padding(.horizontal, 32)

                Spacer()
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") {
                        onCancel()
                    }
                }
            }
        }
    }
}
