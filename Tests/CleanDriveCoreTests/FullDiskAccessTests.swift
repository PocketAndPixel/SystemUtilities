import CleanDriveCore
import XCTest

final class FullDiskAccessTests: XCTestCase {
    private var homeURL: URL!
    private var trashURL: URL!

    override func setUpWithError() throws {
        homeURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        trashURL = homeURL.appendingPathComponent(".Trash", isDirectory: true)
        try FileManager.default.createDirectory(at: trashURL, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: trashURL.path) {
            try setTrashPermissions(0o700)
        }
        try FileManager.default.removeItem(at: homeURL)
    }

    func testAccessIsNotMissingWhenTrashOpens() {
        XCTAssertFalse(FullDiskAccess.isMissing(homeDirectory: homeURL))
    }

    func testAccessIsMissingWhenTrashIsRefused() throws {
        try setTrashPermissions(0o000)

        XCTAssertTrue(FullDiskAccess.isMissing(homeDirectory: homeURL))
    }

    func testAccessIsNotMissingWhenTrashDoesNotExist() throws {
        try FileManager.default.removeItem(at: trashURL)

        XCTAssertFalse(FullDiskAccess.isMissing(homeDirectory: homeURL))
    }

    private func setTrashPermissions(_ permissions: Int) throws {
        try FileManager.default.setAttributes(
            [.posixPermissions: permissions],
            ofItemAtPath: trashURL.path
        )
    }
}
