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
                Button("キャッシュを消去…") { clearCache(library) }.disabled(!library.hasPhotos || library.isScanning)
                Button("写真の中身を調べ直す…") { learnAgain(library) }.disabled(!library.hasPhotos)
            }
            CommandGroup(after: .textEditing) {
                Button("検索") { library.isSearching = true }.keyboardShortcut("f").disabled(!library.hasPhotos)
            }
            CommandGroup(before: .sidebar) {
                OrderPicker(library: library).disabled(!library.hasPhotos)
                Divider()
                Button(library.scrollsSlowly ? "スクロールを止める" : "ゆっくりスクロール") { library.scrollsSlowly.toggle() }.disabled(!library.canScrollSlowly)
                Menu("スクロールの速さ") { SpeedPicker(library: library) }
                Button("走馬灯") { Task { await Lantern.start(library) } }.keyboardShortcut("l").disabled(!library.canLight)
                Divider()
                Button("拡大") { library.resize(by: 1) }.keyboardShortcut("+").disabled(!library.canResize(by: 1))
                Button("縮小") { library.resize(by: -1) }.keyboardShortcut("-").disabled(!library.canResize(by: -1))
                Divider()
                Button(library.showsInfo ? "情報を隠す" : "情報を表示") { library.showsInfo.toggle() }.keyboardShortcut("i").disabled(library.opened == nil)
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
private func clearCache(_ library: Library) {
    let alert = NSAlert()
    alert.messageText = "キャッシュを消去しますか？"
    alert.informativeText = "サムネイルを消し、すべてのファイルの日時などを読み直します。サムネイルは次に表示するときに作り直すので、しばらくは表示が遅くなります。元の写真、タグ、地名、フォルダのカバーは消えません。"
    alert.addButton(withTitle: "消去")
    alert.addButton(withTitle: "キャンセル")
    if alert.runModal() == .alertFirstButtonReturn { library.clearCache() }
}

/// The same choice in the menu bar and the toolbar.
private struct OrderPicker: View {
    let library: Library

    var body: some View {
        Picker("並び順", selection: Binding(get: { library.oldestFirst }, set: { library.sort(oldestFirst: $0) })) {
            Text("新しい順").tag(false)
            Text("古い順").tag(true)
        }
        .pickerStyle(.inline)
    }
}

private struct SpeedPicker: View {
    let library: Library

    var body: some View {
        Picker("スクロールの速さ", selection: Binding(get: { library.scrollSpeed }, set: { library.scroll(at: $0) })) {
            ForEach(ScrollSpeed.allCases, id: \.self) { Text($0.name) }
        }
        .pickerStyle(.inline)
    }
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
        if let media = library.media, let thumbnails = library.thumbnails, library.hasPhotos {
            ZStack {
                // Stays below the open photo, so that going back finds it as it was.
                VStack(spacing: 0) {
                    let subfolders = library.subfolders
                    if !subfolders.isEmpty { SubfolderRow(library: library, thumbnails: thumbnails, folders: subfolders).id(library.place) }
                    GridView(library: library, thumbnails: thumbnails, revision: library.revision, side: library.side,
                             speed: library.scrollsSlowly && library.canScrollSlowly ? library.scrollSpeed : nil).id(media)
                        .overlay(alignment: .trailing) { Scrubber(scrub: library.scrub).frame(width: ScrubberView.width) }
                }
                if library.showsCards { FolderCards(library: library, thumbnails: thumbnails) }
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
        let count = "\(library.items.count.formatted())件"
        return library.query.isEmpty ? "\(library.period)  \(count)" : "「\(library.query)」 \(count)"
    }

    @ToolbarContentBuilder private var tools: some ToolbarContent {
        if library.opened != nil {
            ToolbarItem(placement: .navigation) {
                Button("一覧に戻る", systemImage: "chevron.left") { library.opened = nil }.help("一覧に戻る")
            }
            ToolbarItemGroup(placement: .primaryAction) {
                CoverButton(library: library)
                Button("情報", systemImage: library.showsInfo ? "info.circle.fill" : "info.circle") { library.showsInfo.toggle() }.help("情報")
            }
        } else {
            if case .folder = library.place {
                ToolbarItem(placement: .navigation) {
                    Button("上のフォルダに戻る", systemImage: "chevron.left") { library.goUp() }.help("上のフォルダに戻る")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button("走馬灯", systemImage: "flame") { Task { await Lantern.start(library) } }.help("走馬灯").disabled(!library.canLight)
            }
            ToolbarSpacer(.fixed, placement: .primaryAction)
            if !library.showsCards {
                ToolbarItem(placement: .primaryAction) {
                    let name = library.scrollsSlowly ? "スクロールを止める" : "ゆっくりスクロール"
                    // The speeds are only in the menu bar, as their arrow would stand right beside these two.
                    Button(name, systemImage: library.scrollsSlowly ? "pause.fill" : "chevron.down.2") { library.scrollsSlowly.toggle() }
                        .help("\(name) (スペースキー)").disabled(!library.canScrollSlowly)
                }
                // Without these the system puts all of them into one capsule, as if they belonged together.
                ToolbarSpacer(.fixed, placement: .primaryAction)
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button("縮小", systemImage: "minus") { library.resize(by: -1) }.help("小さく表示").disabled(!library.canResize(by: -1))
                Button("拡大", systemImage: "plus") { library.resize(by: 1) }.help("大きく表示").disabled(!library.canResize(by: 1))
            }
            ToolbarSpacer(.fixed, placement: .primaryAction)
            ToolbarItem(placement: .primaryAction) {
                Menu("並び順", systemImage: "arrow.up.arrow.down") { OrderPicker(library: library) }
                    // Its arrow would stand right beside the two of the symbol.
                    .menuIndicator(.hidden)
                    .id(library.oldestFirst).help("並び順").disabled(!library.hasPhotos)
            }
        }
    }
}

/// A view of its own, so that turning to the next photo does not build the whole toolbar anew.
private struct CoverButton: View {
    let library: Library

    var body: some View {
        let item = library.opened.map { library.items[$0] }, isCover = item.map(library.isCover) ?? false
        let name = isCover ? "フォルダのカバーから外す" : "フォルダのカバーにする"
        Button(name, systemImage: isCover ? "checkmark.rectangle.stack.fill" : "rectangle.stack.badge.plus") { if let item { library.toggleCover(item) } }
            .help(name).disabled(item.flatMap(Folder.path) == nil)
    }
}

private struct Sidebar: View {
    let library: Library

    var body: some View {
        // Below the list and not over it, where the rows would show through the text.
        VStack(spacing: 0) {
            List(selection: Binding(get: { library.place }, set: { if let place = $0 { library.go(to: place) } })) {
                Label("ライブラリ", systemImage: "photo.on.rectangle").tag(Place.all)
                Label("動画", systemImage: "video").tag(Place.videos)
                Label("フォルダ", systemImage: "rectangle.stack").tag(Place.folders)
                Section("年") {
                    ForEach(library.years, id: \.year) { year in
                        DisclosureGroup {
                            ForEach(year.folders) { FolderRow(folder: $0) }
                        } label: {
                            Label(year.year, systemImage: "calendar").tag(Place.year(year.year))
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            if let activity = library.activity {
                Divider()
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text(activity).font(.caption).monospacedDigit().foregroundStyle(.secondary).lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 8)
            }
        }
    }
}

private struct FolderRow: View {
    let folder: Folder

    var body: some View {
        if folder.children.isEmpty {
            label
        } else {
            DisclosureGroup { ForEach(folder.children) { FolderRow(folder: $0) } } label: { label }
        }
    }

    private var label: some View { Label(folder.name, systemImage: "rectangle.stack").help(folder.name).tag(Place.folder(folder.path)) }
}
