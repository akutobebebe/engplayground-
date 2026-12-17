import Charts
import SwiftUI

struct StatsView: View {
  let model: LexiModel
  private var week: [Date] {
    (-6...0).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: model.now) }
  }

  var body: some View {
    let cards = model.state.cards.values
    let days = model.state.days
    let reviews = days.values.reduce(0) { $0 + $1.reviews }
    let correct = days.values.reduce(0) { $0 + $1.correctReviews }
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        Text("Статистика").font(.largeTitle.bold())
        HStack(spacing: 14) {
          metric("Розумію", String(cards.filter(\.understood).count), "text.book.closed.fill")
          metric(
            "Можу вжити", String(cards.filter { $0.producedDays.count >= 2 }.count),
            "quote.bubble.fill")
          metric("Успішність", reviews == 0 ? "—" : "\(100 * correct / reviews)%", "scope")
        }
        Text(
          "Розуміння перевіряється після перерви. Для активного словника потрібні вдалі спроби у два різні дні. Успішність враховує відкладені повторення."
        )
        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        VStack(alignment: .leading, spacing: 16) {
          Text("Час практики · останні 7 днів").font(.title2.bold())
          Chart(week, id: \.self) { date in
            let seconds = days[Habits.key(date)]?.seconds ?? 0
            BarMark(x: .value("День", date, unit: .day), y: .value("Хвилини", Double(seconds) / 60))
              .foregroundStyle(model.accent.gradient).cornerRadius(6)
          }
          .chartYAxisLabel("Хвилини")
          .chartXAxis {
            AxisMarks(values: .stride(by: .day)) { _ in
              AxisValueLabel(format: .dateTime.weekday(.abbreviated))
            }
          }
          .frame(height: 155)
        }.surface()
        VStack(alignment: .leading, spacing: 11) {
          Label("Серія · \(model.streak) дн.", systemImage: "flame.fill").font(.headline)
          let frozen = Habits.frozenDays(days: model.days, now: model.now)
          HStack(spacing: 5) {
            ForEach(-27...0, id: \.self) { i in
              let date = Calendar.current.date(byAdding: .day, value: i, to: model.now) ?? model.now
              let key = Habits.key(date)
              let practiced = days[key] != nil
              let protected = frozen.contains(key)
              RoundedRectangle(cornerRadius: 5)
                .fill(practiced ? model.accent : protected ? .cyan : .secondary.opacity(0.16))
                .frame(height: 23)
                .overlay { if protected { Image(systemName: "snowflake").foregroundStyle(.white) } }
                .help(key).accessibilityLabel(
                  "\(key), \(practiced ? "заняття" : protected ? "захист" : "без заняття")")
            }
          }
          Text("Останні 28 днів. Щомісяця один пропущений день автоматично захищається.")
            .foregroundStyle(.secondary)
        }.surface()
      }.padding(1)
    }
  }

  func metric(_ name: String, _ value: String, _ icon: String) -> some View {
    VStack(alignment: .leading, spacing: 11) {
      Label(name, systemImage: icon).foregroundStyle(model.accent)
      Text(value).font(.system(size: 29, weight: .bold, design: .rounded))
    }.frame(maxWidth: .infinity, alignment: .leading).surface()
  }
}

struct PreferencesView: View {
  @Bindable var model: LexiModel
  @State private var pending = Preferences()
  private let colors = ["Індиго", "Синій", "Бірюзовий", "Фіолетовий", "Рожевий"]
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("Налаштування").font(.largeTitle.bold())
      Form {
        Section("Заняття") {
          Stepper("Денна ціль · \(pending.minutes) хв", value: $pending.minutes, in: 5...45)
          Stepper(
            "Нові слова · \(pending.dailyLimit) на день", value: $pending.dailyLimit, in: 1...30)
          Stepper(
            "Утримання FSRS · \(Int((pending.target*100).rounded()))%",
            value: Binding(
              get: { Int((pending.target * 100).rounded()) },
              set: { pending.target = Double($0) / 100 }), in: 80...97)
          Text(
            "Lexi коригує кількість нових слів за результатами повторень. Вищий відсоток утримання скорочує наступні інтервали."
          ).foregroundStyle(.secondary)
        }
        Section("Озвучення") {
          Picker("Англійська", selection: $pending.voice) {
            Text("США").tag("en-US")
            Text("Велика Британія").tag("en-GB")
          }
          Toggle("Озвучити приклад після відповіді", isOn: $pending.autoAudio)
          Button("Прослухати голос") { model.speak("Can I borrow your pen?") }
        }
        Section("Вигляд") {
          HStack {
            Text("Колір акценту")
            Spacer()
            ForEach(LexiModel.colors.indices, id: \.self) { i in
              let color = LexiModel.colors[i]
              Button {
                pending.accent = color.0
              } label: {
                Circle().fill(color.1).frame(width: 24, height: 24)
                  .overlay {
                    if pending.accent == color.0 {
                      Image(systemName: "checkmark").foregroundStyle(.white)
                    }
                  }
              }.buttonStyle(.plain).accessibilityLabel(colors[i])
            }
          }
        }
        Section("Дані на цьому Mac") {
          HStack {
            Button("Експортувати JSON") { model.export() }
            Button("Відновити з JSON…") { model.chooseArchive() }
            Button("Локальні копії") {
              NSWorkspace.shared.open(
                URL.applicationSupportDirectory.appendingPathComponent("Lexi"))
            }
          }
          Text(
            "Зберігаються сім останніх щоденних копій. Експорт містить картки, відповіді, налаштування та прогрес."
          ).foregroundStyle(.secondary)
        }
        Section("Lexi · \(model.words.count) слів") {
          Text(
            "Частотність за NGSL 1.2 · Browne, Culligan & Phillips. Адаптовано для Lexi. CC BY-SA 4.0. Рівні A1 та A2 орієнтовні."
          )
          .foregroundStyle(.secondary)
        }
      }.formStyle(.grouped).scrollContentBackground(.hidden)
        .disabled(model.busy)
        .onAppear { pending = model.state.settings }
        .onChange(of: model.state.settings) { pending = model.state.settings }
        .onChange(of: pending) {
          if pending != model.state.settings { model.update(pending) }
        }
        .onChange(of: model.busy) {
          if !model.busy { pending = model.state.settings }
        }
    }
    .confirmationDialog(
      "Відновити прогрес із файлу?",
      isPresented: Binding(
        get: { model.confirmRestore != nil }, set: { if !$0 { model.confirmRestore = nil } }
      ), presenting: model.confirmRestore
    ) { file in
      Button("Відновити", role: .destructive) { model.restore(file) }
      Button("Скасувати", role: .cancel) {}
    } message: { _ in
      Text("Lexi замінить поточні дані та збереже попередній стан у pre-import.json.")
    }
  }
}
