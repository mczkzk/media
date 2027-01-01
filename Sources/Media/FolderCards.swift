import MediaLibrary
import SwiftUI

/// All folders as cards, under their year.
struct FolderCards: View {
    let library: Library
    let thumbnails: Thumbnails
    @State private var sight = Sight()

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
            .onScrollTargetVisibilityChange(idType: String.self, threshold: 0.5) { sight.folders = Set($0) }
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
            .onAppear { if let last = library.lastFolder { reader.scrollTo(last, anchor: .center) } }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

/// What is in sight while scrolling. A class, so that noting it does not draw the cards again.
private final class Sight {
    var folders: Set<String> = []
    var isAtTop = true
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
