import AppKit
import ArchiveCore
import SwiftUI

/// Picks the cloud drive and the exact folder inside it.
struct LocationSheet: View {
    let model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var folder: URL?
    @State private var problem: String?
    private let providers = CloudProvider.available()

    private var chosen: CloudProvider? { folder.flatMap(CloudProvider.containing) }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Where should conversations be saved?").font(.title.weight(.bold))
                Text("When you move a conversation off this Mac, a compressed copy goes here. You can bring it back at any time.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if providers.isEmpty {
                Label("Sign in to iCloud Drive or OneDrive on this Mac first, then reopen this window.", systemImage: "exclamationmark.circle")
            }
            HStack(spacing: 14) {
                ForEach(providers) { provider in
                    ProviderCard(provider: provider, isSelected: chosen == provider) {
                        problem = nil
                        if chosen != provider { folder = provider.defaultFolder }
                    }
                }
            }
            if let folder, let chosen { folderRow(folder, in: chosen) }
            if let problem {
                Label(problem, systemImage: "exclamationmark.circle.fill").foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            Label("Conversations can include photos, files and passwords you shared with Claude. They’ll be stored in this cloud account.",
                  systemImage: "lock.fill")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                if model.location != nil {
                    Text("Conversations you’ve already moved stay where they are.").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button(model.location == nil ? "Not Now" : "Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save Here") { save() }.keyboardShortcut(.defaultAction).disabled(folder == nil)
            }
            .controlSize(.large)
        }
        .padding(28).frame(width: 580)
        .onAppear { folder = model.location ?? providers.first?.defaultFolder }
    }

    private func folderRow(_ folder: URL, in provider: CloudProvider) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "folder.fill").font(.title2).foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text("Folder").font(.caption).foregroundStyle(.secondary)
                Text(provider.displayPath(of: folder)).fontWeight(.medium).lineLimit(2)
            }
            Spacer()
            Button("Choose Folder…") { chooseFolder(startingIn: provider) }
        }
        .padding(14).background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
    }

    private func chooseFolder(startingIn provider: CloudProvider) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = folder.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil } ?? provider.root
        panel.message = "Choose a folder in iCloud Drive or OneDrive, or make a new one."
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url?.resolvingSymlinksInPath() else { return }
        guard CloudProvider.containing(url) != nil else {
            problem = ArchiveError.notACloudFolder.localizedDescription
            return
        }
        problem = nil
        folder = url
    }

    private func save() {
        guard let folder else { return }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            problem = "That folder can’t be used: \(error.localizedDescription)"
            return
        }
        Task { await model.setLocation(folder) }
        dismiss()
    }
}

private struct ProviderCard: View {
    let provider: CloudProvider
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 10) {
                ProviderIcon(provider: provider, size: 52)
                Text(provider.name).font(.title3.weight(.semibold))
            }
            .frame(maxWidth: .infinity).padding(.vertical, 20)
            .background(isSelected ? Color.accentColor.opacity(0.12) : Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.separator), lineWidth: isSelected ? 2 : 1)
            }
            .overlay(alignment: .topTrailing) {
                if isSelected { Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint).padding(10) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
