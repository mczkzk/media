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
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(Dates.moment(item)).font(.headline)
                    HStack(spacing: 6) {
                        Text(item.filename).textSelection(.enabled)
                        Button("Finder で表示", systemImage: "arrow.up.forward.square") {
                            NSWorkspace.shared.activateFileViewerSelecting([media.appending(path: item.path)])
                        }
                        .labelStyle(.iconOnly).buttonStyle(.borderless).help("Finder で表示")
                    }
                    if let folder = Folder.path(of: item) { Text(folder).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
                }
                if !camera.isEmpty { group(camera) }
                if !file.isEmpty { group(file) }
                if let latitude = item.latitude, let longitude = item.longitude { map(CLLocationCoordinate2D(latitude: latitude, longitude: longitude)) }
                if !tags.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("タグ").font(.subheadline.weight(.semibold))
                        Chips {
                            ForEach(tags, id: \.self) { tag in
                                Button(tag) { library.searchEverywhere(for: tag) }
                                    .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.small).lineLimit(1).help("「\(tag)」で検索")
                            }
                        }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task(id: item) {
            let (new, known) = (await PhotoInfo.read(item, in: media), await library.about(item))
            guard !Task.isCancelled else { return }
            (info, places, tags) = (new, known.places, known.tags)
        }
    }

    private func group(_ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 4) { ForEach(lines, id: \.self) { Text($0) } }.font(.callout).textSelection(.enabled)
    }

    private var camera: [String] {
        let settings = [info.iso.map { "ISO \($0)" }, info.focalLength.map { "\(number($0)) mm" }, info.aperture.map { "ƒ\(number($0))" },
                        info.exposure.map { $0 < 0.5 ? "1/\(Int((1 / $0).rounded())) 秒" : "\(number($0)) 秒" }].compactMap { $0 }
        return [info.camera, info.lens, settings.isEmpty ? nil : settings.joined(separator: "  ")].compactMap { $0 }
    }

    private var file: [String] {
        var lines: [String] = []
        if let width = info.width, let height = info.height {
            let pixels = item.type == .image ? "  \(number(Double(width * height) / 1_000_000)) MP" : ""
            lines.append("\(width) × \(height)\(pixels)")
        }
        if let seconds = info.seconds { lines.append(Duration.seconds(seconds).formatted(.time(pattern: seconds < 3600 ? .minuteSecond : .hourMinuteSecond))) }
        let format = [info.codec, info.framesPerSecond.map { "\(number($0)) fps" }].compactMap { $0 }
        if !format.isEmpty { lines.append(format.joined(separator: "  ")) }
        if let size = item.size { lines.append(Int64(size).formatted(.byteCount(style: .file))) }
        return lines
    }

    private func number(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...1)).grouping(.never)) }

    private func map(_ place: CLLocationCoordinate2D) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Map(initialPosition: .region(MKCoordinateRegion(center: place, latitudinalMeters: 2000, longitudinalMeters: 2000))) {
                Marker("", coordinate: place)
            }
            .frame(height: 180).clipShape(.rect(cornerRadius: 10))
            // Made anew for another place, as it would otherwise stay where it is.
            .id("\(place.latitude),\(place.longitude)")
            if !places.isEmpty { Text(places.joined(separator: "  ")).font(.callout).textSelection(.enabled) }
        }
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
