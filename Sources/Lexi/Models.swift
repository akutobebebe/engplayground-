import Foundation

enum StudyError: LocalizedError {
  case content, backup
  var errorDescription: String? {
    switch self {
    case .content: "Словник пошкоджено. Перевстанови застосунок зі збереженням даних."
    case .backup: "Дані не відповідають формату цієї версії Lexi."
    }
  }
}

struct Word: Sendable, Identifiable, Hashable {
  let id: String
  let uk: String
  let topic: String
  let level: String
  let rank: Int
  let chunk: String
  let examples: [String]

  var icon: String {
    switch topic {
    case "Дім": "house.fill"
    case "Їжа": "fork.knife"
    case "Люди": "person.2.fill"
    case "Подорожі": "airplane"
    case "Робота": "briefcase.fill"
    case "Технології": "desktopcomputer"
    case "Здоров’я": "heart.fill"
    case "Час": "clock.fill"
    case "Природа": "leaf.fill"
    case "Почуття": "face.smiling"
    case "Щодня": "sun.max.fill"
    case "Світ": "globe.europe.africa.fill"
    case "Опис": "pencil.and.outline"
    default: "text.book.closed.fill"
    }
  }

  // Keyword cues and contrasts are shown only after retrieval.
  var hint: String? {
    switch id {
    case "borrow": "Borrow from — беру в когось. Can I borrow your bike?"
    case "lend": "Lend to — даю комусь. I can lend it to you."
    case "magazine": "Журнал на полиці магазину. Сам магазин — shop."
    case "actual": "Йдеться про справжній стан справ. Актуальний — relevant."
    case "accurate": "Точний, як годинник. Для охайності вживай neat."
    case "fabric": "Тканина. Фабрика, де її виробляють, — factory."
    case "intelligent": "Про розум і кмітливість. Вихований — well-mannered."
    case "quiet": "Quiet — тихо. Quite — досить."
    case "quite": "Quite good — досить добре. Quiet — тихий."
    case "read": "Read → reread (перечитати) → readable (легкий для читання)."
    case "write": "Write → rewrite (переписати) → writer (письменник)."
    case "happy": "Happy → unhappy. Префікс un- змінює значення на протилежне."
    case "decide": "Decide → decision. Усталений вираз — make a decision."
    default: nil
    }
  }

  static func load() throws -> [Word] {
    guard let url = Bundle.lexiResources.url(forResource: "Words", withExtension: "tsv") else {
      throw StudyError.content
    }
    let text = try String(contentsOf: url, encoding: .utf8)
    let items = try text.split(whereSeparator: \.isNewline).map { line -> Word in
      let cols = line.components(separatedBy: "\t")
      guard cols.count == 8, let rank = Int(cols[4]), !cols.contains("") else {
        throw StudyError.content
      }
      return Word(
        id: cols[0], uk: cols[1], topic: cols[2], level: cols[3],
        rank: rank, chunk: cols[5], examples: Array(cols[6...7]))
    }
    guard items.count >= 1000, Set(items.map(\.id)).count == items.count else {
      throw StudyError.content
    }
    return items
  }

  func cloze(_ text: String) -> String {
    let pattern = "\\b" + NSRegularExpression.escapedPattern(for: id) + "\\b"
    return text.replacingOccurrences(
      of: pattern, with: "____", options: [.regularExpression, .caseInsensitive])
  }
}

enum Step: Int, Codable, CaseIterable, Sendable {
  case meaning, gap, type, listen, speak, sentence

  var title: String {
    switch self {
    case .meaning: "Значення"
    case .gap: "Пропуск"
    case .type: "З пам’яті"
    case .listen: "На слух"
    case .speak: "Вголос"
    case .sentence: "Власне речення"
    }
  }

  var instruction: String {
    switch self {
    case .meaning: "Що означає виділене слово українською?"
    case .gap: "Впиши пропущене англійське слово."
    case .type: "Згадай слово англійською та впиши його."
    case .listen: "Послухай фразу та впиши пропущене слово."
    case .speak: "Вимов фразу англійською, заповнивши пропуск."
    case .sentence: "Склади власне англійське речення з цим словом."
    }
  }

