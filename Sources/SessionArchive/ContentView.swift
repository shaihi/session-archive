import ArchiveCore
import SwiftUI

struct ContentView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            HeaderView(model: model)
            FilterBar(model: model)
            Divider()
            SessionList(model: model)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !model.selection.isEmpty { SelectionBar(model: model).transition(.move(edge: .bottom).combined(with: .opacity)) }
        }
        .animation(.snappy(duration: 0.2), value: model.selection.isEmpty)
        .sheet(isPresented: $model.isChoosingLocation) { LocationSheet(model: model) }
        // Conversations may have moved or grown while the user was elsewhere.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await model.refresh() }
        }
    }
}

private extension SessionOrder {
    var label: String {
        switch self {
        case .size: "Largest first"
        case .recent: "Newest first"
        case .name: "By name"
        }
    }
}

private struct FilterBar: View {
    @Bindable var model: AppModel

    var body: some View {
        HStack(spacing: 12) {
            Picker("Show", selection: $model.filter) {
                ForEach(AppModel.Filter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            Spacer()
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search conversations", text: $model.search).textFieldStyle(.plain)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(.quaternary.opacity(0.6), in: .capsule)
            .frame(maxWidth: 260)
            Picker("Sort", selection: $model.order) {
                ForEach(SessionOrder.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .labelsHidden().fixedSize()
        }
        .padding(.horizontal, 24).padding(.bottom, 14)
    }
}

private struct SessionList: View {
    @Bindable var model: AppModel

    var body: some View {
        let sessions = model.visible
        ScrollView {
            LazyVStack(spacing: 10) {
                ForEach(sessions) { SessionRow(session: $0, model: model) }
            }
            .padding(.horizontal, 24).padding(.vertical, 16)
        }
        .overlay {
            if let error = model.scanError {
                ContentUnavailableView("Your conversations can’t be read", systemImage: "exclamationmark.triangle", description: Text(error))
            } else if model.sessions.isEmpty && model.isScanning {
                ProgressView("Finding your conversations…")
            } else if sessions.isEmpty {
                emptyState
            }
        }
    }

    @ViewBuilder private var emptyState: some View {
        if !model.search.isEmpty {
            ContentUnavailableView.search(text: model.search)
        } else if model.filter == .cloud {
            ContentUnavailableView("Nothing in the cloud yet", systemImage: "cloud",
                                   description: Text("Conversations you move to the cloud appear here, ready to bring back."))
        } else {
            ContentUnavailableView("No conversations on this Mac", systemImage: "bubble.left.and.bubble.right")
        }
    }
}

/// Appears only while something is ticked.
private struct SelectionBar: View {
    let model: AppModel

    var body: some View {
        let toArchive = model.selected.filter { model.can(.archive, $0) }
        let toRestore = model.selected.filter { model.can(.restore, $0) }
        HStack(spacing: 12) {
            Text("\(model.selection.count) selected").fontWeight(.semibold)
            Text(model.selected.reduce(Int64(0)) { $0 + $1.displaySize }, format: .byteCount(style: .file)).foregroundStyle(.secondary)
            Spacer()
            Button("Clear") { model.selection = [] }
            if !toRestore.isEmpty { Button("Bring Back \(toRestore.count)") { model.run(.restore, on: toRestore) } }
            if !toArchive.isEmpty {
                Button("Move \(toArchive.count) to Cloud") { model.run(.archive, on: toArchive) }.buttonStyle(.borderedProminent)
            }
        }
        .controlSize(.large).padding(.horizontal, 24).padding(.vertical, 12)
        .background(.bar).overlay(alignment: .top) { Divider() }
    }
}
