import Foundation

enum Mode: Sendable {
  case daily, review, difficult
  case topic(String)
  case one(String)
}

struct Outcome: Sendable {
  var state: StudyState
  var log: ReviewLog?
  var summary: Session?
}

extension StudyState {
  func newBudget(at now: Date) -> Int {
    let recent = days.keys.sorted().suffix(7).compactMap { days[$0] }
    let reviews = recent.reduce(0) { $0 + $1.reviews }
    let score = Double(recent.reduce(0) { $0 + $1.correctReviews }) / Double(max(1, reviews))
    let adjustment = reviews < 10 ? 0 : (score < 0.80 ? -2 : (score > 0.90 ? 2 : 0))
    let target = max(1, settings.dailyLimit + adjustment)
    return max(0, target - (days[Habits.key(now)]?.fresh ?? 0))
  }

  func due(at now: Date) -> [String] {
    cards.compactMap { key, card -> (String, Double)? in
      guard !card.known, let date = card.nextDue, date <= now else { return nil }
      let probability = min(card.passive?.recall(at: now) ?? 1, card.active?.recall(at: now) ?? 1)
      return (key, probability)
    }.sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 < $1.1 }.map(\.0)
  }
}

actor Conductor {
  // Interleave within frequency bands to avoid learning a predictable sequence.
  private func interleave(_ words: [Word], count: Int) -> [Word] {
    var pool = Array(words.prefix(count * 4))
    var chosen = [Word]()
    while !pool.isEmpty && chosen.count < count {
      let index = pool.prefix(8).firstIndex { $0.topic != chosen.last?.topic } ?? 0
      chosen.append(pool.remove(at: index))
    }
    return chosen
  }

  func plan(_ mode: Mode, state: StudyState, words: [Word], now: Date) -> Session? {
    if let existing = state.session { return existing }
    let due = state.due(at: now)
    let difficult = state.cards.filter { !$0.value.known && $0.value.difficult }.keys.sorted()
    let recent = state.days.sorted { $0.key > $1.key }.prefix(7).map(\.value)
    let attempts = recent.reduce(0) { $0 + $1.attempts }
    let pace =
      attempts < 12 ? 24 : min(45, max(15, recent.reduce(0) { $0 + $1.seconds } / attempts))
    let capacity = state.settings.minutes * 60 / pace
    var prompts: [Prompt] = []
    var title = "Щоденне заняття"
    var newWords = [Word]()
    func review(_ id: String) -> Prompt {
      let card = state.cards[id] ?? Card()
      let step = card.dueStep(at: now)
      return Prompt(id, step, card.attempts % 2)
    }
    // If both memory tracks are due, separate them by other words when possible.
    func scheduled(_ ids: [String], limit: Int) -> [Prompt] {
      let first = ids.prefix(limit).map(review)
      let followups = first.compactMap { item -> Prompt? in
        guard let card = state.cards[item.word], let active = card.active,
          let passive = card.passive,
          active.due <= now, passive.due <= now
        else { return nil }
        let other: Step =
          item.step.passive ? card.productionStep : (card.stage >= 2 ? .listen : .meaning)
        return Prompt(item.word, other, 1 - item.example)
      }
      return first + followups.prefix(limit - first.count)
    }

    switch mode {
    case .one(let id):
      title = "Практика слова"
      prompts = [review(id)]
      if state.cards[id]?.attempts ?? 0 == 0 {
        prompts.append(Prompt(id, .gap, 1))
      }
    case .review:
      title = "Повторення"
      prompts = scheduled(due, limit: capacity)
    case .difficult:
      title = "Складні слова"
      prompts = difficult.prefix(8).map { Prompt($0, .gap, (state.cards[$0]?.attempts ?? 0) % 2) }
    case .topic(let topic):
      title = topic
      let pool = words.filter { $0.topic == topic && state.cards[$0.id] == nil }
      newWords = Array(pool.prefix(min(state.settings.dailyLimit, max(1, capacity / 3))))
    case .daily:
      let limit = max(1, capacity - 4)
      let weak = Set(difficult)
      let ordered = due.filter { !weak.contains($0) } + due.filter(weak.contains)
      prompts = scheduled(ordered, limit: limit)
      let count = min(state.newBudget(at: now), (limit - prompts.count) / 2)
      newWords = interleave(words.filter { state.cards[$0.id] == nil }, count: count)
    }

    // Retrieval practice (Karpicke & Roediger), then a different cue after a delay.
    prompts += newWords.map { Prompt($0.id, .meaning) }
    prompts += newWords.map { Prompt($0.id, .gap, 1) }
    if case .daily = mode {
      let ids = Array(Set(prompts.map(\.word))).sorted()
      for (index, id) in ids.suffix(4).enumerated() {
        prompts.append(
          Prompt(id, index.isMultiple(of: 2) ? .listen : .speak, index % 2, warmup: true))
      }
    }
    return prompts.isEmpty ? nil : Session(name: title, queue: prompts)
  }

  func answer(
    state: StudyState, prompt: Prompt, word: Word, grade: Grade,
    response: String, seconds: Int, now: Date
  ) throws -> Outcome {
    guard var session = state.session, session.queue.first?.id == prompt.id,
      prompt.word == word.id
    else { throw StudyError.backup }
    var result = state
    session.queue.removeFirst()
    let fresh = state.cards[word.id] == nil
    var card = state.cards[word.id] ?? Card()
    let stamp = Habits.key(now)
    var day = state.days[stamp] ?? StudyDay()
    let previous = prompt.step.passive ? card.passive : card.active
    let correct = grade != .again
    let delayed = previous.map { !Calendar.current.isDate($0.reviewed, inSameDayAs: now) } ?? false
    let memory = FSRS.review(previous, grade, at: now, target: state.settings.target)
    // A bonus listen/speak task is practice. Preserve the interval from the scheduled test.
    let practice = prompt.warmup && previous != nil && correct
    if !practice {
      if prompt.step.passive { card.passive = memory } else { card.active = memory }
    }
    card.known = false
    card.attempts += 1
    if delayed && !prompt.warmup {
      card.recentMisses = Array((card.recentMisses + [!correct]).suffix(5))
      day.reviews += 1
      if correct {
        day.correctReviews += 1
        if prompt.step.passive { card.understood = true }
        if [.type, .speak, .sentence].contains(prompt.step) && !card.producedDays.contains(stamp)
          && card.producedDays.count < 2
        {
          card.producedDays.append(stamp)
        }
      }
      if word.rank <= 2809 && prompt.step.passive {
        result.level.observe(rank: word.rank, correct: correct)
      }
    }
    if !prompt.warmup {
      if grade == .good || grade == .easy {
        if prompt.step.rawValue == card.stage { card.stage = min(5, card.stage + 1) }
        if prompt.step == .listen && card.stage == 2 && !card.producedDays.isEmpty {
          card.stage = 4
        }
        if prompt.step == .type && card.understood { card.stage = max(4, card.stage) }
        if !prompt.step.passive && card.stage < 2 { card.stage = 2 }
      } else if !correct {
        card.stage = max(1, card.stage - 1)
      }
    }
    if !correct && !prompt.retry
      && !session.queue.contains(where: { $0.word == word.id && !$0.warmup })
    {
      let nextStep: Step = prompt.step.passive ? .meaning : .gap
      let retry = Prompt(word.id, nextStep, 1 - prompt.example, retry: true)
      session.queue.insert(retry, at: min(5, session.queue.count))
    }
    if fresh {
      day.fresh += 1
      session.fresh += 1
    }
    if correct {
      day.recalled += 1
      session.recalled += 1
    }
    session.done += 1
    session.seconds += seconds
    day.attempts += 1
    day.seconds += seconds
    result.cards[word.id] = card
    result.days[stamp] = day
    result.session = session.queue.isEmpty ? nil : session
    let log = ReviewLog(
      id: prompt.id, word: word.id, time: now, session: session.id,
      step: prompt.step.rawValue, seconds: seconds, grade: grade,
      answer: response, before: previous, after: practice ? (previous ?? memory) : memory)
    return Outcome(state: result, log: log, summary: result.session == nil ? session : nil)
  }
}
