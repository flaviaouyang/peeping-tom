import Foundation
import SwiftUI

/// Who sits in the armchair.
enum SceneCharacter: String, CaseIterable, Identifiable {
    case tom, academic, homebody, neighbour

    var id: Self { self }

    /// The name shown in Settings.
    var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
}

/// What the character holds.
enum SceneActivity: String, CaseIterable, Identifiable {
    case newspaper, book, mug, cat, laptop

    var id: Self { self }

    /// The name shown in Settings.
    var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
}

/// The approved reading-room art as colour-role grids, generated from the design's frames
/// (`dev/designs/build-spec/scene-art.cjs`); one cell is one point.
struct SceneArt: Decodable {
    let width: Int
    let height: Int
    let back: [Layer]
    let sky: [Layer]
    let trigger: Layer
    let middle: [Layer]
    let characters: [String: Pose]
    let armrest: Layer
    let activities: [String: Pose]

    /// One drawing at a place in the scene, as rows of role letters ("." is empty).
    struct Layer: Decodable {
        let x: Int
        let y: Int
        let rows: [String]
    }

    /// A drawing reading, and looking up.
    struct Pose: Decodable {
        let idle: Layer
        let peek: Layer
    }

    /// The bundled art, or `nil` if the resource is missing or unreadable.
    static let bundled: SceneArt? = resourceFolder("SceneArt")
        .flatMap { try? Data(contentsOf: $0.appending(path: "scene.json")) }
        .flatMap { try? JSONDecoder().decode(SceneArt.self, from: $0) }
}

/// A layer turned into one path per colour, built once, in scene points.
struct PaintedLayer {
    /// Paths by role letter: i ink, p paper, l light, h the window sky.
    let paths: [(role: Character, path: Path)]

    init(_ layer: SceneArt.Layer) {
        var byRole: [Character: Path] = [:]
        for (row, line) in layer.rows.enumerated() {
            var column = 0
            var runStart = 0
            var runRole: Character = "."
            for cell in line + "." {
                if cell != runRole {
                    if runRole != "." {
                        byRole[runRole, default: Path()].addRect(
                            CGRect(x: layer.x + runStart, y: layer.y + row, width: column - runStart, height: 1))
                    }
                    runRole = cell
                    runStart = column
                }
                column += 1
            }
        }
        paths = byRole.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }

    func draw(in context: GraphicsContext) {
        for (role, path) in paths {
            context.fill(path, with: .color(Self.color(role)))
        }
    }

    private static func color(_ role: Character) -> Color {
        switch role {
        case "p": Theme.ground
        case "l": Theme.glow
        case "h": Theme.sky
        default: Theme.ink
        }
    }
}

/// The painted scene, ready to draw: built once from the bundled art.
@MainActor
final class PaintedScene {
    static let shared = SceneArt.bundled.map { PaintedScene($0) }

    let size: CGSize
    let back: [PaintedLayer]
    let sky: [PaintedLayer]
    let trigger: PaintedLayer
    let middle: [PaintedLayer]
    let characters: [SceneCharacter: (idle: PaintedLayer, peek: PaintedLayer)]
    let armrest: PaintedLayer
    let activities: [SceneActivity: (idle: PaintedLayer, peek: PaintedLayer)]

    private init(_ art: SceneArt) {
        size = CGSize(width: art.width, height: art.height)
        back = art.back.map(PaintedLayer.init)
        sky = art.sky.map(PaintedLayer.init)
        trigger = PaintedLayer(art.trigger)
        middle = art.middle.map(PaintedLayer.init)
        armrest = PaintedLayer(art.armrest)
        characters = Dictionary(
            uniqueKeysWithValues: SceneCharacter.allCases.compactMap { character in
                art.characters[character.rawValue].map { (character, (PaintedLayer($0.idle), PaintedLayer($0.peek))) }
            })
        activities = Dictionary(
            uniqueKeysWithValues: SceneActivity.allCases.compactMap { activity in
                art.activities[activity.rawValue].map { (activity, (PaintedLayer($0.idle), PaintedLayer($0.peek))) }
            })
    }
}

/// What the scene shows at one moment of its loop.
struct SceneMoment: Equatable {
    /// Whether the window across the street is lit.
    var isLit = false
    /// Whether the character looks up from the activity.
    var isPeeking = false
    /// How far the cloud has drifted, as an index into the sky frames (0 to 9).
    var cloudStep = 0

    /// The approved loop: every 8 seconds a window lights at 20%, the character looks up at 27% and back down
    /// at 60%, and the light goes out at 80%. The cloud drifts nine steps over 15 seconds, then back.
    ///
    /// - Parameter seconds: Time since any fixed reference.
    /// - Returns: The moment.
    static func at(_ seconds: TimeInterval) -> SceneMoment {
        let loop = seconds.truncatingRemainder(dividingBy: 8) / 8
        let cloudCycle = Int(seconds / 15)
        let cloudProgress = seconds.truncatingRemainder(dividingBy: 15) / 15
        let step = Int(9 * cloudProgress)
        return SceneMoment(
            isLit: (0.2..<0.8).contains(loop),
            isPeeking: (0.27..<0.6).contains(loop),
            cloudStep: cloudCycle.isMultiple(of: 2) ? step : 9 - step
        )
    }
}

/// The live reading room above the schedule. Still under Reduce Motion: reading, lamp off across the street.
struct ReadingRoomView: View {
    var character: SceneCharacter = .tom
    var activity: SceneActivity = .newspaper
    /// A fixed moment instead of the loop, for snapshots and previews.
    var moment: SceneMoment?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let scene = PaintedScene.shared {
            Group {
                if let moment {
                    canvas(scene, moment)
                } else if reduceMotion {
                    canvas(scene, SceneMoment())
                } else {
                    TimelineView(.periodic(from: .now, by: 0.1)) { context in
                        canvas(scene, .at(context.date.timeIntervalSinceReferenceDate))
                    }
                }
            }
            .frame(width: scene.size.width, height: scene.size.height)
            .accessibilityElement()
            .accessibilityLabel("\(character.title) reading in an armchair by the window")
        }
    }

    private func canvas(_ scene: PaintedScene, _ moment: SceneMoment) -> some View {
        Canvas { context, _ in
            scene.back.forEach { $0.draw(in: context) }
            if scene.sky.indices.contains(moment.cloudStep) { scene.sky[moment.cloudStep].draw(in: context) }
            if moment.isLit { scene.trigger.draw(in: context) }
            scene.middle.forEach { $0.draw(in: context) }
            if let figure = scene.characters[character] {
                (moment.isPeeking ? figure.peek : figure.idle).draw(in: context)
            }
            scene.armrest.draw(in: context)
            if let held = scene.activities[activity] {
                (moment.isPeeking ? held.peek : held.idle).draw(in: context)
            }
        }
    }
}
