import MapKit
import MediaLibrary
import SwiftUI

/// What is known about the open photo, beside it.
struct InfoPanel: View {
    let library: Library
    let media: URL
    let item: MediaItem
    @State private var info = PhotoInfo()
    @State private var places: [String] = []
    @State private var tags: [String] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                row("calendar") {
                    Text(Dates.moment(item)).fontWeight(.medium)
                    if let changed = Dates.changed(item) { details(["更新 \(changed)"]) }
                }
                row(item.type == .image ? "photo" : "video") {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(item.filename).fontWeight(.medium)
                        // Beside the name and not the folder, as the Finder opens with this file selected.
                        Button("Finder で表示", systemImage: "folder") {
                            NSWorkspace.shared.activateFileViewerSelecting([media.appending(path: item.path)])
                        }
                        .labelStyle(.iconOnly).buttonStyle(.borderless).help("Finder で表示")
                    }
                    details([Folder.path(of: item) ?? item.year] + file)
                }
                if info.camera != nil || !camera.isEmpty {
                    row("camera") {
                        if let name = info.camera { Text(name).fontWeight(.medium) }
                        details(camera)
                    }
                }
                if let latitude = item.latitude, let longitude = item.longitude {
                    row("mappin.and.ellipse") {
                        // The names come from Apple little by little. Some places, such as the sea, never get one.
                        if places.isEmpty { Text(library.activity == nil ? "地名なし" : "地名を取得中").foregroundStyle(.secondary) } else { Text(places.joined(separator: "  ")).fontWeight(.medium) }
                        map(CLLocationCoordinate2D(latitude: latitude, longitude: longitude)).padding(.top, 4)
                    }
                } else {
                    // Said, so that nobody waits for a map to appear.
                    row("mappin.slash") { Text("位置情報なし").foregroundStyle(.secondary) }
                }
                if !tags.isEmpty {
                    row("tag") {
                        Chips {
                            ForEach(tags, id: \.self) { tag in
                                Button(tag) { library.searchEverywhere(for: tag) }
                                    .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.small).lineLimit(1).help("「\(tag)」で検索")
                            }
                        }
                    }
                }
            }
            .textSelection(.enabled)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task(id: item) {
            let (new, known) = (await PhotoInfo.read(item, in: media), await library.about(item))
            guard !Task.isCancelled else { return }
            (info, places, tags) = (new, known.places, known.tags)
        }
    }

    /// One kind of information: its sign on the left, what matters most in the first line.
    private func row(_ symbol: String, @ViewBuilder _ content: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).font(.system(size: 15)).foregroundStyle(.secondary).frame(width: 22)
            VStack(alignment: .leading, spacing: 4, content: content).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func details(_ lines: [String]) -> some View {
        ForEach(lines, id: \.self) { Text($0).font(.callout).foregroundStyle(.secondary) }
    }

    private var camera: [String] {
        let settings = [info.aperture.map { "ƒ\(number($0))" }, info.exposure.map { $0 < 0.5 ? "1/\(Int((1 / $0).rounded())) 秒" : "\(number($0)) 秒" },
                        info.focalLength.map { "\(number($0)) mm" }, info.iso.map { "ISO \($0)" }].compactMap { $0 }
        return [settings.isEmpty ? nil : settings.joined(separator: "  "), info.lens].compactMap { $0 }
    }

    private var file: [String] {
        var size: [String] = []
        if let width = info.width, let height = info.height {
            size.append("\(width) × \(height)")
            if item.type == .image { size.append("\(number(Double(width * height) / 1_000_000)) MP") }
        }
        if let bytes = item.size { size.append(Int64(bytes).formatted(.byteCount(style: .file))) }
        let film = [info.seconds.map { Duration.seconds($0).formatted(.time(pattern: $0 < 3600 ? .minuteSecond : .hourMinuteSecond)) },
                    info.codec, info.framesPerSecond.map { "\(number($0)) fps" }].compactMap { $0 }
        return [size, film].filter { !$0.isEmpty }.map { $0.joined(separator: "  ") }
    }

    private func number(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...1)).grouping(.never)) }

    private func map(_ place: CLLocationCoordinate2D) -> some View {
        Map(initialPosition: .region(MKCoordinateRegion(center: place, latitudinalMeters: 2000, longitudinalMeters: 2000))) {
            Marker("", coordinate: place)
        }
        .frame(height: 180).clipShape(.rect(cornerRadius: 10))
        // Made anew for another place, as it would otherwise stay where it is.
        .id("\(place.latitude),\(place.longitude)")
    }
}

/// Side by side, and on to the next line when there is no more room.
private struct Chips: Layout {
    private let gap: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 240
        return CGSize(width: width, height: places(subviews, width).map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, place) in zip(subviews, places(subviews, bounds.width)) {
            view.place(at: CGPoint(x: bounds.minX + place.minX, y: bounds.minY + place.minY), proposal: ProposedViewSize(place.size))
        }
    }

    private func places(_ subviews: Subviews, _ width: CGFloat) -> [CGRect] {
        var x: CGFloat = 0, y: CGFloat = 0, height: CGFloat = 0
        return subviews.map { view in
            var size = view.sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            if x > 0, x + size.width > width { (x, y, height) = (0, y + height + gap, 0) }
            defer { (x, height) = (x + size.width + gap, max(height, size.height)) }
            return CGRect(origin: CGPoint(x: x, y: y), size: size)
        }
    }
}
