import Foundation

enum Habits {
  // Persist Gregorian keys even with a non-Gregorian system calendar.
  private static func civil(_ calendar: Calendar) -> Calendar {
    var result = Calendar(identifier: .gregorian)
    result.timeZone = calendar.timeZone
    return result
  }

  static func key(_ date: Date, calendar: Calendar = .current) -> String {
    let parts = civil(calendar).dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
  }

  static func streak(days: Set<String>, now: Date = .now, calendar: Calendar = .current) -> Int {
    history(days, now, calendar).count
  }

  static func frozenDays(days: Set<String>, now: Date = .now, calendar: Calendar = .current) -> Set<
    String
  > {
    history(days, now, calendar).frozen
  }

  // One automatic freeze per local month. A protected day preserves the
  // count without incrementing it. Today remains open until local midnight.
  private static func history(_ days: Set<String>, _ now: Date, _ calendar: Calendar)
    -> (count: Int, frozen: Set<String>)
  {
    let cal = civil(calendar)
    let today = cal.startOfDay(for: now)
    var last: Date?
    var count = 0
    var frozen = Set<String>()
    var used = Set<String>()

    func advance(to next: Date) {
      guard let last else { return }
      let gap = cal.dateComponents([.day], from: last, to: next).day
      guard gap != 1 else { return }
      if let missed = cal.date(byAdding: .day, value: 1, to: last) {
        let stamp = key(missed, calendar: cal)
        if used.insert(String(stamp.prefix(7))).inserted {
          frozen.insert(stamp)
          if gap == 2 { return }
        }
      }
      count = 0
    }

    for stamp in days.sorted() {
      let fields = stamp.split(separator: "-").compactMap { Int($0) }
      guard fields.count == 3,
        let date = cal.date(
          from: DateComponents(year: fields[0], month: fields[1], day: fields[2])),
        date <= today, key(date, calendar: cal) == stamp
      else { continue }
      advance(to: date)
      count += 1
      last = date
    }
    if last != today { advance(to: today) }
    return (count, frozen)
  }
}

// Elo on frequency rank. Estimate is the rank with 50% predicted recognition,
// a rough vocabulary proxy assuming less frequent words are harder.
// A 1,000-rank advantage implies 10:1 odds. Fixed K keeps adapting over time.
struct LevelEstimate: Codable, Sendable {
  private var rating = 1000.0
  var estimate: Int { Int(rating.rounded()) }

  init() {}

  mutating func observe(rank: Int, correct: Bool) {
    guard rank > 0 else { return }
    let expected = 1 / (1 + pow(10.0, (Double(rank) - rating) / 1000))
    rating = max(1, rating + 200 * ((correct ? 1.0 : 0.0) - expected))
  }
}
