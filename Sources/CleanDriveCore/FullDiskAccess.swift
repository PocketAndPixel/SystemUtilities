import Darwin
import Foundation

public enum FullDiskAccess {
    /// macOS has no API for the Full Disk Access state. The Trash is behind it, so a refused
    /// open means that access is off. The attempt does not show a system prompt.
    public static func isMissing(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> Bool {
        let trashURL = homeDirectory.appendingPathComponent(".Trash", isDirectory: true)
        guard let directory = opendir(trashURL.path) else {
            return errno == EPERM || errno == EACCES
        }
        closedir(directory)
        return false
    }
}
