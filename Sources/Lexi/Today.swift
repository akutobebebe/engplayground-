import SwiftUI

extension View {
  func surface(_ padding: CGFloat = 20) -> some View {
    self.padding(padding)
      .background(.background, in: .rect(cornerRadius: 18))
      .overlay(RoundedRectangle(cornerRadius: 18).stroke(.primary.opacity(0.065)))
  }
}

extension String {
  fileprivate var capitalizingFirstLetter: String { prefix(1).uppercased() + dropFirst() }
}

private func exerciseCount(_ count: Int) -> String {
  let form: String
  switch (count % 100, count % 10) {
  case (11...14, _): form = "вправ"
  case (_, 1): form = "вправа"
  case (_, 2...4): form = "вправи"
  default: form = "вправ"
  }
  return "\(count) \(form)"
}

struct TodayView: View {
  let model: LexiModel
  private var paused: Bool { model.state.session != nil }
  private var fresh: Int {
    model.upcoming?.queue.filter { $0.step == .meaning && model.state.cards[$0.word] == nil }.count
      ?? 0
  }
  private var practice: Int { model.upcoming?.queue.filter(\.warmup).count ?? 0 }
  private var reviews: Int {
    model.upcoming?.queue.filter { !$0.warmup && model.state.cards[$0.word] != nil }.count ?? 0
  }
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 22) {
        HStack {
          VStack(alignment: .leading, spacing: 4) {
            Text("Сьогодні").font(.system(size: 32, weight: .bold)).accessibilityAddTraits(
              .isHeader)
            Text(
              model.now.formatted(
                .dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "uk_UA"))
              ).capitalizingFirstLetter
            )
            .font(.title3).foregroundStyle(.secondary)
          }
          Spacer()
          Button {
            model.palette = true
          } label: {
            HStack {
              Image(systemName: "magnifyingglass")
              Text("Команди")
              Text("⌘K").foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 9))
          }.buttonStyle(.plain)
        }
        hero
        HStack(alignment: .top, spacing: 18) {
          VStack(alignment: .leading, spacing: 19) {
            Text(paused ? "Залишилося" : "План заняття").font(.title2.bold())
            planRow("arrow.clockwise", "Повторення", reviews, "карток", .orange)
            planRow("rectangle.stack.fill", "Нові слова", fresh, "слів", .indigo)
            planRow("waveform", "Слухання й вимова", practice, "вправ", .teal)
          }
          .frame(maxWidth: .infinity, minHeight: 189, alignment: .topLeading).surface(22)
          VStack(alignment: .leading, spacing: 17) {
            Text("Мій день").font(.title2.bold())
            HStack(spacing: 16) {
              GoalRing(model: model)
              VStack(alignment: .leading, spacing: 5) {
                Text("Денна ціль").font(.headline)
                Text("\(model.today.seconds / 60) із \(model.state.settings.minutes) хв")
                  .foregroundStyle(.secondary).monospacedDigit()
              }
            }
            Divider()
            HStack {
              Label("Серія", systemImage: "flame.fill").foregroundStyle(.orange)
              Spacer()
              Text("\(model.streak) дн.").bold()
            }
          }
          .frame(maxWidth: .infinity, minHeight: 189, alignment: .topLeading).surface(22)
        }
        if paused {
          Button("Завершити заняття достроково") { model.finish() }.buttonStyle(.link)
        } else {
          HStack {
            Text("Словник").font(.title2.bold())
            Spacer()
            Button("Усі слова  →") { model.page = .library }.buttonStyle(.link)
          }
          let count = model.state.cards.count
          ProgressView(value: Double(count), total: Double(max(model.words.count, count, 1)))
            .accessibilityLabel("Опрацьовано слів")
          Text("Опрацьовано \(count) із \(model.words.count) слів")
            .foregroundStyle(.secondary).padding(.top, -12)
        }
      }.padding(1)
    }.scrollIndicators(.hidden)
  }

  private func planRow(_ icon: String, _ name: String, _ count: Int, _ unit: String, _ color: Color)
    -> some View
  {
    HStack(spacing: 12) {
      Image(systemName: icon).font(.system(size: 16, weight: .semibold)).foregroundStyle(color)
        .frame(width: 37, height: 37).background(color.opacity(0.12), in: .rect(cornerRadius: 10))
      Text(name).font(.system(size: 14, weight: .medium))
      Spacer()
      Text("\(count)").font(.system(size: 17, weight: .semibold, design: .rounded))
        .monospacedDigit()
    }.accessibilityElement(children: .combine).accessibilityLabel("\(name), \(count) \(unit)")
  }

  private var hero: some View {
    ZStack(alignment: .leading) {
      Color(red: 0.04, green: 0.14, blue: 0.28)
      GeometryReader { proxy in
        if let url = Bundle.lexiResources.url(forResource: "Dusk", withExtension: "jpg"),
          let art = NSImage(contentsOf: url)
        {
          Image(nsImage: art).resizable().scaledToFill()
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .trailing)
            .clipped().accessibilityHidden(true)
        }
      }
      LinearGradient(
        colors: [.black.opacity(0.32), .clear], startPoint: .leading, endPoint: .trailing)
      VStack(alignment: .leading, spacing: 14) {
        Label("Англійська  ·  A2", systemImage: "book.closed.fill")
          .font(.system(size: 14, weight: .medium)).foregroundStyle(
            Color(red: 0.65, green: 0.91, blue: 0.92))
        Text(
          model.upcoming == nil
            ? "План виконано" : (paused ? "Заняття на паузі" : "Щоденне заняття")
        )
        .font(.system(size: 31, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(
          0.82)
        if let plan = model.upcoming {
          HStack(spacing: 16) {
            Label(
              "≈ \(max(1,model.state.settings.minutes * plan.queue.count / max(1,plan.done + plan.queue.count))) хв",
              systemImage: "clock")
            Label(exerciseCount(plan.queue.count), systemImage: "rectangle.on.rectangle")
          }.foregroundStyle(.white.opacity(0.85))
        }
        Button {
          if model.upcoming == nil { model.page = .learn } else { model.start(.daily) }
        } label: {
          HStack(spacing: 10) {
            Image(systemName: "play.fill").font(.system(size: 13))
            Text(model.upcoming == nil ? "Обрати тему" : (paused ? "Продовжити" : "Почати"))
          }.font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Color(red: 0.02, green: 0.13, blue: 0.24))
            .frame(minWidth: 140).padding(.horizontal, 12).frame(height: 45)
            .background(.white, in: .rect(cornerRadius: 13))
        }.buttonStyle(.plain).disabled(model.busy).padding(.top, 9).keyboardShortcut(.defaultAction)
      }.padding(.horizontal, 32).padding(.vertical, 28).foregroundStyle(.white)
    }.frame(minHeight: 220, idealHeight: 243).clipShape(.rect(cornerRadius: 22))
  }
}

