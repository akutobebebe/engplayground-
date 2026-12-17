import SwiftUI

struct PracticeView: View {
  var model: LexiModel
  let prompt: Prompt
  let word: Word
  @State private var answer = ""
  @State private var revealed = false
  @State private var missed = false
  @State private var confirmFinish = false
  @FocusState private var typing: Bool
  @Environment(\.accessibilityReduceMotion) private var reduced

  private var example: String { word.examples[prompt.example] }
  private var difficult: Bool { model.state.cards[word.id]?.difficult == true }
  private var cleaned: String { answer.trimmingCharacters(in: .whitespacesAndNewlines) }
  private var typedMatch: Bool? {
    if missed { return false }
    guard [.gap, .type, .listen].contains(prompt.step) else { return nil }
    return cleaned.trimmingCharacters(in: .punctuationCharacters).caseInsensitiveCompare(word.id)
      == .orderedSame
  }

  private func check(unknown: Bool = false) {
    guard !revealed, unknown || !cleaned.isEmpty || prompt.step == .speak else { return }
    typing = false
    missed = unknown
    withAnimation(reduced ? nil : .spring(duration: 0.28)) { revealed = true }
    if model.state.settings.autoAudio { model.speak(example) }
  }

  var body: some View {
    VStack(spacing: 20) {
      if let session = model.state.session {
        HStack(spacing: 20) {
          Button {
            model.pause()
          } label: {
            Label("Пауза", systemImage: "pause.fill")
          }
          .keyboardShortcut(.cancelAction)
          ProgressView(
            value: Double(session.done), total: Double(session.done + session.queue.count)
          )
          .tint(model.accent).frame(maxWidth: 450)
          Text("\(session.done + 1) / \(session.done + session.queue.count)").monospacedDigit()
          Button("Завершити") { confirmFinish = true }
        }.buttonStyle(.borderless).padding(.top, 22)
      }
      Spacer(minLength: 0)
      ScrollView {
        VStack(spacing: 22) {
          HStack(spacing: 12) {
            Label(prompt.step.title, systemImage: prompt.step == .listen ? "waveform" : word.icon)
              .font(.headline).foregroundStyle(model.accent)
            Text("·  \(word.topic)").foregroundStyle(.secondary)
            Spacer()
            if difficult {
              Label("Додаткова практика", systemImage: "lightbulb").foregroundStyle(.orange)
            }
            Text(word.level).foregroundStyle(.secondary)
          }
          Divider()
          if revealed {
            solution.transition(.opacity)
          } else {
            challenge
          }
        }
        .frame(maxWidth: 660).surface(30)
        .frame(maxWidth: .infinity).padding(.vertical, 6)
      }.scrollIndicators(.hidden).frame(maxHeight: 515).scrollBounceBehavior(.basedOnSize)
      Spacer(minLength: 0)
      HStack(spacing: 28) {
        if !revealed {
          Button("Пропустити") { model.skip(known: false) }
          if model.state.cards[word.id] == nil {
            Button("Уже знаю") { model.skip(known: true) }
          }
        }
        if revealed || [.listen, .meaning].contains(prompt.step) {
          Button {
            model.speak(example)
          } label: {
            Label(
              typing ? "Озвучити  ⌥Space" : "Озвучити  Space", systemImage: "speaker.wave.2.fill")
          }.keyboardShortcut(.space, modifiers: typing ? [.option] : [])
        }
      }.buttonStyle(.link).frame(height: 28)
    }
    .disabled(model.busy).padding(28)
    .background(
      LinearGradient(
        colors: [model.accent.opacity(0.10), Color(nsColor: .windowBackgroundColor)],
        startPoint: .topLeading, endPoint: .bottomTrailing)
    )
    .task(id: prompt.id) {
      if prompt.step != .speak { typing = true }
      if prompt.step == .listen { model.speak(example) }
    }
    .confirmationDialog("Завершити заняття зараз?", isPresented: $confirmFinish) {
      Button("Завершити") { model.finish() }
      Button("Продовжити", role: .cancel) {}
    } message: {
      Text(
        "Усі перевірені відповіді збережено. Щоб повернутися до цієї картки пізніше, скористайся паузою."
      )
    }
  }

