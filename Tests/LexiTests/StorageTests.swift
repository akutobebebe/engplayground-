import Foundation
import Testing

@testable import Lexi

struct StorageTests {
  @Test func atomicSaveAndRetry() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = Store(directory: folder)
    var state = try await store.load()
    #expect(state.revision == 0)
    let now = Date()
    let log = ReviewLog(
      id: UUID(), word: "borrow", time: now, session: UUID(), step: 1,
      seconds: 3, grade: .good, answer: "borrow", before: nil,
      after: Memory(
        stability: 1, difficulty: 5, reviewed: now,
        due: now.addingTimeInterval(86400)))
    state.revision = 1
    try await store.save(state, log: log)
    try await store.save(state, log: log)
    state.revision = 2
    await #expect(throws: (any Error).self) { try await store.save(state, log: log) }
    let reopened = Store(directory: folder)
    let recovered = try await reopened.load()
    #expect(recovered.revision == 1)
    let file = folder.appendingPathComponent("progress.json")
    try await reopened.export(to: file)
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
    #expect((json?["reviews"] as? [Any])?.count == 1)
    await #expect(throws: (any Error).self) {
      try await reopened.restore(from: file, validWords: [])
    }
  }

  @Test func restoreAndRollback() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = Store(directory: folder)
    let file = folder.appendingPathComponent("progress.json")
    try await store.export(to: file)
    var state = try await store.load()
    state.revision = 1
    try await store.save(state, log: nil)
    let restored = try await store.restore(from: file, validWords: [])
    #expect(restored.revision == 2)
    await #expect(throws: (any Error).self) { try await store.save(state, log: nil) }
    try Data("{".utf8).write(to: file)
    await #expect(throws: (any Error).self) { try await store.restore(from: file, validWords: []) }
    let current = try await store.load()
    #expect(current.revision == 2)
    let previous = try await store.restore(
      from: folder.appendingPathComponent("pre-import.json"),
      validWords: [])
    #expect(previous.revision == 3)
  }
}
