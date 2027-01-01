import Foundation
import MapKit

/// Names of a place in Japanese and English, from Apple's maps. Only the coordinates are sent.
enum PlaceNames {
    /// Photos taken within about 100 m of each other share a name, and one question.
    static func key(_ item: MediaItem) -> String? {
        guard let latitude = item.latitude, let longitude = item.longitude else { return nil }
        return String(format: "%.3f,%.3f", latitude, longitude)
    }

    static func names(latitude: Double, longitude: Double) async throws -> [String] {
        var names: [String] = []
        for language in ["ja_JP", "en_US"] {
            guard let request = MKReverseGeocodingRequest(location: CLLocation(latitude: latitude, longitude: longitude)) else { return [] }
            request.preferredLocale = Locale(identifier: language)
            do {
                names += parts(of: try await request.mapItems.first?.address?.fullAddress ?? "")
            } catch let error as MKError where error.code == .placemarkNotFound {
                // In the middle of the sea there is no name, and there will be none the next time.
                continue
            }
        }
        return names.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    /// "清水寺, 〒605-0862, 京都府京都市東山区, 清水1丁目317" without the postcode and house numbers.
    static func parts(of address: String) -> [String] {
        address.split { ",\n".contains($0) }.compactMap { part in
            let part = part.trimmingCharacters(in: .whitespaces)
            if part.hasPrefix("〒") { return nil }
            // "1丁目317", "1-Chōme", "Japan 605-0862", and "75007 Paris" and "5 Avenue" at the front.
            let name = part.replacing(#/\s*\d+-Chōme.*$/#, with: "").replacing(#/\d+(丁目|番|号).*$/#, with: "")
                .replacing(#/^[\d-]+\s+/#, with: "").replacing(#/\s*[\d-]+$/#, with: "").trimmingCharacters(in: .whitespaces)
            return name.contains(where: \.isLetter) ? name : nil
        }
    }
}
