import SwiftUI
import UIKit

private struct ExportFileItem: Identifiable {
    let id = UUID()
    let url: URL
}

private enum ClearConfirmMode: Identifiable {
    case unpinned
    case all

    var id: Int { hashValue }
}

struct SettingsView: View {
    @EnvironmentObject private var store: ClipboardStore
    @EnvironmentObject private var monitor: BackgroundClipboardMonitor
    @EnvironmentObject private var updater: UpdateChecker

    @State private var confirmClearMode: ClearConfirmMode?
    @State private var exportFile: ExportFileItem?

    private let maxOptions = [50, 150, 300, 500]

    var body: some View {
        NavigationView {
            Form {
                Section(
                    header: Text("Captura Automática en Segundo Plano"),
                    footer: Text("Activado por defecto usando permisos de TrollStore para guardar automáticamente todo lo que copies en cualquier app (incluso usando el teclado normal de Apple). Solo evita cerrar TrollClip deslizando hacia arriba en el selector de apps.")
                ) {
                    Toggle(
                        "Monitor en segundo plano",
                        isOn: Binding(
                            get: { store.backgroundMonitorEnabled },
                            set: { monitor.setBackgroundMonitorEnabled($0) }
                        )
                    )

                    if store.backgroundMonitorEnabled {
                        Toggle(
                            "Aviso si iOS bloquea lectura oculta",
                            isOn: Binding(
                                get: { store.notifyOnBackgroundCapture },
                                set: { enabled in
                                    if enabled {
                                        monitor.requestNotificationPermission { granted in
                                            store.notifyOnBackgroundCapture = granted
                                        }
                                    } else {
                                        store.notifyOnBackgroundCapture = false
                                    }
                                }
                            )
                        )
                    }

                    Toggle("Capturar al abrir el teclado", isOn: $store.autoCaptureOnKeyboard)

                    Picker("Límite (sin fijar)", selection: $store.maxUnpinnedItems) {
                        ForEach(maxOptions, id: \.self) { count in
                            Text("\(count) elementos").tag(count)
                        }
                    }
                }

                Section(header: Text("Configurar Teclado Global")) {
                    SetupStepRow(
                        number: "1",
                        title: "Añade el teclado TrollClip",
                        detail: "Ajustes → General → Teclado → Teclados → Añadir nuevo teclado → TrollClip."
                    )
                    SetupStepRow(
                        number: "2",
                        title: "Activa Permitir acceso completo",
                        detail: "Necesario para leer y guardar el historial compartido con la app."
                    )
                    SetupStepRow(
                        number: "3",
                        title: "Solo en iOS 16+: Permitir pegar",
                        detail: "En iOS 14/15 no hace falta. En iOS 16+, Ajustes → TrollClip → Pegar desde otras apps → Permitir."
                    )

                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        Label("Abrir Ajustes de TrollClip", systemImage: "arrow.up.forward.app")
                    }
                }

                Section(header: Text("Datos y Respaldo")) {
                    Button {
                        exportHistory()
                    } label: {
                        Label("Exportar historial (JSON)", systemImage: "square.and.arrow.up")
                    }
                    .disabled(store.items.isEmpty)

                    Button {
                        confirmClearMode = .unpinned
                    } label: {
                        Label("Borrar historial no fijado", systemImage: "trash")
                            .foregroundColor(store.items.allSatisfy { $0.isPinned } ? .secondary : .red)
                    }
                    .disabled(store.items.allSatisfy { $0.isPinned })

                    Button {
                        confirmClearMode = .all
                    } label: {
                        Label("Borrar todo (incluidos fijados)", systemImage: "trash.fill")
                            .foregroundColor(store.items.isEmpty ? .secondary : .red)
                    }
                    .disabled(store.items.isEmpty)
                }

                Section(
                    header: Text("Actualizaciones (TrollStore)"),
                    footer: Text("Activa 'URL Scheme' en TrollStore → Settings para descargar e instalar nuevas versiones con 1 toque.")
                ) {
                    LabeledContentRow(
                        label: "Versión actual",
                        value: updater.currentVersionLabel
                    )

                    if let update = updater.availableUpdate {
                        Button {
                            updater.installUpdateInTrollStore(update)
                        } label: {
                            Label("Instalar Build #\(update.buildNumber) en TrollStore", systemImage: "arrow.down.circle.fill")
                        }
                    }

                    Button {
                        updater.checkForUpdates(userInitiated: true)
                    } label: {
                        HStack {
                            Label("Buscar actualización", systemImage: "arrow.clockwise")
                            Spacer()
                            if updater.isChecking {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(updater.isChecking)

                    if let status = updater.statusMessage {
                        Text(status)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                Section(header: Text("Diagnóstico")) {
                    LabeledContentRow(
                        label: "App Group compartido",
                        value: store.isAppGroupAvailable ? "Conectado" : "Solo local"
                    )
                    LabeledContentRow(
                        label: "Elementos guardados",
                        value: "\(store.items.count)"
                    )
                    LabeledContentRow(
                        label: "Fijados",
                        value: "\(store.items.filter { $0.isPinned }.count)"
                    )
                    LabeledContentRow(
                        label: "Eventos 2º plano",
                        value: "\(monitor.backgroundEventsDetected)"
                    )
                }
            }
            .navigationTitle("Ajustes")
            .alert(item: $confirmClearMode) { mode in
                switch mode {
                case .unpinned:
                    return Alert(
                        title: Text("¿Borrar historial no fijado?"),
                        message: Text("Se conservarán todos tus elementos fijados."),
                        primaryButton: .destructive(Text("Borrar")) {
                            store.clearUnpinned()
                        },
                        secondaryButton: .cancel(Text("Cancelar"))
                    )
                case .all:
                    return Alert(
                        title: Text("¿Borrar todo el historial?"),
                        message: Text("Esta acción eliminará también los elementos fijados y no se puede deshacer."),
                        primaryButton: .destructive(Text("Borrar todo")) {
                            store.clearAll()
                        },
                        secondaryButton: .cancel(Text("Cancelar"))
                    )
                }
            }
            .sheet(item: $exportFile) { file in
                ActivityView(activityItems: [file.url])
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    private func exportHistory() {
        guard let data = store.exportJSONData() else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("TrollClip-Historial.json")
        do {
            try data.write(to: url, options: .atomic)
            exportFile = ExportFileItem(url: url)
        } catch {
            // Ignore write failures in temporary directory
        }
    }
}

private struct SetupStepRow: View {
    let number: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(number)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.accentColor))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

private struct LabeledContentRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack {
            Text(label)
            Spacer()
            Text(value)
                .foregroundColor(.secondary)
        }
    }
}
