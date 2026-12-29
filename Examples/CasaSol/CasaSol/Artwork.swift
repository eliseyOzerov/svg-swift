import Foundation
import SwiftSVG

enum Room: String, CaseIterable {
    case living, bedroom, kitchen, bath, hall

    var name: String {
        switch self {
        case .living: "Living room"
        case .bedroom: "Bedroom"
        case .kitchen: "Kitchen"
        case .bath: "Bathroom"
        case .hall: "Hall"
        }
    }

    var area: String {
        switch self {
        case .living: "23.6 m²"
        case .bedroom: "18.4 m²"
        case .kitchen: "12.9 m²"
        case .bath: "8.6 m²"
        case .hall: "3.7 m²"
        }
    }
}

enum Artwork {
    static let home = load("Home")
    static let coast = load("Coast")
    static let villa = load("Villa")
    static let garden = load("Garden")
    static let plants = load("Plants")
    static let sun = load("Sun")
    static let west = load("RoofWest")
    static let east = load("RoofEast")
    static let floor = load("Floor")

    private static func load(_ name: String) -> SVGDocument {
        guard let url = Bundle.main.url(forResource: name, withExtension: "svg"),
              let data = try? Data(contentsOf: url),
              let document = SVGParser().parse(data) else {
            preconditionFailure("Missing or invalid bundled art: \(name).svg")
        }
        return document
    }

    // Work on value copies, so deselecting a room restores the original art.
    static func plan(highlighting room: Room?) -> SVGDocument {
        guard let room else { return floor }
        return floor.modifyingElement(id: room.rawValue) { element in
            element.modifyingAttributes {
                $0.fill = .color(Color(0.20, 0.88, 0.79))
                $0.stroke = .color(Color(0.01, 0.54, 0.50))
                $0.strokeWidth = 3
            }
        }
    }

    static func icon(press: Double, growth: Double) -> SVGDocument {
        home.modifyingElement(id: "outline") { element in
            element.modifyingAttributes {
                $0.strokeWidth = (2.1 + 1.6 * press) / (1 + growth * 4)
                $0.stroke = .color(Color(0.76 - 0.44 * press, 0.82 + 0.07 * press, 0.86 - 0.03 * press))
                $0.fill = .color(Color(0.32, 0.89, 0.83, 0.12 * press))
            }
        }.modifyingElement(id: "disc") { element in
            element.modifyingAttributes { $0.opacity = 1 - growth }
        }.modifyingElement(id: "window") { element in
            element.modifyingAttributes { $0.opacity = press }
        }
    }
}
