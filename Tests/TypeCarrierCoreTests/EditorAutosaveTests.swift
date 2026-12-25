import XCTest
@testable import TypeCarrierCore

final class EditorAutosaveTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    func testSavedTextComesBackOnNextLaunch() throws {
        let url = try temporaryDirectory().appendingPathComponent("editor.txt")
        XCTAssertEqual(EditorAutosaveStore(fileURL: url).savedText, "")

        try EditorAutosaveStore(fileURL: url).save("半句话\n第二行")

        XCTAssertEqual(EditorAutosaveStore(fileURL: url).savedText, "半句话\n第二行")
    }

    func testEmptyTextRemovesTheFile() throws {
        let url = try temporaryDirectory().appendingPathComponent("editor.txt")
        let store = EditorAutosaveStore(fileURL: url)
        try store.save("已发送")

        try store.save("")

        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertEqual(EditorAutosaveStore(fileURL: url).savedText, "")
    }

    func testUnchangedTextIsNotWrittenAgain() throws {
        let url = try temporaryDirectory().appendingPathComponent("editor.txt")
        var writes = 0
        let store = EditorAutosaveStore(fileURL: url) { data, url in
            writes += 1
            try data.write(to: url, options: .atomic)
        }

        XCTAssertTrue(try store.save("abc"))
        XCTAssertFalse(try store.save("abc"))
        XCTAssertFalse(try EditorAutosaveStore(fileURL: url).save("abc"))
        XCTAssertEqual(writes, 1)
    }

    func testFailedWriteIsRetriedOnNextSave() throws {
        let url = try temporaryDirectory().appendingPathComponent("editor.txt")
        var fails = true
        let store = EditorAutosaveStore(fileURL: url) { data, url in
            if fails { throw TestError.writeFailed }
            try data.write(to: url, options: .atomic)
        }

        XCTAssertThrowsError(try store.save("abc"))
        fails = false

        XCTAssertTrue(try store.save("abc"))
        XCTAssertEqual(EditorAutosaveStore(fileURL: url).savedText, "abc")
    }

    func testSaveIsDueAfterTheTextStopsChanging() {
        var schedule = EditorAutosaveSchedule(idle: .seconds(3), maxInterval: .seconds(30))

        XCTAssertEqual(schedule.saveDeadline(afterChangeTo: "a", at: start), start.addingTimeInterval(3))
        XCTAssertEqual(
            schedule.saveDeadline(afterChangeTo: "ab", at: start.addingTimeInterval(2)),
            start.addingTimeInterval(5)
        )
    }

    func testTextThatKeepsChangingIsSavedAtTheLongestInterval() {
        var schedule = EditorAutosaveSchedule(idle: .seconds(3), maxInterval: .seconds(30))
        _ = schedule.saveDeadline(afterChangeTo: "a", at: start)

        XCTAssertEqual(
            schedule.saveDeadline(afterChangeTo: "ab", at: start.addingTimeInterval(29)),
            start.addingTimeInterval(30)
        )

        schedule.didSave()
        XCTAssertEqual(
            schedule.saveDeadline(afterChangeTo: "abc", at: start.addingTimeInterval(31)),
            start.addingTimeInterval(34)
        )
    }

    func testEmptiedEditorIsSavedAtOnce() {
        var schedule = EditorAutosaveSchedule(idle: .seconds(3), maxInterval: .seconds(30))
        _ = schedule.saveDeadline(afterChangeTo: "a", at: start)

        XCTAssertEqual(schedule.saveDeadline(afterChangeTo: "", at: start.addingTimeInterval(1)), start.addingTimeInterval(1))
    }

    func testDefaultTimingMatchesTheSharedConfig() {
        var schedule = EditorAutosaveSchedule()
        XCTAssertEqual(schedule.saveDeadline(afterChangeTo: "a", at: start), start.addingTimeInterval(3))
        XCTAssertEqual(
            schedule.saveDeadline(afterChangeTo: "ab", at: start.addingTimeInterval(28)),
            start.addingTimeInterval(30)
        )
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private enum TestError: Error {
        case writeFailed
    }
}
