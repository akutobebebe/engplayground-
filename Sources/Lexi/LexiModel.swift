import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

enum Page: String, CaseIterable, Identifiable {
  case today = "Сьогодні"
  case review = "Повторення"
  case learn = "Навчання"
  case stats = "Статистика"
  case library = "Бібліотека"
  case settings = "Налаштування"

  var id: String { rawValue }
  var icon: String {
    switch self {
    case .today: "sun.max"
    case .review: "arrow.clockwise"
    case .learn: "square.stack.3d.up"
    case .library: "books.vertical"
    case .stats: "chart.bar"
    case .settings: "gearshape"
    }
  }
}

@MainActor @Observable
final class LexiModel {
  private let store: any StudyStorage
  private let conductor = Conductor()
  private var synthesizer: AVSpeechSynthesizer?
  var words = [Word]()
  var dictionary = [String: Word]()
  var state = StudyState()
  var page = Page.today
  var focus = false
  var busy = false
  var error: String?
  var summary: Session?
  var palette = false
  var now = Date()
  var ready = false
  var cardStart = Date()
  var upcoming: Session?
  var notice: String?
  var confirmRestore: URL?
  var prompt: Prompt? { state.session?.queue.first }
  var today: StudyDay { state.days[Habits.key(now)] ?? StudyDay() }
  var due: [String] { state.due(at: now) }
  var days: Set<String> { Set(state.days.keys) }
  var streak: Int { Habits.streak(days: days, now: now) }
  static let colors: [(String, Color)] = [
    ("indigo", .indigo), ("blue", .blue), ("teal", .teal), ("purple", .purple), ("pink", .pink),
  ]
  var accent: Color { Self.colors.first { $0.0 == state.settings.accent }?.1 ?? .indigo }

  init(store: any StudyStorage = Store()) {
    self.store = store
  }

  func load() async {
    guard !ready && !busy else { return }
    busy = true
    defer { busy = false }
    do {
      let content = try await Task.detached(priority: .userInitiated) { try Word.load() }.value
      let loaded = try await store.load()
      let index = Dictionary(uniqueKeysWithValues: content.map { ($0.id, $0) })
      try loaded.validate(validWords: Set(index.keys))
      words = content
      dictionary = index
      state = loaded
      await refresh()
      ready = true
    } catch { self.error = error.localizedDescription }
  }

  func refresh() async {
    now = Date()
    let revision = state.revision
    let next = await conductor.plan(.daily, state: state, words: words, now: now)
    if revision == state.revision { upcoming = next }
  }

  private func perform(_ work: @escaping @MainActor () async throws -> Void) {
    guard !busy else { return }
    busy = true
    Task {
      defer { busy = false }
      do { try await work() } catch { self.error = error.localizedDescription }
    }
  }

  private func persist(_ next: StudyState, log: ReviewLog? = nil) async throws {
    var copy = next
    copy.revision += 1
    try await store.save(copy, log: log)
    state = copy
    now = Date()
    if copy.session == nil { await refresh() } else { upcoming = copy.session }
  }

  func start(_ mode: Mode) {
    perform { [self] in
      if state.session == nil {
        guard let planned = await conductor.plan(mode, state: state, words: words, now: Date())
        else {
          notice = "У цій добірці всі завдання виконано."
          return
        }
        var next = state
        next.session = planned
        try await persist(next)
      }
      summary = nil
      cardStart = Date()
      focus = true
    }
  }

  func pause() {
    guard !busy else { return }
    stopAudio()
    focus = false
    page = .today
  }

  func finish() {
    guard let session = state.session else { return }
    perform { [self] in
      var next = state
      next.session = nil
      try await persist(next)
      stopAudio()
      summary = session
      focus = false
      page = .today
    }
  }

  func toggleKnown(_ word: Word) {
    guard state.session == nil else { return }
    perform { [self] in
      var next = state
      var card = next.cards[word.id] ?? Card()
      card.known.toggle()
      next.cards[word.id] = card.attempts == 0 && !card.known ? nil : card
      try await persist(next)
    }
  }

  func skip(known: Bool) {
    guard var session = state.session, let prompt else { return }
    perform { [self] in
      var next = state
      if known { next.cards[prompt.word, default: Card()].known = true }
      session.queue.removeAll { $0.word == prompt.word }
      next.session = session.queue.isEmpty ? nil : session
      try await persist(next)
      completeTurn(next.session == nil ? session : nil)
    }
  }

  func rate(_ grade: Grade, answer: String, prompt: Prompt, word: Word) {
    let now = Date()
    let elapsed = min(180, max(1, Int(now.timeIntervalSince(cardStart))))
    perform { [self] in
      let outcome = try await conductor.answer(
        state: state, prompt: prompt, word: word, grade: grade,
        response: answer, seconds: elapsed, now: now)
      try await persist(outcome.state, log: outcome.log)
      completeTurn(outcome.summary)
    }
  }

  private func completeTurn(_ finished: Session?) {
    stopAudio()
    cardStart = Date()
    if let finished {
      summary = finished
      focus = false
      page = .today
    }
  }

  func update(_ settings: Preferences) {
    perform { [self] in
      var next = state
      next.settings = settings
      try await persist(next)
    }
  }

  func speak(_ text: String) {
    if synthesizer == nil { synthesizer = AVSpeechSynthesizer() }
    stopAudio()
    let phrase = AVSpeechUtterance(string: text)
    phrase.voice =
      AVSpeechSynthesisVoice(language: state.settings.voice)
      ?? AVSpeechSynthesisVoice(language: "en-US")
    phrase.rate = 0.43
    synthesizer?.speak(phrase)
  }

  func stopAudio() { synthesizer?.stopSpeaking(at: .immediate) }

  func export() {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.json]
    panel.nameFieldStringValue = "Lexi-\(Habits.key(Date())).json"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    perform { [self] in
      try await store.export(to: url)
      notice = "Прогрес і журнал занять збережено у \(url.lastPathComponent)."
    }
  }

  func chooseArchive() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.json]
    panel.allowsMultipleSelection = false
    if panel.runModal() == .OK { confirmRestore = panel.url }
  }

  func restore(_ file: URL) {
    perform { [self] in
      state = try await store.restore(from: file, validWords: Set(dictionary.keys))
      await refresh()
      notice = "Прогрес відновлено. Попередні дані збережено в pre-import.json."
    }
  }
}
