import ScreenMindStorage
import Testing

@Suite("ScreenMindStorage Baseline")
struct ScreenMindStorageTests {
    @Test("System SQLite version is available and database filename matches spec")
    func sqliteVersionIsAvailable() {
        #expect(!SQLiteStore.sqliteVersion.isEmpty)
        #expect(StoragePaths.databaseURL().lastPathComponent == "screenmind.sqlite")
    }
}
