import ArchiveCore
import SwiftUI

/// How much space conversations take, and where they are saved.
struct HeaderView: View {
    let model: AppModel

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            SpaceCard(model: model)
            LocationCard(model: model)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 24).padding(.top, 16).padding(.bottom, 18)
    }
}

private struct SpaceCard: View {
    let model: AppModel

    var body: some View {
        let total = max(1, model.localSize + model.freedSize)
        VStack(alignment: .leading, spacing: 10) {
            Text("Your Claude conversations").font(.headline).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(model.localSize, format: .byteCount(style: .file))
                    .font(.system(size: 34, weight: .bold, design: .rounded)).contentTransition(.numericText())
                Text("on this Mac").font(.title3).foregroundStyle(.secondary)
            }
            GeometryReader { space in
                HStack(spacing: 2) {
                    Capsule().fill(Theme.mac).frame(width: max(6, space.size.width * Double(model.localSize) / Double(total)))
                    Capsule().fill(Theme.cloud)
                }
            }
            .frame(height: 8)
            HStack(spacing: 16) {
                Legend(color: Theme.mac, text: "\(model.sessions.count { $0.location == .local }) on this Mac")
                Legend(color: Theme.cloud, text: "\(model.sessions.count { $0.location == .cloud }) in the cloud, \(model.freedSize.formatted(.byteCount(style: .file))) freed")
            }
        }
        .animation(.smooth, value: model.localSize)
        .card()
    }
}

private struct Legend: View {
    let color: Color
    let text: String

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).font(.callout).foregroundStyle(.secondary)
        }
    }
}

private struct LocationCard: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Saving to").font(.headline).foregroundStyle(.secondary)
            if let location = model.location {
                let provider = CloudProvider.containing(location)
                HStack(spacing: 12) {
                    ProviderIcon(provider: provider, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(provider?.name ?? "Unavailable folder").font(.title3.weight(.semibold))
                        Text(folderPath(location, in: provider)).font(.callout).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle)
                    }
                }
                .help(provider?.displayPath(of: location) ?? location.path)
            } else {
                Text("Choose where your conversations go when you move them off this Mac.").foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button(model.location == nil ? "Choose a Place…" : "Change…") { model.isChoosingLocation = true }.controlSize(.large)
        }
        .card()
        .frame(width: 290)
    }

    /// The path without the drive's name, which is already shown above it.
    private func folderPath(_ folder: URL, in provider: CloudProvider?) -> String {
        guard let provider else { return folder.path }
        let path = provider.displayPath(of: folder)
        return path == provider.name ? "Top level" : String(path.dropFirst(provider.name.count + 3))
    }
}
