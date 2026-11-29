import SwiftUI
import UIKit

struct ActivityView: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct ClipEditorSheet: View {
    @Environment(\.presentationMode) private var presentationMode

    let title: String
    @State private var text: String
    @State private var pinItem: Bool
    let showPinToggle: Bool
    let onSave: (String, Bool) -> Void

    init(
        title: String,
        initialText: String = "",
        initialPinned: Bool = true,
        showPinToggle: Bool = true,
        onSave: @escaping (String, Bool) -> Void
    ) {
        self.title = title
        self._text = State(initialValue: initialText)
        self._pinItem = State(initialValue: initialPinned)
        self.showPinToggle = showPinToggle
        self.onSave = onSave
    }

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Contenido")) {
                    TextEditor(text: $text)
                        .frame(minHeight: 160)
                }

                if showPinToggle {
                    Section {
                        Toggle("Fijar como favorito", isOn: $pinItem)
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") {
                        presentationMode.wrappedValue.dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        onSave(text, pinItem)
                        presentationMode.wrappedValue.dismiss()
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
