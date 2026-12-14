import ScreenMindStorage
import XCTest

final class ScreenMindStorageTests: XCTestCase {
    func testSQLiteVersionIsAvailable() {
        XCTAssertFalse(SQLiteStore.sqliteVersion.isEmpty)
        XCTAssertEqual(StoragePaths.databaseURL().lastPathComponent, "screenmind.sqlite")
    }
}
