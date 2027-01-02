import MediaLibrary
import SwiftUI

/// All folders as cards, under their year.
struct FolderCards: View {
    let library: Library
    let thumbnails: Thumbnails
    @State private var sight = Sight()
    @State private var scrub = Scrub()

    var body: some View {
        let width = library.cardWidth
        ScrollViewReader { reader in
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: width, maximum: width * 1.5), spacing: 20, alignment: .top)], alignment: .leading, spacing: 20) {
                    ForEach(library.years, id: \.year) { year in
                        if !year.folders.isEmpty {
                            Section {
                                ForEach(year.folders) { FolderCard(library: library, thumbnails: thumbnails, folder: $0) }
                            } header: {
                                Text(year.year).font(.system(size: 20, weight: .semibold)).padding(.top, 8)
                            }
                        }
                    }
                }
                .scrollTargetLayout()
                .padding(20)
            }
            .onScrollTargetVisibilityChange(idType: String.self, threshold: 0.5) {
                sight.folders = Set($0)
                scrub.moved()
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { sight.width = $0 }
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top < 1 } action: { sight.isAtTop = $1 }
            // The folder in the middle stays there. At the very top nothing moves, or the first year would go out of sight.
            .onChange(of: width) {
                let seen = library.years.flatMap(\.folders).map(\.id).filter(sight.folders.contains)
                guard !seen.isEmpty, !sight.isAtTop else { return }
                let middle = seen[seen.count / 2]
                Task {
                    // Only once the cards have their new places. The second time corrects what was a guess for cards not drawn yet.
                    for _ in 0..<2 {
                        try? await Task.sleep(for: .milliseconds(20))
                        reader.scrollTo(middle, anchor: .leading)
                    }
                }
            }
            // Coming back from a folder, its card is in sight again.
            .onAppear {
                if let last = library.lastFolder { reader.scrollTo(last, anchor: .center) }
                scrub.timeline = {
                    let rows = rows
                    guard library.opened == nil, Set(rows.map(\.year)).count > 1 else { return nil }
                    return Timeline(stops: rows.map { .init(at: $0.at, year: $0.year) })
                }
                scrub.place = { rows.first { !$0.folders.isDisjoint(with: sight.folders) }?.at ?? 0 }
                scrub.move = { move(to: $0, with: reader) }
            }
            .overlay(alignment: .trailing) { Scrubber(scrub: scrub).frame(width: ScrubberView.width) }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    /// The rows of cards and about where each one is. Cards not drawn yet have no place to ask for.
    private var rows: [(at: Double, year: String, target: String, folders: Set<String>)] {
        let columns = max(1, Int((sight.width - 20) / (library.cardWidth + 20)))
        var found: [(at: Double, year: String, target: String, folders: Set<String>)] = [], height = 0.0
        for year in library.years where !year.folders.isEmpty {
            for first in stride(from: 0, to: year.folders.count, by: columns) {
                let folders = year.folders[first..<min(first + columns, year.folders.count)].map(\.id)
                // The first row goes by the name of the year, which stands above it and takes about a quarter of a row.
                found.append((height, year.year, first == 0 ? year.year : folders[0], Set(folders)))
                height += first == 0 ? 1.25 : 1
            }
        }
        let last = max(1, found.last?.at ?? 1)
        return found.map { ($0.at / last, $0.year, $0.target, $0.folders) }
    }

    private func move(to place: Double, with reader: ScrollViewProxy) {
        guard let row = rows.last(where: { $0.at <= place + 1e-9 }) else { return }
        sight.moving?.cancel()
        sight.moving = Task {
            // The second time corrects what was a guess for cards not drawn yet.
            for _ in 0..<2 {
                reader.scrollTo(row.target, anchor: .top)
                try? await Task.sleep(for: .milliseconds(50))
                guard !Task.isCancelled else { return }
            }
        }
    }
}

/// What is in sight while scrolling. A class, so that noting it does not draw the cards again.
private final class Sight {
    var folders: Set<String> = []
    var isAtTop = true
    var width: CGFloat = 0
    var moving: Task<Void, Never>?
}

/// The folders within the one that is shown, above its photos.
struct SubfolderRow: View {
    let library: Library
    let thumbnails: Thumbnails
    let folders: [Folder]

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 14) {
                ForEach(folders) { FolderCard(library: library, thumbnails: thumbnails, folder: $0).frame(width: 120) }
            }
            .padding(.horizontal, 12)
        }
        .frame(height: 172)
        .padding(.top, 8)
    }
}

private struct FolderCard: View {
    let library: Library
    let thumbnails: Thumbnails
    let folder: Folder

    var body: some View {
        Button { library.go(to: .folder(folder.path)) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Cover(item: folder.cover, thumbnails: thumbnails).clipShape(.rect(cornerRadius: 10)).padding(.bottom, 4)
                Text(folder.name).font(.callout).lineLimit(1).truncationMode(.middle)
                Text("\(folder.count)件").font(.caption).foregroundStyle(.secondary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(folder.name)
    }
}

private struct Cover: View {
    /// What has to be read anew: also when the same file has been changed.
    private struct Wish: Equatable {
        let item: MediaItem
        let width: CGFloat
    }

    let item: MediaItem
    let thumbnails: Thumbnails
    @Environment(\.displayScale) private var scale
    @State private var image: CGImage?
    @State private var width: CGFloat = 0

    var body: some View {
        let pixels = width * scale
        Color(nsColor: .quaternarySystemFill)
            .aspectRatio(1, contentMode: .fit)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .overlay { if let image = image ?? thumbnails.ready(item) { Image(decorative: image, scale: 1).resizable().scaledToFill() } }
            .clipped()
            .task(id: Wish(item: item, width: pixels)) {
                if let fine = thumbnails.readyFine(item, shorter: pixels) { return image = fine }
                let thumbnail = await thumbnails.image(of: item)
                guard !Task.isCancelled else { return }
                image = thumbnail
                if let fine = await thumbnails.fine(item, shorter: pixels) { image = fine }
            }
    }
}
