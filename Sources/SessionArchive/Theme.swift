import ArchiveCore
import SwiftUI

enum Theme {
    static let mac = Color.indigo
    static let cloud = Color.cyan
}

extension View {
    func card() -> some View {
        padding(18)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.separator.opacity(0.6)) }
    }
}

struct ProviderIcon: View {
    let provider: CloudProvider?
    let size: CGFloat

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.46, weight: .semibold)).foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(tint.gradient, in: .rect(cornerRadius: size * 0.26))
            .accessibilityHidden(true)
    }

    private var symbol: String {
        switch provider {
        case .iCloud: "icloud.fill"
        case .oneDrive: "cloud.fill"
        case nil: "questionmark.folder.fill"
        }
    }

    private var tint: Color {
        switch provider {
        case .iCloud: .cyan
        case .oneDrive: .blue
        case nil: .gray
        }
    }
}
