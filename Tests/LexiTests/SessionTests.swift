import Foundation
import Testing

@testable import Lexi

struct SessionTests {
  let planner = Conductor()
  let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

  @Test func firstSessionSurvivesRestart() async throws {
    let words = try Word.load()
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = Store(directory: folder)
    var state = try await store.load()
    state.session = await planner.plan(.daily, state: state, words: words, now: now)
    let original = try #require(state.session)
    #expect(original.queue.filter { $0.step == .meaning }.count == 10)
    #expect(original.queue.filter { $0.step == .gap }.count == 10)
    #expect(original.queue.suffix(4).map(\.step) == [.listen, .speak, .listen, .speak])
    #expect(Set(original.queue.prefix(10).map(\.word)).count == 10)
    var summary: Session?
    for prompt in original.queue {
      let word = try #require(words.first { $0.id == prompt.word })
      let outcome = try await planner.answer(
        state: state, prompt: prompt, word: word,
        grade: .good, response: word.id, seconds: 12, now: now)
      state = outcome.state
      state.revision += 1
      try await store.save(state, log: outcome.log)
      state = try await Store(directory: folder).load()
      try state.validate(validWords: Set(words.map(\.id)))
      summary = outcome.summary
    }
    #expect(summary?.recalled == 24)
    #expect(state.session == nil)
    #expect(state.cards.count == 10)
    #expect(state.days[Habits.key(now)]?.fresh == 10)
    #expect(state.due(at: now).isEmpty)
    #expect(state.due(at: now.addingTimeInterval(3 * 86400)).count == 10)
    #expect(state.newBudget(at: now) == 0)
    #expect(
      state.cards.values.allSatisfy { $0.active != nil && $0.passive != nil && $0.stage == 2 })
    let export = folder.appending(path: "copy.json")
    try await store.export(to: export)
    let restored = try await store.restore(from: export, validWords: Set(words.map(\.id)))
    #expect(restored.cards.count == 10)
    #expect(restored.days[Habits.key(now)]?.attempts == 24)
  }

  @Test func backlogAndLeeches() async throws {
    let words = try Word.load()
    var state = StudyState()
    for word in words.prefix(70) {
      var card = Card()
      card.active = FSRS.review(nil, .good, at: now.addingTimeInterval(-4 * 86400), target: 0.9)
      card.stage = 4
      state.cards[word.id] = card
    }
    state.cards[words[0].id]?.known = true
    state.cards[words[1].id]?.recentMisses = [true, true, false, true]
    let plan = await planner.plan(.daily, state: state, words: words, now: now)
    let session = try #require(plan)
    #expect(session.queue.allSatisfy { state.cards[$0.word] != nil && $0.word != words[0].id })
    let hard = await planner.plan(.difficult, state: state, words: words, now: now)
    #expect(hard?.queue.map(\.step) == [.gap])
    state.session = hard
    let prompt = try #require(hard?.queue.first)
    let outcome = try await planner.answer(
      state: state, prompt: prompt, word: words[1], grade: .again,
      response: "", seconds: 4, now: now)
    let retry = try #require(outcome.state.session?.queue.first)
    #expect(retry.retry)
    #expect(retry.example != prompt.example)
    let last = try await planner.answer(
      state: outcome.state, prompt: retry, word: words[1], grade: .again,
      response: "", seconds: 5, now: now)
    #expect(last.state.session == nil)
  }
}
extension SessionTests {
  @Test func independentTracksAndProduction() async throws {
    let words = try Word.load()
    let word = try #require(words.first { $0.id == "borrow" })
    var state = StudyState()
    var steps = Set<Step>()
    var date = now
    for day in 0...8 {
      state.session = await planner.plan(
        day == 0 ? .one(word.id) : .review, state: state, words: words, now: date)
      let session = try #require(state.session)
      for prompt in session.queue {
        steps.insert(prompt.step)
        let answer = try await planner.answer(
          state: state, prompt: prompt, word: word, grade: .good,
          response: word.id, seconds: 15, now: date)
        state = answer.state
      }
      #expect(state.due(at: date).isEmpty)
      let card = try #require(state.cards[word.id])
      date = try #require(card.nextDue)
      #expect(card.passive != nil && card.active != nil)
    }
    #expect(steps == Set(Step.allCases))
    #expect(state.cards[word.id]?.understood == true)
    #expect(state.cards[word.id]?.producedDays.count == 2)
  }
}
