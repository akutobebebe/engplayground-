import Foundation
import SQLite3

protocol StudyStorage: Actor {
  func load() throws -> StudyState
  func save(_ state: StudyState, log: ReviewLog?) throws
  func export(to url: URL) throws
  func restore(from url: URL, validWords: Set<String>) throws -> StudyState
}

private enum StorageFailure: LocalizedError {
  case database, version, conflict, invalid, files

  var errorDescription: String? {
    switch self {
    case .database: "Не вдалося прочитати або записати базу Lexi. Перевірте вільне місце на диску."
    case .version: "Ця версія Lexi не підтримує формат даних."
    case .conflict: "Прогрес уже змінився. Відкрийте Lexi знову."
    case .invalid: "Дані пошкоджені або несумісні зі словником Lexi."
    case .files: "Не вдалося відкрити файл або створити копію. Перевірте доступ до папки."
    }
  }
}

private struct Archive: Codable {
  var version = 1
  var state: StudyState
  var reviews: [ReviewLog]
}

// A connection lives only for the duration of one synchronous transaction.
private final class Database {
  let handle: OpaquePointer
  let encoder = JSONEncoder()

  init(_ file: URL) throws {
    var pointer: OpaquePointer?
    guard sqlite3_open(file.path, &pointer) == SQLITE_OK, let pointer else {
      sqlite3_close(pointer)
      throw StorageFailure.database
    }
    handle = pointer
    sqlite3_busy_timeout(handle, 3000)
    encoder.outputFormatting = .sortedKeys
  }

  deinit { sqlite3_close(handle) }

  func execute(_ sql: String) throws {
    guard sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else {
      throw StorageFailure.database
    }
  }

  func query(_ sql: String, values: [Data] = []) throws -> [Data] {
    var statement: OpaquePointer?
    guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else {
      throw StorageFailure.database
    }
    defer { sqlite3_finalize(statement) }
    for (offset, data) in values.enumerated() {
      let result = data.withUnsafeBytes { buffer in
        sqlite3_bind_blob64(
          statement, Int32(offset + 1), buffer.baseAddress,
          UInt64(buffer.count), unsafeBitCast(-1, to: sqlite3_destructor_type.self))
      }
      guard result == SQLITE_OK else { throw StorageFailure.database }
    }
    var rows = [Data]()
    while true {
      switch sqlite3_step(statement) {
      case SQLITE_DONE: return rows
      case SQLITE_ROW:
        guard let bytes = sqlite3_column_blob(statement, 0) else { throw StorageFailure.invalid }
        rows.append(Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, 0))))
      case SQLITE_CONSTRAINT: throw StorageFailure.conflict
      default: throw StorageFailure.database
      }
    }
  }

  func prepare() throws {
    switch try query("PRAGMA user_version").first {
    case Data("0".utf8):
      try execute(
        """
        CREATE TABLE progress(id INTEGER PRIMARY KEY CHECK(id=1), payload BLOB NOT NULL);
        CREATE TABLE reviews(id BLOB NOT NULL UNIQUE, payload BLOB NOT NULL);
        PRAGMA user_version=1;
        """)
      try write(StudyState())
    case Data("1".utf8): break
    default: throw StorageFailure.version
    }
  }

  func read() throws -> StudyState {
    guard let data = try query("SELECT payload FROM progress WHERE id=1").first else {
      throw StorageFailure.invalid
    }
    return try JSONDecoder().decode(StudyState.self, from: data)
  }

  func write(_ state: StudyState) throws {
    _ = try query("INSERT OR REPLACE INTO progress VALUES(1,?)", values: [encoder.encode(state)])
  }

  func append(_ review: ReviewLog) throws {
    _ = try query(
      "INSERT INTO reviews VALUES(?,?)",
      values: [encoder.encode(review.id), encoder.encode(review)])
  }

  func archive() throws -> Archive {
    let reviews = try query("SELECT payload FROM reviews ORDER BY rowid").map {
      try JSONDecoder().decode(ReviewLog.self, from: $0)
    }
    return try Archive(state: read(), reviews: reviews)
  }
}

