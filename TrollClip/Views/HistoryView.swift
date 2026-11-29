import SwiftUI
import UIKit

private struct SharePayload: Identifiable {
    let id = UUID()
    let items: [Any]
}

struct HistoryView: View {
    @EnvironmentObject private var store: ClipboardStore
    @EnvironmentObject private var monitor: BackgroundClipboardMonitor
    @EnvironmentObject private var updater: UpdateChecker

    @State private var selectedFilter: ClipFilter = .all
    @State private var searchText = ""
    @State private var toastMessage: String?
    @State private var showingNewSnippet = false
    @State private var editingItem: ClipboardItem?
    @State private var sharePayload: SharePayload?

    private var visibleItems: [ClipboardItem] {
        store.filteredItems(filter: selectedFilter, query: searchText)
    }

    var body: some View {
        NavigationView {
            ZStack(alignment: .bottom) {
                VStack(spacing: 0) {
                    headerControls

                    if updater.shouldShowBanner, let update = updater.availableUpdate {
                        updateBanner(for: update)
                    }

                    if visibleItems.isEmpty {
                        emptyStateView
                    } else {
                        List {
                            ForEach(visibleItems) { item in
                                ClipboardRowView(
                                    item: item,
                                    onPinTap: {
                                        store.togglePin(item)
                                        showToast(item.isPinned ? "Desfijado" : "Fijado")
                                    }
                                )
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    copyItem(item)
                                }
                                .contextMenu {
                                    Button {
                                        copyItem(item)
                                    } label: {
                                        Label("Copiar", systemImage: "doc.on.doc")
                                    }

                                    Button {
                                        store.togglePin(item)
                                    } label: {
                                        Label(
                                            item.isPinned ? "Desfijar" : "Fijar",
                                            systemImage: item.isPinned ? "pin.slash" : "pin"
                                        )
                                    }

                                    Button {
                                        editingItem = item
                                    } label: {
                                        Label("Editar", systemImage: "pencil")
                                    }

                                    if let url = item.detectedURL {
                                        Button {
                                            UIApplication.shared.open(url)
                                        } label: {
                                            Label("Abrir enlace", systemImage: "safari")
                                        }
                                    }

                                    Button {
                                        sharePayload = SharePayload(items: [item.text])
                                    } label: {
                                        Label("Compartir", systemImage: "square.and.arrow.up")
                                    }

                                    Divider()

                                    Button {
                                        store.delete(item)
                                    } label: {
                                        Label("Borrar", systemImage: "trash")
                                    }
                                }
                            }
                            .onDelete(perform: deleteItems)
                        }
                        .listStyle(InsetGroupedListStyle())
                    }
                }

                if let toast = toastMessage {
                    Text(toast)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Color.black.opacity(0.82)))
                        .padding(.bottom, 16)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .navigationTitle("TrollClip")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        captureManually()
                    } label: {
                        Label("Capturar", systemImage: "arrow.down.doc")
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showingNewSnippet = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showingNewSnippet) {
                ClipEditorSheet(title: "Nuevo snippet") { text, pin in
                    store.upsert(text: text, source: "Manual", pinOnCreate: pin)
                    showToast("Snippet guardado")
                }
            }
            .sheet(item: $editingItem) { item in
                ClipEditorSheet(
                    title: "Editar elemento",
                    initialText: item.text,
                    initialPinned: item.isPinned,
                    showPinToggle: false
                ) { updatedText, _ in
                    store.updateText(of: item, to: updatedText)
                    showToast("Elemento actualizado")
                }
            }
            .sheet(item: $sharePayload) { payload in
                ActivityView(activityItems: payload.items)
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    private func updateBanner(for update: AppUpdateInfo) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.circle.fill")
                .foregroundColor(.white)

            VStack(alignment: .leading, spacing: 1) {
                Text("Actualización disponible")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                Text("Build #\(update.buildNumber) lista para TrollStore")
                    .font(.system(size: 11, weight: .regular))
                    .foregroundColor(Color.white.opacity(0.9))
            }

            Spacer()

            Button("Actualizar") {
                updater.installUpdateInTrollStore(update)
            }
            .font(.system(size: 12, weight: .bold))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(Color.white))
            .foregroundColor(.blue)

