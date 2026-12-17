import SwiftUI

struct LibraryView: View {
  let model: LexiModel
  @State private var query = ""
  @State private var selected: String?
  @FocusState private var searching: Bool

  private var matches: [Word] {
    let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !term.isEmpty else { return model.words }
    return model.words.filter {
      $0.id.localizedCaseInsensitiveContains(term) || $0.uk.localizedCaseInsensitiveContains(term)
    }
  }

  var body: some View {
    let results = matches
    VStack(alignment: .leading, spacing: 18) {
      HStack {
        Text("Словник").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
        Text(results.count.formatted()).foregroundStyle(.secondary).monospacedDigit()
        Spacer()
        HStack(spacing: 8) {
          Button {
            searching = true
          } label: {
            Image(systemName: "magnifyingglass")
          }
          .keyboardShortcut("f")
          .help("Пошук слів")
          .accessibilityLabel("Пошук слів")
          TextField("Англійською або українською", text: $query)
            .textFieldStyle(.plain)
            .focused($searching)
          if !query.isEmpty {
            Button {
              query = ""
              searching = true
            } label: {
              Image(systemName: "xmark.circle.fill")
            }.accessibilityLabel("Очистити пошук")
          }
        }
        .buttonStyle(.plain)
        .padding(9)
        .frame(width: 270)
        .background(.background, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
          RoundedRectangle(cornerRadius: 10).stroke(
            searching ? model.accent : Color.secondary.opacity(0.25)))
      }
      if results.isEmpty {
        ContentUnavailableView(
          "Збігів немає", systemImage: "magnifyingglass",
          description: Text("Перевір написання або введи частину слова."))
      } else {
        HStack(spacing: 0) {
          List(results, selection: $selected) { word in
            VStack(alignment: .leading, spacing: 2) {
              Text(word.id).font(.headline)
              Text(word.uk).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
            .tag(word.id)
          }
          .listStyle(.inset)
          .scrollContentBackground(.hidden)
          .frame(width: 210)
          .accessibilityLabel("Слова")
          Divider()
          if let word = results.first(where: { $0.id == selected }) ?? results.first {
            detail(word).id(word.id)
          }
        }
        .background(.background.opacity(0.7), in: RoundedRectangle(cornerRadius: 16))
        .clipShape(RoundedRectangle(cornerRadius: 16))
      }
    }
    .onChange(of: query, initial: true) { selected = results.first?.id }
  }

  private func audio(_ text: String) -> some View {
    Button {
      model.speak(text)
    } label: {
      Image(systemName: "speaker.wave.2.fill").frame(width: 22, height: 22)
    }
    .buttonStyle(.borderless)
    .accessibilityLabel("Прослухати \(text)")
    .help("Прослухати")
  }

  private func detail(_ word: Word) -> some View {
    let card = model.state.cards[word.id] ?? Card()
    let paused = model.state.session != nil
    return ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        Label("\(word.topic) · \(word.level)", systemImage: word.icon)
          .foregroundStyle(.secondary)
        VStack(alignment: .leading, spacing: 4) {
          HStack {
            Text(word.id).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
            audio(word.id)
          }
          Text(word.uk).font(.title2)
        }
        Divider()
        HStack {
          Text(word.chunk).font(.headline)
          audio(word.chunk)
        }
        ForEach(word.examples.indices, id: \.self) { index in
          HStack {
            Text(word.examples[index]).fixedSize(horizontal: false, vertical: true)
            Spacer()
            audio(word.examples[index])
          }
        }
        if let hint = word.hint {
          Label(hint, systemImage: "lightbulb")
            .fixedSize(horizontal: false, vertical: true)
            .padding(10)
            .background(model.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 9))
        }
        Divider()
        if card.known {
          Label("Уже знаю · поза розкладом", systemImage: "checkmark.circle")
        } else {
          let step = Step(rawValue: card.stage) ?? .meaning
          LabeledContent(
            "Етап", value: "\(card.stage + 1) із \(Step.allCases.count) · \(step.title)")
          LabeledContent("Повторення") {
            if let date = card.nextDue {
              Text(
                date,
                format: .dateTime.day().month().year().hour().minute().locale(
                  Locale(identifier: "uk_UA")))
            } else {
              Text("Не заплановано")
            }
          }
        }
        HStack {
          Button(paused ? "Продовжити заняття" : "Практикувати") {
            model.start(.one(word.id))
          }.buttonStyle(.borderedProminent)
          Button(card.known ? "Повернути до навчання" : "Уже знаю") {
            model.toggleKnown(word)
          }.disabled(paused)
        }
        .disabled(model.busy)
      }
      .padding(22)
    }
    .tint(model.accent)
  }
}

struct LearnView: View {
  let model: LexiModel

  var body: some View {
    let groups = Dictionary(grouping: model.words, by: \.topic)
    VStack(alignment: .leading, spacing: 16) {
      Text("Навчання за темами").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
      if let session = model.state.session {
        HStack {
          Text("Заверши поточне заняття, щоб вибрати нову тему.")
          Spacer()
          Button("Продовжити · \(session.name)") { model.start(.daily) }
            .buttonStyle(.borderedProminent)
            .disabled(model.busy)
        }
      } else {
        Text(
          "Обери тему для вивчення нових слів. Смужка показує, скільки слів ти вже бачив або знаєш."
        )
        .foregroundStyle(.secondary)
      }
      ScrollView {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 194), spacing: 14)], spacing: 14) {
          ForEach(groups.keys.sorted(), id: \.self) { name in
            if let words = groups[name], let first = words.first {
              topic(first, words: words)
            }
          }
        }.padding(5)
      }
    }.tint(model.accent)
  }

  private func topic(_ first: Word, words: [Word]) -> some View {
    let count = words.filter { model.state.cards[$0.id] != nil }.count
    let complete = count == words.count
    return Button {
      model.start(.topic(first.topic))
    } label: {
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Image(systemName: first.icon).font(.title2).foregroundStyle(model.accent)
          Spacer()
          Image(systemName: complete ? "checkmark.circle.fill" : "arrow.right")
            .foregroundStyle(.secondary)
        }
        Text(first.topic).font(.title3.bold())
        ProgressView(value: Double(count), total: Double(words.count))
        Text(complete ? "Усі слова переглянуто" : "Опрацьовано \(count) із \(words.count)")
          .foregroundStyle(.secondary).monospacedDigit()
      }
      .padding(16)
      .background(.background.opacity(0.8), in: RoundedRectangle(cornerRadius: 15))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("\(first.topic), опрацьовано \(count) із \(words.count)")
    .disabled(complete || model.busy || model.state.session != nil)
  }
}