actor Store: StudyStorage {
  private let directory: URL
  private var database: URL { directory.appendingPathComponent("Lexi.sqlite") }

  init(directory: URL? = nil) {
    self.directory = directory ?? URL.applicationSupportDirectory.appendingPathComponent("Lexi")
  }

  private func transaction<T>(_ body: (Database) throws -> T) throws -> T {
    do {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      let db = try Database(database)
      try db.execute("PRAGMA synchronous=FULL; BEGIN IMMEDIATE")
      do {
        try db.prepare()
        let result = try body(db)
        try db.execute("COMMIT")
        return result
      } catch {
        try? db.execute("ROLLBACK")
        throw error
      }
    } catch let failure as StorageFailure { throw failure } catch is DecodingError {
      throw StorageFailure.invalid
    } catch is EncodingError { throw StorageFailure.invalid } catch { throw StorageFailure.files }
  }

  func load() throws -> StudyState {
    try transaction { try $0.read() }
  }

  func save(_ state: StudyState, log: ReviewLog?) throws {
    try transaction { db in
      let current = try db.read()
      if state.revision == current.revision {
        guard try db.encoder.encode(current) == db.encoder.encode(state) else {
          throw StorageFailure.conflict
        }
        if let log {
          let match = try db.query(
            "SELECT payload FROM reviews WHERE id=?",
            values: [db.encoder.encode(log.id)])
          guard try match.first == db.encoder.encode(log) else { throw StorageFailure.conflict }
        }
        return
      }
      guard current.revision < Int.max, state.revision == current.revision + 1 else {
        throw StorageFailure.conflict
      }
      if let log { try db.append(log) }
      try db.write(state)
      try dailyBackup(db)
    }
  }

  private func dailyBackup(_ db: Database) throws {
    let manager = FileManager.default
    let folder = directory.appendingPathComponent("Backups")
    try manager.createDirectory(at: folder, withIntermediateDirectories: true)
    let day = Date.now.ISO8601Format().prefix(10)
    let destination = folder.appendingPathComponent("daily-\(day).json")
    guard !manager.fileExists(atPath: destination.path) else { return }
    try db.encoder.encode(db.archive()).write(to: destination, options: .atomic)
    let copies = try manager.contentsOfDirectory(atPath: folder.path)
      .filter { $0.hasPrefix("daily-") && $0.hasSuffix(".json") }.sorted()
    for name in copies.dropLast(7) {
      try manager.removeItem(at: folder.appendingPathComponent(name))
    }
  }

  func export(to url: URL) throws {
    try transaction { db in
      guard url.pathExtension.lowercased() == "json" else { throw StorageFailure.files }
      try db.encoder.encode(db.archive()).write(to: url, options: .atomic)
    }
  }

  func restore(from url: URL, validWords: Set<String>) throws -> StudyState {
    try transaction { db in
      var archive = try JSONDecoder().decode(Archive.self, from: Data(contentsOf: url))
      guard archive.version == 1 else { throw StorageFailure.version }
      guard archive.state.revision >= 0,
        Set(archive.reviews.map(\.id)).count == archive.reviews.count
      else {
        throw StorageFailure.invalid
      }
      for review in archive.reviews {
        guard validWords.contains(review.word), review.seconds >= 0, review.step >= 0 else {
          throw StorageFailure.invalid
        }
        for memory in [review.before, review.after].compactMap({ $0 }) {
          guard memory.stability > 0, (1...10).contains(memory.difficulty),
            memory.due >= memory.reviewed
          else { throw StorageFailure.invalid }
        }
      }
      do { try archive.state.validate(validWords: validWords) } catch {
        throw StorageFailure.invalid
      }
      let before = try db.archive()
      guard before.state.revision < Int.max else { throw StorageFailure.conflict }
      try db.encoder.encode(before).write(
        to: directory.appendingPathComponent("pre-import.json"),
        options: .atomic)
      archive.state.revision = before.state.revision + 1
      try db.execute("DELETE FROM reviews")
      for review in archive.reviews { try db.append(review) }
      try db.write(archive.state)
      return archive.state
    }
  }
}
