import SwiftUI
import UIKit

struct ContentView: View {
    @EnvironmentObject private var updater: UpdateChecker
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            HistoryView()
                .tabItem {
                    Label("Historial", systemImage: "doc.on.clipboard")
                }
                .tag(0)

            SettingsView()
                .tabItem {
                    Label("Ajustes", systemImage: "gearshape")
                }
                .tag(1)
        }
        .alert(item: $updater.failedInstallUpdate) { update in
            Alert(
                title: Text("Activa URL Scheme en TrollStore"),
                message: Text("Para actualizar directo desde la app, activa 'URL Scheme' en TrollStore → Settings (y pulsa Rebuild Icon Cache), o descarga el .tipa en Safari."),
                primaryButton: .default(Text("Abrir en Safari")) {
                    UIApplication.shared.open(update.tipaURL)
                },
                secondaryButton: .cancel(Text("Cerrar"))
            )
        }
    }
}
