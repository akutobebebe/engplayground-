import SwiftUI

@main
struct LexiApp: App {
  @State private var model = LexiModel()

  var body: some Scene {
    Window("Lexi", id: "lexi") {
      Root(model: model)
        .frame(minWidth: 960, minHeight: 640)
        .tint(model.accent)
        .environment(\.locale, Locale(identifier: "uk_UA"))
        .task { await model.load() }
    }
    .windowStyle(.hiddenTitleBar)
    .defaultSize(width: 1130, height: 765)
    .commands {
      CommandGroup(replacing: .appSettings) {
        Button("Налаштування…") { model.page = .settings }
          .keyboardShortcut(",", modifiers: .command).disabled(model.focus)
      }
      CommandMenu("Навчання") {
        Button("Палітра команд") { model.palette.toggle() }
          .keyboardShortcut("k", modifiers: .command)
          .disabled(!model.ready || model.focus)
        Button(model.state.session == nil ? "Почати заняття" : "Продовжити") { model.start(.daily) }
          .keyboardShortcut(.return, modifiers: .command)
          .disabled(!model.ready || model.focus || model.busy)
        Button("Призупинити") { model.pause() }
          .keyboardShortcut("p", modifiers: .command).disabled(!model.focus)
      }
    }
  }
}

struct Root: View {
  @Bindable var model: LexiModel
  @Environment(\.accessibilityReduceMotion) var reduceMotion
  @Environment(\.scenePhase) var phase

  var body: some View {
    Group {
      if !model.ready {
        if model.error == nil {
          ProgressView("Відкриваємо Lexi…")
        } else {
          ContentUnavailableView {
            Label("Не вдалося відкрити Lexi", systemImage: "exclamationmark.triangle")
          } description: {
            Text(model.error ?? "")
          } actions: {
            Button("Спробувати ще") { Task { await model.load() } }
          }
        }
      } else if model.focus, let prompt = model.prompt, let word = model.dictionary[prompt.word] {
        PracticeView(model: model, prompt: prompt, word: word).id(prompt.id)
      } else {
        HStack(spacing: 0) {
          Sidebar(model: model)
          Divider()
          ZStack {
            switch model.page {
            case .today: TodayView(model: model)
            case .review: ReviewView(model: model)
            case .learn: LearnView(model: model)
            case .library: LibraryView(model: model)
            case .stats: StatsView(model: model)
            case .settings: PreferencesView(model: model)
            }
          }
          .padding(.horizontal, 34).padding(.top, 32).padding(.bottom, 26)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
          .background(Color(nsColor: .windowBackgroundColor))
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: model.focus)
    .sheet(isPresented: $model.palette) { Palette(model: model) }
    .sheet(item: $model.summary) { session in CompletionView(model: model, session: session) }
    .alert(
      "Lexi",
      isPresented: Binding(
        get: { model.ready && (model.error != nil || model.notice != nil) },
        set: { _ in
          model.error = nil
          model.notice = nil
        })
    ) {
      Button("Гаразд") {
        model.error = nil
        model.notice = nil
      }
    } message: {
      Text(model.error ?? model.notice ?? "")
    }
    .onChange(of: phase) {
      if phase == .active && model.ready { Task { await model.refresh() } }
      if phase == .background { model.stopAudio() }
    }
    .task {
      while !Task.isCancelled {
        do { try await Task.sleep(for: .seconds(60)) } catch { return }
        if model.ready && !model.focus && phase == .active { await model.refresh() }
      }
    }
  }
}

struct Sidebar: View {
  var model: LexiModel

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 9) {
        Image(nsImage: NSApplication.shared.applicationIconImage).resizable().frame(
          width: 42, height: 42)
        Text("Lexi").font(.system(size: 26, weight: .bold, design: .rounded))
      }.padding(.leading, 4).padding(.bottom, 24)
      ForEach(Page.allCases) { page in
        if page == .settings {
          Spacer()
          Divider().padding(.vertical, 8)
        }
        let active = model.page == page
        Button {
          model.page = page
        } label: {
          HStack(spacing: 10) {
            Image(systemName: page.icon).frame(width: 22).foregroundStyle(
              active ? .white : model.accent)
            Text(page.rawValue).font(.system(size: 14, weight: active ? .semibold : .regular))
            Spacer()
            if page == .review && !model.due.isEmpty {
              Text("\(model.due.count)").monospacedDigit()
            }
          }
          .foregroundStyle(active ? Color.white : Color.primary)
          .padding(.horizontal, 11).frame(height: 38)
          .background(active ? model.accent : .clear, in: .rect(cornerRadius: 9))
          .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
      }
    }
    .padding(.horizontal, 14).padding(.top, 42).padding(.bottom, 20)
    .frame(width: 212).background(.regularMaterial)
  }
}

struct Palette: View {
  var model: LexiModel
  @State private var query = ""
  var matches: [Page] {
    Page.allCases.filter { query.isEmpty || $0.rawValue.localizedCaseInsensitiveContains(query) }
  }

  func select(_ page: Page) {
    model.page = page
    model.palette = false
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      TextField("Перейти до розділу", text: $query).textFieldStyle(.plain).font(.title2)
        .onSubmit { if let page = matches.first { select(page) } }
      Divider()
      ForEach(matches) { page in
        Button {
          select(page)
        } label: {
          Label(page.rawValue, systemImage: page.icon).frame(
            maxWidth: .infinity, alignment: .leading
          )
          .contentShape(Rectangle())
        }.buttonStyle(.plain)
      }
      if matches.isEmpty { Text("Немає збігів").foregroundStyle(.secondary) }
      Button("Закрити") { model.palette = false }.keyboardShortcut(.cancelAction)
    }.padding(24).frame(width: 400)
  }
}
