import Foundation
import Testing

@testable import Lexi

struct LearningTests {
  private let epoch = Date(timeIntervalSince1970: 0)

  @Test func initialReviews() {
    for (grade, stability, delay) in [
      (Grade.again, 0.212, 600.0), (.hard, 1.2931, 86400.0),
      (.good, 2.3065, 172800.0), (.easy, 8.2956, 691200.0),
    ] {
      let result = FSRS.review(nil, grade, at: epoch, target: 0.9)
      #expect(result.stability == stability)
      #expect(result.due == epoch.addingTimeInterval(delay))
      #expect((1...10).contains(result.difficulty))
    }
  }

  @Test func fourDayReference() {
    // At elapsed time S the FSRS-6 curve yields R = 0.9 exactly.
    // Constants evaluated independently using S=4, D=5 and loss=0.1.
    let due = epoch.addingTimeInterval(4 * 86400)
    let card = Memory(stability: 4, difficulty: 5, reviewed: epoch, due: due)
    #expect(abs(card.recall(at: due) - 0.9) < 1e-12)
    #expect(card.recall(at: epoch.addingTimeInterval(-1)) == 1)
    for (grade, stability, difficulty) in [
      (Grade.again, 0.834708502164, 8.341762369297),
      (.hard, 10.172629906054, 6.665995369297),
      (.good, 14.263767718746, 4.990228369297),
      (.easy, 23.223010560440, 3.314461369297),
    ] {
      let result = FSRS.review(card, grade, at: due, target: 0.9)
      #expect(abs(result.stability - stability) < 1e-9)
      #expect(abs(result.difficulty - difficulty) < 1e-9)
      #expect(result.reviewed == due)
    }
    let strict = FSRS.review(card, .good, at: due, target: 0.95)
    #expect(strict.due < due.addingTimeInterval(14 * 86400))
  }

  @Test func shortTermBoundary() {
    let card = Memory(stability: 4, difficulty: 5, reviewed: epoch, due: epoch)
    let early = epoch.addingTimeInterval(86399)
    let lapse = FSRS.review(card, .again, at: early, target: 0.9)
    #expect(abs(lapse.stability - 1.296349441221) < 1e-9)
    #expect(lapse.due == early.addingTimeInterval(600))
    #expect(FSRS.review(card, .good, at: early, target: 0.9).stability == 4)
    #expect(
      FSRS.review(card, .good, at: epoch.addingTimeInterval(86400), target: 0.9).stability > 4)
  }

  @Test func calendarBoundaries() throws {
    var cal = Calendar(identifier: .buddhist)
    cal.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    #expect(Habits.key(epoch, calendar: cal) == "1969-12-31")
    let now = try #require(ISO8601DateFormatter().date(from: "2024-03-11T04:05:00Z"))
    let days: Set<String> = ["2024-03-09", "2024-03-11", "2024-03-12", "bad", "2024-02-31"]
    #expect(Habits.streak(days: days, now: now, calendar: cal) == 2)
    #expect(Habits.frozenDays(days: days, now: now, calendar: cal) == ["2024-03-10"])
    #expect(Habits.streak(days: [], now: now, calendar: cal) == 0)
  }

  @Test func monthlyProtection() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(secondsFromGMT: 0))
    let now = try #require(cal.date(from: DateComponents(year: 2024, month: 3, day: 3)))
    let days: Set<String> = ["2024-02-28", "2024-03-01"]
    #expect(Habits.streak(days: days, now: now, calendar: cal) == 2)
    #expect(Habits.frozenDays(days: days, now: now, calendar: cal) == ["2024-02-29", "2024-03-02"])
    let later = now.addingTimeInterval(2 * 86400)
    #expect(Habits.streak(days: days, now: later, calendar: cal) == 0)
    let resumed = days.union(["2024-03-03", "2024-03-05"])
    #expect(Habits.streak(days: resumed, now: later, calendar: cal) == 1)
  }

  @Test func adaptiveRank() throws {
    var level = LevelEstimate()
    level.observe(rank: 0, correct: false)
    #expect(level.estimate == 1000)
    level.observe(rank: 1000, correct: true)
    #expect(level.estimate == 1100)
    var restored = try JSONDecoder().decode(LevelEstimate.self, from: JSONEncoder().encode(level))
    restored.observe(rank: 1100, correct: false)
    #expect(restored.estimate == 1000)
    for _ in 0..<100 { restored.observe(rank: 1, correct: false) }
    #expect(restored.estimate == 1)
  }
}
