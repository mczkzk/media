import MediaLibrary
import SwiftUI

@main
struct MediaApp: App {
    @State private var library = Library()

    var body: some Scene {
        Window("Media", id: "main") {
            MainView(library: library)
                .task { await library.load() }
                .task { await Measure.runIfAsked(library) }
        }
        .defaultSize(width: 1400, height: 900)
        .commands {
            SidebarCommands()
            CommandGroup(before: .sidebar) {
                Button("拡大") { library.resize(by: 1) }.keyboardShortcut("+").disabled(!library.canResize(by: 1))
                Button("縮小") { library.resize(by: -1) }.keyboardShortcut("-").disabled(!library.canResize(by: -1))
                Divider()
            }
        }
    }
}

/// Laid out as Apple's Photos is: places on the left, the photos without any frame on the right.
struct MainView: View {
    let library: Library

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
        .frame(minWidth: 700, minHeight: 450)
    }

    @ViewBuilder private var detail: some View {
        if let problem = library.problem {
            ContentUnavailableView("写真を読み込めません", systemImage: "photo.badge.exclamationmark", description: Text(problem))
        } else if let media = library.media {
            ZStack {
                // Stays below the open photo, so that going back finds it as it was.
                GridView(library: library, media: media, sections: library.sections, side: library.side)
                if let index = library.opened { ViewerView(library: library, media: media, index: index) }
            }
        } else {
            ProgressView()
        }
    }

    private var openedItem: MediaItem? { library.opened.map { library.items[$0] } }

    private var title: String { openedItem.map { Dates.moment($0) } ?? library.place.name }

    private var subtitle: String {
        if let item = openedItem, let index = library.opened { return "\(item.filename)  \(index + 1) / \(library.items.count)" }
        return library.period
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
    }
}
