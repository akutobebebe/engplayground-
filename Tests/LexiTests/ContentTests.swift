import Foundation
import Testing

@testable import Lexi

struct ContentTests {
  @Test func vocabularyPack() throws {
    let words = try Word.load()
    #expect(words.count >= 1000)
    #expect(Set(words.map { $0.id.lowercased() }).count == words.count)
    for word in words {
      #expect(word.chunk.contains(" "), "Missing phrase: \(word.id)")
      #expect(word.rank > 0, "\(word.id)")
      #expect(
        word.uk.range(of: "[А-Яа-яІіЇїЄєҐґ]", options: .regularExpression) != nil, "\(word.id)")
      #expect(Set(word.examples.map { $0.lowercased() }).count == 2, "\(word.id)")
      for text in [word.chunk] + word.examples {
        let masked = word.cloze(text)
        #expect(masked.components(separatedBy: "____").count == 2, "\(word.id) — \(text)")
        #expect(
          masked.replacingOccurrences(of: "____", with: word.id).lowercased() == text.lowercased(),
          "\(word.id) — \(text)")
      }
    }
  }

  @Test func clozePreservesLongerWordsAndPunctuation() {
    let word = Word(
      id: "go", uk: "іти", topic: "Щодня", level: "A1", rank: 1,
      chunk: "go home", examples: ["Go home.", "Let's go!"])
    #expect(word.cloze("Go to the lagoon, Gordon!") == "____ to the lagoon, Gordon!")
    #expect(word.cloze("Let's go!") == "Let's ____!")
    #expect(word.cloze("She's going home.") == "She's going home.")
  }
}
