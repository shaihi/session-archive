import AppKit
import ArchiveCore
import SwiftUI

struct SessionRow: View {
    let session: Session
    let model: AppModel
    @State private var isHovering = false

    private var isSelected: Bool { model.selection.contains(session.id) }

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            selectButton
            VStack(alignment: .leading, spacing: 5) {
                Text(session.title).font(.title3.weight(.semibold)).lineLimit(1)
                if !session.summary.firstPrompt.isEmpty {
                    Text(session.summary.firstPrompt).foregroundStyle(.secondary).lineLimit(2)
                }
                RowDetails(session: session, paths: model.paths).padding(.top, 2)
                if let failure = model.failures[session.id] {
                    Label(failure, systemImage: "exclamationmark.circle.fill").font(.callout).foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            RowAction(session: session, model: model).frame(width: 170, alignment: .trailing)
        }
        .padding(16)
        .background(isSelected ? AnyShapeStyle(Color.accentColor.opacity(0.12)) : AnyShapeStyle(Color(nsColor: .controlBackgroundColor)),
                    in: .rect(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.separator.opacity(isHovering ? 1 : 0.5)))
        }
        .onHover { isHovering = $0 }
        .contextMenu { RowMenu(session: session, model: model) }
    }

    private var selectButton: some View {
        Button {
            if isSelected { model.selection.remove(session.id) } else { model.selection.insert(session.id) }
        } label: {
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle").font(.title2)
                .foregroundStyle(isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.tertiary))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(model.phases[session.id] != nil || session.isRunning)
        .accessibilityLabel(isSelected ? "Deselect \(session.title)" : "Select \(session.title)")
    }
}

/// Where it is, when it was used, and the technical details in quieter type.
private struct RowDetails: View {
    let session: Session
    let paths: ArchivePaths

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 14) {
                Label {
                    Text(place).fontWeight(.medium)
                } icon: {
                    Image(systemName: session.location == .local ? "laptopcomputer" : "cloud.fill")
                        .foregroundStyle(session.location == .local ? Theme.mac : Theme.cloud)
                }
                Text("Last used \(session.lastUsed.formatted(.relative(presentation: .named)))").foregroundStyle(.secondary)
            }
            .font(.callout)
            HStack(spacing: 14) {
                DetailButton(text: session.sessionID, symbol: "number", help: "Copy the session ID") { Clipboard.copy(session.sessionID) }
                    .fixedSize()
                DetailButton(text: (file.path as NSString).abbreviatingWithTildeInPath, symbol: "folder", help: "Show in Finder: \(file.path)") {
                    NSWorkspace.shared.activateFileViewerSelecting([file])
                }
            }
        }
    }

    private var file: URL { session.file(in: paths) }
    private var place: String { session.location == .local ? "On this Mac" : "In \(session.cloudName ?? "the cloud")" }
}

private struct DetailButton: View {
    let text: String
    let symbol: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(text, systemImage: symbol).font(.caption).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
        }
        .buttonStyle(.plain).help(help)
    }
}

private struct RowAction: View {
    let session: Session
    let model: AppModel

    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            if let phase = model.phases[session.id] {
                progress(phase)
            } else {
                Text(session.displaySize, format: .byteCount(style: .file)).font(.title3.weight(.semibold)).monospacedDigit()
                if session.isRunning {
                    Label("In use now", systemImage: "circle.fill").font(.callout).foregroundStyle(.green)
                        .help("Close this conversation in Claude before moving it.")
                } else if session.location == .local {
                    Button("Move to Cloud", systemImage: "icloud.and.arrow.up") { model.run(.archive, on: [session]) }
                        .help("Saves a compressed copy in the cloud, checks it, then removes it from this Mac")
                } else {
                    Button("Bring Back", systemImage: "arrow.down.circle") { model.run(.restore, on: [session]) }
                        .buttonStyle(.borderedProminent)
                        .help("Downloads it and puts it back where Claude expects it")
                }
            }
        }
        .controlSize(.large)
    }

    private func progress(_ phase: Phase) -> some View {
        VStack(alignment: .trailing, spacing: 6) {
            HStack(spacing: 8) {
                // A spinner, because an empty bar looks like one that is stuck.
                if phase.fraction == nil { ProgressView().controlSize(.small) }
                Text(phase.status).font(.callout.weight(.medium)).monospacedDigit()
            }
            if let fraction = phase.fraction { ProgressView(value: fraction) }
            if case .uploading(nil) = phase, let drive = model.uploadsWithoutProgress {
                Text("\(drive) doesn’t say how far it is").font(.caption).foregroundStyle(.secondary)
            }
            Button("Cancel") { model.cancel(session.id) }.buttonStyle(.link).controlSize(.small)
        }
    }
}

private struct RowMenu: View {
    let session: Session
    let model: AppModel

    var body: some View {
        Button("Copy Session ID") { Clipboard.copy(session.sessionID) }
        if session.location == .local, let command = session.resumeCommand {
            Button("Copy Command to Resume in Terminal") { Clipboard.copy(command) }
        }
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([session.file(in: model.paths)]) }
    }
}

private enum Clipboard {
    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

extension Session {
    func file(in paths: ArchivePaths) -> URL {
        if location == .cloud, let manifest { return manifest.archiveURL }
        return paths.transcript(sessionID, in: projectFolder)
    }

    var resumeCommand: String? {
        summary.workingDirectory.map { "cd '\($0.replacingOccurrences(of: "'", with: "'\\''"))' && claude --resume \(sessionID)" }
    }
}
