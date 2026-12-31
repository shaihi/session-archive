import Foundation
import Testing
@testable import ArchiveCore

@Suite struct CloudProviderTests {
    private let library = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library")

    @Test func recognisesDrivesByFolder() {
        let personal = CloudProvider.oneDrive(folder: "OneDrive-Personal")
        #expect(CloudProvider.containing(library.appending(path: "CloudStorage/OneDrive-Personal/A/B")) == personal)
        #expect(CloudProvider.containing(library.appending(path: "Mobile Documents/com~apple~CloudDocs/A")) == .iCloud)
        #expect(CloudProvider.containing(library.appending(path: "CloudStorage/GoogleDrive-x/A")) == nil)
        #expect(CloudProvider.containing(library.appending(path: "CloudStorage")) == nil)
        #expect(CloudProvider.containing(URL(filePath: "/tmp")) == nil)
        #expect(personal.name == "OneDrive")
        #expect(CloudProvider.oneDrive(folder: "OneDrive-Contoso").name == "OneDrive (Contoso)")
        #expect(personal.displayPath(of: personal.root.appending(path: "A/B")) == "OneDrive › A › B")
    }

    @Test func refusesFoldersThatDoNotSync() {
        #expect(throws: ArchiveError.notACloudFolder) { try SystemCloudDrive().checkAvailable(URL(filePath: "/tmp")) }
    }
}
