import Foundation

enum Grade: Int, Codable, CaseIterable, Sendable {
  case again = 1
  case hard, good, easy

  var label: String {
    switch self {
    case .again: "Ще раз"
    case .hard: "Важко"
    case .good: "Добре"
    case .easy: "Легко"
    }
  }
}

struct Memory: Codable, Equatable, Sendable {
  var stability: Double
  var difficulty: Double
  var reviewed: Date
  var due: Date

  func recall(at date: Date) -> Double {
    let days = max(0, date.timeIntervalSince(reviewed) / 86400)
    return pow(1 + FSRS.factor * days / stability, FSRS.decay)
  }
}

// Distributed practice. FSRS-6, deterministic intervals, no fuzz.
// https://github.com/open-spaced-repetition/awesome-fsrs/wiki/The-Algorithm
enum FSRS {
  private static let weights = [
    0.212, 1.2931, 2.3065, 8.2956, 6.4133, 0.8334, 3.0194,
    0.001, 1.8722, 0.1666, 0.796, 1.4835, 0.0614, 0.2629,
    1.6483, 0.6014, 1.8729, 0.5425, 0.0912, 0.0658, 0.1542,
  ]
  static let decay = -weights[20]
  static let factor = pow(0.9, 1 / decay) - 1

  private static func initialDifficulty(_ score: Double) -> Double {
    weights[4] - exp(weights[5] * (score - 1)) + 1
  }

  static func review(_ previous: Memory?, _ grade: Grade, at now: Date, target: Double) -> Memory {
    let w = weights
    let score = Double(grade.rawValue)
    var stability = w[grade.rawValue - 1]
    var difficulty = initialDifficulty(score)
    if let previous {
      let s = previous.stability
      let d = previous.difficulty
      let loss = 1 - previous.recall(at: now)
      let damped = d - w[6] * (score - 3) * (10 - d) / 9
      difficulty = w[7] * initialDifficulty(4) + (1 - w[7]) * damped
      if now.timeIntervalSince(previous.reviewed) < 86400 {
        let change = exp(w[17] * (score - 3 + w[18])) * pow(s, -w[19])
        stability = s * (score >= 3 ? max(change, 1) : change)
      } else if grade == .again {
        let lapse = w[11] * pow(d, -w[12]) * (pow(s + 1, w[13]) - 1) * exp(loss * w[14])
        stability = min(lapse, s / exp(w[17] * w[18]))
      } else {
        let multiplier = grade == .hard ? w[15] : (grade == .easy ? w[16] : 1)
        let growth = exp(w[8]) * (11 - d) * pow(s, -w[9]) * expm1(loss * w[10])
        stability = s * (1 + growth * multiplier)
      }
    }
    stability = max(stability, 0.001)
    let interval = stability / factor * (pow(target, 1 / decay) - 1)
    let days = min(36500, max(1, interval.rounded()))
    let seconds = grade == .again ? 600 : days * 86400
    return Memory(
      stability: stability, difficulty: min(10, max(1, difficulty)),
      reviewed: now, due: now.addingTimeInterval(seconds))
  }
}
