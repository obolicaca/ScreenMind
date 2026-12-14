import Foundation
import ScreenMindCore
import SQLite3

public enum StoragePaths {
    public static func applicationSupportDirectory(
        fileManager: FileManager = .default
    ) -> URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent(AppConstants.appName, isDirectory: true)
    }

    public static func databaseURL(fileManager: FileManager = .default) -> URL {
        applicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("screenmind.sqlite")
    }
}

public struct SQLiteStore: Sendable {
    public let databaseURL: URL

    public init(databaseURL: URL = StoragePaths.databaseURL()) {
        self.databaseURL = databaseURL
    }

    public static var sqliteVersion: String {
        String(cString: sqlite3_libversion())
    }
}