  var passive: Bool { self == .meaning || self == .listen }
}

struct Card: Codable, Sendable {
  var passive: Memory?
  var active: Memory?
  var stage: Int = 0
  var attempts = 0
  var known = false
  var recentMisses: [Bool] = []
  var understood = false
  var producedDays = [String]()
  var difficult: Bool { recentMisses.filter { $0 }.count >= 3 }
  var nextDue: Date? { [passive?.due, active?.due].compactMap { $0 }.min() }

  func dueStep(at now: Date) -> Step {
    if passive != nil && active == nil { return .gap }
    if let passive, passive.due <= now, passive.due <= (active?.due ?? .distantFuture) {
      return stage >= 2 ? .listen : .meaning
    }
    return productionStep
  }

  var productionStep: Step {
    if difficult { return .gap }
    if stage == Step.listen.rawValue { return .type }
    return Step(rawValue: stage) ?? .gap
  }
}

struct Prompt: Codable, Sendable, Identifiable {
  let id: UUID
  let word: String
  let step: Step
  let example: Int
  var retry: Bool
  var warmup: Bool

  init(_ word: String, _ step: Step, _ example: Int = 0, retry: Bool = false, warmup: Bool = false)
  {
    self.id = UUID()
    self.word = word
    self.step = step
    self.example = example
    self.retry = retry
    self.warmup = warmup
  }
}

struct Session: Codable, Identifiable, Sendable {
  var id = UUID()
  var name: String
  var queue: [Prompt]
  var done = 0
  var recalled = 0
  var seconds = 0
  var fresh = 0
}

struct ReviewLog: Codable, Sendable {
  let id: UUID
  let word: String
  let time: Date
  let session: UUID
  let step: Int
  let seconds: Int
  let grade: Grade
  let answer: String
  let before: Memory?
  let after: Memory
}

struct Preferences: Codable, Sendable, Equatable {
  var target = 0.90
  var minutes = 18
  var accent = "indigo"
  var voice = "en-US"
  var autoAudio = false
  var dailyLimit = 10
}

struct StudyDay: Codable, Sendable {
  var attempts = 0
  var recalled = 0
  var seconds = 0
  var fresh = 0
  var reviews = 0
  var correctReviews = 0
}

struct StudyState: Codable, Sendable {
  var revision = 0
  var settings = Preferences()
  var cards: [String: Card] = [:]
  var days: [String: StudyDay] = [:]
  var session: Session?
  var level = LevelEstimate()

  func validate(validWords: Set<String>) throws {
    guard (0.80...0.97).contains(settings.target), (5...45).contains(settings.minutes),
      (1...30).contains(settings.dailyLimit), ["en-US", "en-GB"].contains(settings.voice),
      revision >= 0, revision < Int.max,
      Set(cards.keys).isSubset(of: validWords),
      days.values.allSatisfy({ day in
        [day.attempts, day.seconds, day.recalled, day.fresh, day.reviews, day.correctReviews]
          .allSatisfy { (0...10_000_000).contains($0) }
      })
    else { throw StudyError.backup }
    for card in cards.values {
      guard (0...5).contains(card.stage), (0..<Int.max).contains(card.attempts),
        [card.active, card.passive].compactMap({ $0 }).allSatisfy({
          $0.stability > 0 && (1...10).contains($0.difficulty) && $0.due >= $0.reviewed
        })
      else { throw StudyError.backup }
    }
    if let session {
      guard (0...100000).contains(session.done), (0...100000).contains(session.recalled),
        (0...100000).contains(session.fresh), (0...10_000_000).contains(session.seconds),
        !session.queue.isEmpty, session.queue.count < 10000,
        Set(session.queue.map(\.id)).count == session.queue.count,
        session.queue.allSatisfy({ validWords.contains($0.word) && (0..<2).contains($0.example) })
      else { throw StudyError.backup }
    }
  }
}
extension Bundle {
  static var lexiResources: Bundle {
    Bundle.main.url(forResource: "Lexi_Lexi", withExtension: "bundle").flatMap(Bundle.init(url:))
      ?? .module
  }
}
