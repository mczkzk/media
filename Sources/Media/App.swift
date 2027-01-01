import MediaLibrary
import SwiftUI

@main
struct MediaApp: App {
    @State private var library = Library()

    var body: some Scene {
        Window("Media", id: "main") {
            MainView(library: library)
                .task { await library.load() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in library.rescan() }
                .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didMountNotification)) { _ in library.rescan() }
                .task { await Measure.runIfAsked(library) }
        }
        .defaultSize(width: 1400, height: 900)
        .commands {
            SidebarCommands()
            CommandGroup(replacing: .newItem) {
                Button("フォルダを選択…") { chooseFolder(for: library) }.keyboardShortcut("o")
                Button("新しいファイルを確認") { library.rescan() }.keyboardShortcut("r").disabled(library.media == nil || library.isScanning)
                Divider()
                Button("写真の中身を調べ直す…") { learnAgain(library) }.disabled(!library.hasPhotos)
            }
            CommandGroup(after: .textEditing) {
                Button("検索") { library.isSearching = true }.keyboardShortcut("f").disabled(!library.hasPhotos)
            }
            CommandGroup(before: .sidebar) {
                Button("拡大") { library.resize(by: 1) }.keyboardShortcut("+").disabled(!library.canResize(by: 1))
                Button("縮小") { library.resize(by: -1) }.keyboardShortcut("-").disabled(!library.canResize(by: -1))
                Divider()
            }
        }
    }
}

@MainActor
private func chooseFolder(for library: Library) {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.message = "写真のフォルダを選んでください"
    panel.prompt = "選択"
    panel.directoryURL = library.media
    guard panel.runModal() == .OK, let folder = panel.url else { return }
    Task { await library.choose(folder) }
}

@MainActor
private func learnAgain(_ library: Library) {
    let alert = NSAlert()
    alert.messageText = "すべての写真の中身を調べ直しますか？"
    alert.informativeText = "写っている物と写真の中の文字を、もう一度読み取ります。\(library.photoCount) 件で\(max(1, library.photoCount / 120)) 分ほどかかります。その間も検索でき、途中で終了しても次に続きから始めます。"
    alert.addButton(withTitle: "調べ直す")
    alert.addButton(withTitle: "キャンセル")
    if alert.runModal() == .alertFirstButtonReturn { Task { await library.learnAgain() } }
}

/// Laid out as Apple's Photos is: places on the left, the photos without any frame on the right.
struct MainView: View {
    @Bindable var library: Library

    var body: some View {
        NavigationSplitView {
            Sidebar(library: library).navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 360)
        } detail: {
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .navigationTitle(title)
                .navigationSubtitle(subtitle)
                .toolbar { tools }
        }
        .searchable(text: Binding(get: { library.query }, set: { library.search(for: $0) }), isPresented: $library.isSearching,
                    placement: .toolbar, prompt: "写真の中身、場所、文字")
        .frame(minWidth: 700, minHeight: 450)
    }

    @ViewBuilder private var detail: some View {
        if let media = library.media, let files = library.files, library.hasPhotos {
            ZStack {
                // Stays below the open photo, so that going back finds it as it was.
                GridView(library: library, media: media, files: files, revision: library.revision, side: library.side).id(media)
                if library.items.isEmpty {
                    ContentUnavailableView.search(text: library.query).background(Color(nsColor: .windowBackgroundColor))
                }
                if let index = library.opened { ViewerView(library: library, media: media, index: index).id(media) }
            }
        } else if let problem = library.problem {
            nothing("写真を読み込めません", "photo.badge.exclamationmark", problem)
        } else if library.isScanning || !library.hasLoaded {
            ProgressView(library.progress.map { "読み込み中 \($0.done) / \($0.of)" } ?? "読み込み中")
        } else if library.media == nil {
            nothing("写真のフォルダを選んでください", "folder", "中が「年 / イベント / 写真」の順に分かれているフォルダです。写真と動画は読むだけで、変更しません。")
        } else {
            nothing("写真や動画が見つかりません", "photo.on.rectangle", "「年 / イベント / 写真」の順に分かれているフォルダを選んでください。")
        }
    }

    private func nothing(_ title: String, _ symbol: String, _ text: String) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            Text(text)
        } actions: {
            Button("フォルダを選択…") { chooseFolder(for: library) }
        }
    }

    private var openedItem: MediaItem? { library.opened.map { library.items[$0] } }

    private var title: String { openedItem.map { Dates.moment($0) } ?? library.place.name }

    private var subtitle: String {
        if let item = openedItem, let index = library.opened { return "\(item.filename)  \(index + 1) / \(library.items.count)" }
        if let progress = library.progress { return "新しいファイルを読み込み中 \(progress.done) / \(progress.of)" }
        // What is shown then is the library as it was the last time.
        if let problem = library.problem { return problem }
        return library.query.isEmpty ? library.period : "「\(library.query)」 \(library.items.count)件"
    }

    @ToolbarContentBuilder private var tools: some ToolbarContent {
        if library.opened != nil {
            ToolbarItem(placement: .navigation) {
                Button("一覧に戻る", systemImage: "chevron.left") { library.opened = nil }.help("一覧に戻る")
            }
        } else {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("縮小", systemImage: "minus") { library.resize(by: -1) }.help("写真を小さく").disabled(!library.canResize(by: -1))
                Button("拡大", systemImage: "plus") { library.resize(by: 1) }.help("写真を大きく").disabled(!library.canResize(by: 1))
            }
        }
    }
}

private struct Sidebar: View {
    let library: Library

    var body: some View {
        List(selection: Binding(get: { library.place }, set: { if let place = $0 { library.go(to: place) } })) {
            Label("ライブラリ", systemImage: "photo.on.rectangle").tag(Place.all)
            Label("動画", systemImage: "video").tag(Place.videos)
            Section("年") {
                ForEach(library.years, id: \.year) { year in
                    DisclosureGroup {
                        ForEach(year.folders, id: \.self) { folder in
                            Label(folder, systemImage: "rectangle.stack").help(folder).tag(Place.folder(year: year.year, name: folder))
                        }
                    } label: {
                        Label(year.year, systemImage: "calendar").tag(Place.year(year.year))
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            if let activity = library.activity {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text(activity).font(.caption).monospacedDigit().foregroundStyle(.secondary).lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 8)
            }
        }
    }
}
