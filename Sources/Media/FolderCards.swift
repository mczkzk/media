import MediaLibrary
import SwiftUI

/// All folders as cards, under their year.
struct FolderCards: View {
    let library: Library
    let thumbnails: Thumbnails

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 160, maximum: 240), spacing: 20, alignment: .top)], alignment: .leading, spacing: 20) {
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
                .padding(20)
            }
            // Coming back from a folder, its card is in sight again.
            .onAppear { if let last = library.lastFolder { reader.scrollTo(last, anchor: .center) } }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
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
    let item: MediaItem
    let thumbnails: Thumbnails
    @State private var image: CGImage?

    var body: some View {
        Color(nsColor: .quaternarySystemFill)
            .aspectRatio(1, contentMode: .fit)
            .overlay { if let image = image ?? thumbnails.ready(item) { Image(decorative: image, scale: 1).resizable().scaledToFill() } }
            .clipped()
            // Also when the same file has been changed.
            .task(id: item) { image = await thumbnails.image(of: item) }
    }
}