  private var challenge: some View {
    VStack(spacing: 21) {
      Text(prompt.step.instruction).font(.title3).foregroundStyle(.secondary)
      Group {
        switch prompt.step {
        case .meaning:
          Text(highlight(example))
        case .gap, .speak, .listen:
          Text(word.cloze(example))
        case .type:
          Text(word.uk)
        case .sentence:
          Text(word.chunk)
        }
      }.font(.system(size: 31, weight: .semibold, design: .rounded)).multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
      if prompt.step == .gap || prompt.step == .speak {
        Text(word.uk).font(.title2).foregroundStyle(.secondary)
      } else if prompt.step == .type {
        Text(word.cloze(word.chunk)).font(.title2).foregroundStyle(.secondary)
      }
      if difficult && prompt.step == .gap {
        Text("Починається на «\(word.id.prefix(1))»  ·  \(word.id.count) літер").foregroundStyle(
          .secondary)
      }
      if prompt.step != .speak {
        TextField(prompt.step == .meaning ? "Українською" : "Англійською", text: $answer)
          .textFieldStyle(.plain).font(.system(size: 21)).focused($typing)
          .padding(15).background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
          .overlay(
            RoundedRectangle(cornerRadius: 12).stroke(
              typing ? model.accent : .clear, lineWidth: 1.5)
          )
          .onSubmit { check() }
          .autocorrectionDisabled()
      }
      HStack(spacing: 18) {
        Button("Не знаю") { check(unknown: true) }.keyboardShortcut("?", modifiers: .command)
        Button(prompt.step == .speak ? "Сказано · Звірити" : "Перевірити") { check() }
          .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
          .disabled(cleaned.isEmpty && prompt.step != .speak)
      }.controlSize(.large)
    }
  }

  private func highlight(_ text: String) -> AttributedString {
    var result = AttributedString(text)
    let pattern = "\\b" + NSRegularExpression.escapedPattern(for: word.id) + "\\b"
    if let range = result.range(of: pattern, options: [.caseInsensitive, .regularExpression]) {
      result[range].foregroundColor = model.accent
      result[range].underlineStyle = .single
    }
    return result
  }

  private var solution: some View {
    VStack(spacing: 14) {
      if let match = typedMatch {
        Label(
          match ? "Правильно" : (missed ? "Згадаймо разом" : "Звір зі зразком"),
          systemImage: match ? "checkmark.circle.fill" : "arrow.triangle.2.circlepath"
        )
        .foregroundStyle(match ? .green : .orange).font(.headline)
      } else {
        Text("Звір свою відповідь").foregroundStyle(.secondary)
      }
      HStack {
        Text(word.id).font(.system(size: 32, weight: .bold, design: .rounded))
        Button {
          model.speak(word.id)
        } label: {
          Image(systemName: "speaker.wave.2.fill")
        }
        .buttonStyle(.borderless).accessibilityLabel("Прослухати слово")
      }
      Text(word.uk).font(.title2)
      if !cleaned.isEmpty && typedMatch != true {
        Text("Твоя відповідь — \(cleaned)").foregroundStyle(.secondary).textSelection(.enabled)
      }
      VStack(alignment: .leading, spacing: 9) {
        Text(word.chunk).font(.headline).foregroundStyle(model.accent)
        ForEach(word.examples, id: \.self) { sentence in
          Button {
            model.speak(sentence)
          } label: {
            Label {
              Text(highlight(sentence)).font(.body)
            } icon: {
              Image(systemName: "speaker.wave.2")
            }
          }.buttonStyle(.plain)
        }
        if let hint = word.hint {
          Label(hint, systemImage: "lightbulb").foregroundStyle(.secondary)
        }
      }.frame(maxWidth: .infinity, alignment: .leading).padding(14)
        .background(model.accent.opacity(0.065), in: .rect(cornerRadius: 12))
      Text(missed ? "Повернемось до слова згодом" : "Наскільки легко вдалося пригадати?")
        .foregroundStyle(.secondary)
      HStack(spacing: 10) {
        ForEach(Grade.allCases, id: \.rawValue) { grade in
          Button {
            model.rate(grade, answer: answer, prompt: prompt, word: word)
          } label: {
            Text("\(grade.rawValue)   \(grade.label)").frame(minWidth: 84)
          }.controlSize(.large)
            .keyboardShortcut(KeyEquivalent(Character(String(grade.rawValue))), modifiers: [])
            .disabled(missed && grade != .again)
        }
      }
    }
  }
}

struct CompletionView: View {
  var model: LexiModel
  let session: Session
  @Environment(\.accessibilityReduceMotion) private var reduced
  @State private var appear = false
  var body: some View {
    VStack(spacing: 20) {
      Image(systemName: "checkmark.seal.fill").font(.system(size: 58))
        .foregroundStyle(model.accent)
        .scaleEffect(appear || reduced ? 1 : 0.6)
      Text("Заняття завершено").font(.largeTitle.bold())
      Text("Пригадано \(session.recalled) із \(session.done) · Нових слів \(session.fresh)")
      Text("Час практики  \(session.seconds / 60) хв \(session.seconds % 60) с").foregroundStyle(
        .secondary)
      Button("До огляду") { model.summary = nil }
        .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent).controlSize(.large)
    }.padding(44)
      .onAppear { withAnimation(reduced ? nil : .spring(duration: 0.5)) { appear = true } }
  }
}
