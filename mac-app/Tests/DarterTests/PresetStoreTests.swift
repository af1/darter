import XCTest
@testable import Darter

final class PresetStoreTests: XCTestCase {
    func testOnlyChangedExportsProduceUpdates() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        var store = PresetStore()
        XCTAssertNil(store.loadIfChanged(from: url))
        let data = Data("Other\tOne\nFavorites\tTwo\n".utf8)
        try data.write(to: url)
        XCTAssertEqual(store.loadIfChanged(from: url)?.map(\.name), ["Two", "One"])
        try data.write(to: url, options: .atomic)
        XCTAssertNil(store.loadIfChanged(from: url))
        // A refresh truncates before writing. An empty collection exports a newline.
        try Data().write(to: url)
        XCTAssertNil(store.loadIfChanged(from: url))
        try Data("Other\tOne\nFavorites\tTen\n".utf8).write(to: url)
        XCTAssertEqual(store.loadIfChanged(from: url)?.map(\.name), ["Ten", "One"])
        try Data("\n".utf8).write(to: url)
        XCTAssertEqual(store.loadIfChanged(from: url), [])
    }
}