            Button {
                updater.dismissBanner()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(Color.white.opacity(0.85))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color.blue)
    }

    private var headerControls: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(monitor.isBackgroundMonitorActive ? Color.green : Color.orange)
                        .frame(width: 8, height: 8)
                    Text(monitor.isBackgroundMonitorActive ? "Captura automática activa (cualquier app)" : "Captura en 2º plano pausada")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                if !monitor.isBackgroundMonitorActive {
                    Button("Activar") {
                        monitor.setBackgroundMonitorEnabled(true)
                        showToast("Monitor automático activado")
                    }
                    .font(.system(size: 12, weight: .semibold))
                } else if #available(iOS 16.0, *) {
                    PasteButton(payloadType: String.self) { strings in
                        guard let text = strings.first,
                              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                            return
                        }
                        store.upsert(text: text, source: "Pegar directo")
                        showToast("Guardado sin alertas")
                    }
                    .labelStyle(.titleAndIcon)
                    .controlSize(.small)
                }
            }
            .padding(.horizontal)
            .padding(.top, 8)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)
                TextField("Buscar texto o enlace...", text: $searchText)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(PlainButtonStyle())
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(UIColor.secondarySystemGroupedBackground))
            )
            .padding(.horizontal)

            Picker("Filtro", selection: $selectedFilter) {
                ForEach(ClipFilter.allCases) { filter in
                    Text(filter.rawValue).tag(filter)
                }
            }
            .pickerStyle(SegmentedPickerStyle())
            .padding(.horizontal)
            .padding(.bottom, 8)
        }
        .background(Color(UIColor.systemGroupedBackground))
    }

    private var emptyStateView: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "doc.on.clipboard")
                .font(.system(size: 46))
                .foregroundColor(.secondary)
            Text(searchText.isEmpty ? "Tu historial está vacío" : "Sin coincidencias")
                .font(.headline)
            Text(
                searchText.isEmpty
                    ? "Copia cualquier texto y vuelve aquí, pulsa Capturar o abre el teclado TrollClip en cualquier app."
                    : "Prueba con otra búsqueda o cambia el filtro."
            )
            .font(.subheadline)
            .foregroundColor(.secondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 32)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(UIColor.systemGroupedBackground))
    }

    private func deleteItems(at offsets: IndexSet) {
        for index in offsets {
            if index < visibleItems.count {
                store.delete(visibleItems[index])
            }
        }
    }

    private func copyItem(_ item: ClipboardItem) {
        store.copyToPasteboard(item)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        showToast("Copiado al portapapeles")
    }

    private func captureManually() {
        let outcome = monitor.captureOnForeground(source: "App", force: true)
        switch outcome {
        case .captured:
            showToast("Capturado del portapapeles")
        case .bumped:
            showToast("Ya existía — movido arriba")
        case .unchanged, .emptyOrDenied:
            showToast("No hay texto nuevo en el portapapeles")
        }
    }

    private func showToast(_ message: String) {
        withAnimation(.easeInOut(duration: 0.2)) {
            toastMessage = message
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            withAnimation(.easeInOut(duration: 0.2)) {
                if toastMessage == message {
                    toastMessage = nil
                }
            }
        }
    }
}

private struct ClipboardRowView: View {
    let item: ClipboardItem
    let onPinTap: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: item.kind.systemImage)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(item.kind == .link ? .blue : .accentColor)

                    Text(item.kind.label)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)

                    Text("•")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    Text(item.sourceLabel)
                        .font(.caption)
                        .foregroundColor(.secondary)

                    Spacer()

                    if item.copyCount > 1 {
                        Text("×\(item.copyCount)")
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.secondary.opacity(0.15)))
                            .foregroundColor(.secondary)
                    }

                    Text(item.relativeDateText)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }

                Text(item.text)
                    .font(.body)
                    .lineLimit(3)
                    .foregroundColor(.primary)
            }

            Button(action: onPinTap) {
                Image(systemName: item.isPinned ? "pin.fill" : "pin")
                    .foregroundColor(item.isPinned ? .orange : Color.secondary.opacity(0.5))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(PlainButtonStyle())
        }
        .padding(.vertical, 4)
    }
}