struct GoalRing: View {
  let model: LexiModel
  var body: some View {
    let fraction = min(1, Double(model.today.seconds) / Double(60 * model.state.settings.minutes))
    ZStack {
      Circle().stroke(model.accent.opacity(0.13), lineWidth: 7)
      Circle().trim(from: 0, to: fraction).stroke(
        model.accent, style: StrokeStyle(lineWidth: 7, lineCap: .round)
      )
      .rotationEffect(.degrees(-90))
      Text(fraction, format: .percent.precision(.fractionLength(0))).font(
        .system(size: 15, weight: .bold, design: .rounded))
    }.frame(width: 72, height: 72).padding(4).accessibilityLabel(
      "Денна ціль \(Int(fraction * 100)) відсотків")
  }
}

struct ReviewView: View {
  let model: LexiModel
  var body: some View {
    let due = model.due
    let difficult = model.state.cards.filter { !$0.value.known && $0.value.difficult }.count
    let paused = model.state.session != nil
    VStack(alignment: .leading, spacing: 20) {
      Text("Повторення").font(.largeTitle.bold())
      HStack {
        VStack(alignment: .leading, spacing: 7) {
          Text("До повторення · \(due.count)").font(.title2.bold())
          if let first = model.state.cards.values.filter({ !$0.known }).compactMap(\.nextDue)
            .filter({ $0 > model.now }).min()
          {
            Text(
              "Наступне — \(first.formatted(.dateTime.day().month().hour().minute().locale(Locale(identifier:"uk_UA"))))"
            )
            .foregroundStyle(.secondary)
          }
        }
        Spacer()
        Button(paused ? "Продовжити" : "Повторити") { model.start(.review) }
          .buttonStyle(.borderedProminent).disabled(!paused && due.isEmpty)
      }.surface()
      if difficult > 0 {
        HStack {
          Label("Складні слова · \(difficult)", systemImage: "lightbulb.fill")
          Spacer()
          Button("Потренуватися") { model.start(.difficult) }.disabled(paused)
        }.surface()
      }
      if due.isEmpty {
        ContentUnavailableView(
          "Усе повторено", systemImage: "checkmark.circle",
          description: Text("Картки з’являться, коли настане час пригадати слово."))
      } else {
        List(due, id: \.self) { id in
          if let word = model.dictionary[id] {
            HStack {
              Label(word.topic, systemImage: word.icon).frame(width: 160, alignment: .leading)
              Text(word.cloze(word.examples[0]))
              Spacer()
              Button("Повторити") { model.start(.one(id)) }.disabled(paused)
            }.padding(.vertical, 7)
          }
        }.scrollContentBackground(.hidden)
      }
    }.disabled(model.busy)
  }
}
