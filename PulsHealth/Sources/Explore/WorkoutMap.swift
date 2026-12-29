import CoreLocation
import MapKit
import PulsHealthSync
import SwiftUI

/// A workout's route on Apple's map, from a green to a red dot. Loading it asks
/// Apple for the map of that area; the route itself is drawn on the iPhone.
struct WorkoutMap: View {
    let segments: [[RoutePoint]]
    var interactive = false

    var body: some View {
        let lines = segments.map(Self.thinned)
        Map(initialPosition: .rect(Self.area(lines)), interactionModes: interactive ? .all : []) {
            ForEach(lines.indices, id: \.self) { index in
                // White under the colour: it stands out from roads and water alike.
                MapPolyline(coordinates: lines[index])
                    .stroke(.white, style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
            }
            ForEach(lines.indices, id: \.self) { index in
                MapPolyline(coordinates: lines[index])
                    .stroke(HealthTypeDescriptor.Group.workouts.color, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            }
            if let start = lines.first?.first, let end = lines.last?.last {
                // Back where it began: the start shows as a ring around the end.
                let area = Self.area(lines), apart = MKMapPoint(start).distance(to: MKMapPoint(end))
                let isLoop = apart * MKMapPointsPerMeterAtLatitude(start.latitude) < max(area.width, area.height) * 0.04
                if !isLoop { Annotation("", coordinate: start) { dot(.green, size: 14) } }
                Annotation("", coordinate: end) {
                    // One mark, not two: the map draws two at one place in any order.
                    ZStack {
                        if isLoop { dot(.green, size: 24) }
                        dot(.red, size: 14)
                    }
                }
            }
        }
        .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
        .accessibilityElement(children: interactive ? .contain : .ignore)
        .accessibilityLabel("Route of the workout, from a green to a red dot")
    }

    private func dot(_ color: Color, size: CGFloat) -> some View {
        Circle().fill(color).stroke(.white, lineWidth: 2.5).frame(width: size, height: size)
    }

    /// A point a second is more than a phone can show; the files keep them all.
    private static func thinned(_ points: [RoutePoint]) -> [CLLocationCoordinate2D] {
        let step = max(1, points.count / 1_500)
        return points.enumerated()
            .filter { $0.offset % step == 0 || $0.offset == points.count - 1 }
            .map { CLLocationCoordinate2D(latitude: $0.element.lat, longitude: $0.element.lon) }
    }

    private static func area(_ lines: [[CLLocationCoordinate2D]]) -> MKMapRect {
        let route = lines.joined().reduce(MKMapRect.null) { area, point in
            area.union(MKMapRect(origin: MKMapPoint(point), size: MKMapSize(width: 0, height: 0)))
        }
        // At least some 300 m across, or a workout on the spot fills the screen
        // with one crossing.
        let least = 300 * MKMapPointsPerMeterAtLatitude(MKMapPoint(x: route.midX, y: route.midY).coordinate.latitude)
        let width = max(route.width * 1.2, least), height = max(route.height * 1.2, least)
        return MKMapRect(x: route.midX - width / 2, y: route.midY - height / 2, width: width, height: height)
    }
}

/// The map alone, to move and zoom.
struct WorkoutMapPage: View {
    let title: String
    let segments: [[RoutePoint]]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            WorkoutMap(segments: segments, interactive: true)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                }
        }
    }
}

enum WorkoutPlace {
    /// The town a route starts in, from Apple. Asked with the start rounded to
    /// about a kilometer: enough for a town, and no address.
    static func name(of route: [RoutePoint]) async -> String? {
        guard let start = route.first else { return nil }
        func rounded(_ degrees: Double) -> Double { (degrees * 100).rounded() / 100 }
        let places = try? await CLGeocoder().reverseGeocodeLocation(
            CLLocation(latitude: rounded(start.lat), longitude: rounded(start.lon)), preferredLocale: AppLanguage.locale)
        guard let place = places?.first else { return nil }
        let parts = [place.locality ?? place.subAdministrativeArea, place.administrativeArea].compactMap { $0 }
        guard let town = parts.first else { return place.country }
        return parts.count > 1 && parts[1] != town ? "\(town), \(parts[1])" : town
    }
}
