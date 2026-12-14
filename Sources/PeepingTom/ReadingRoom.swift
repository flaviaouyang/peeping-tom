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
    /// The night treatment, from the approved frame Yf1LM9e_2_; see `dev/designs/build-spec/night-scene.md`.
    let night: Night

    /// What changes at night: the sky and lamp light, the inverted seat, the recolouring and the glow.
    struct Night: Decodable {
        /// Role names by letter: `readerInk`, `readerPaper`, `glow`, `haze`, `sky`, `dim` and `faint`.
        let roles: [String: String]
        /// The reader's ink share, over the reader's paper, of each mixed letter (`d` and `f`).
        let mix: [String: Double]
        /// Letter swaps for day layers: `dim` (back and side table) and `invert` (characters and activities).
        let recolor: [String: Recolor]
        let sky: Layer
        let lampLight: Layer
        let armchair: Layer
        let armrest: Layer
        let glow: Glow
        let halo: Halo

        /// A swap of role letters.
        struct Recolor: Decodable {
            let map: [String: String]
        }

        /// An elliptical radial glow behind the reader, in scene points.
        struct Glow: Decodable {
            let x: Double
            let y: Double
            let radiusX: Double
            let radiusY: Double
            /// The reader's ink share, over the reader's paper, at the centre.
            let centre: Double
        }

        /// A soft light outline around the reader and the seat.
        struct Halo: Decodable {
            /// The blur's standard deviation in points.
            let blur: Double
            let opacity: Double
        }
    }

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
    /// Paths by role letter: by day i ink, p paper, l light, h the window sky; at night also d dim, f faint, s sky.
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

    /// Fills each role's path in its colour.
    ///
    /// - Parameters:
    ///   - context: Where to draw, in scene points.
    ///   - colors: Colour by role letter; the day roles unless given.
    ///   - swap: Letters to draw as other letters, such as `i` as `d` to dim a layer.
    func draw(
        in context: GraphicsContext, colors: [Character: Color] = Self.dayColors, swap: [Character: Character] = [:]
    ) {
        for (role, path) in paths {
            context.fill(path, with: .color(colors[swap[role] ?? role] ?? Theme.ink))
        }
    }

    /// The day roles: ink, paper (the page colour), light and the window's sky.
    static let dayColors: [Character: Color] = ["i": Theme.ink, "p": Theme.ground, "l": Theme.glow, "h": Theme.sky]
}

/// The night treatment, ready to draw: built once from the bundled art.
struct PaintedNight {
    let sky: PaintedLayer
    let lampLight: PaintedLayer
    let armchair: PaintedLayer
    let armrest: PaintedLayer
    /// Colour by night role letter, from the dark palette.
    let colors: [Character: Color]
    /// Dims the back layers and the side table.
    let dim: [Character: Character]
    /// Inverts the characters and activities.
    let invert: [Character: Character]
    let glow: SceneArt.Night.Glow
    /// The glow's fill, over a unit square scaled to the glow's radii: the centre colour out to the paper.
    let glowShading: GraphicsContext.Shading
    let halo: SceneArt.Night.Halo
    /// The halo's colour: the reader's ink at the halo's opacity.
    let haloColor: Color

    init(_ night: SceneArt.Night) {
        sky = PaintedLayer(night.sky)
        lampLight = PaintedLayer(night.lampLight)
        armchair = PaintedLayer(night.armchair)
        armrest = PaintedLayer(night.armrest)
        let named: [String: Color] = [
            "readerInk": Theme.readerInk, "readerPaper": Theme.readerPaper, "glow": Theme.glow, "haze": Theme.haze,
            "sky": Theme.sky,
        ]
        colors = Dictionary(
            uniqueKeysWithValues: night.roles.compactMap { letter, role in
                guard let key = letter.first else { return nil }
                guard let color = night.mix[letter].map(Theme.readerMix) ?? named[role] else { return nil }
                return (key, color)
            })
        func letters(_ name: String) -> [Character: Character] {
            Dictionary(
                uniqueKeysWithValues: (night.recolor[name]?.map ?? [:]).compactMap { from, to in
                    from.first.flatMap { key in to.first.map { (key, $0) } }
                })
        }
        dim = letters("dim")
        invert = letters("invert")
        glow = night.glow
        // A shape style, since GraphicsContext's own AnyGradient shading needs the macOS 27 SDK.
        glowShading = .style(
            .radialGradient(
                Gradient(colors: [Theme.readerMix(night.glow.centre), Theme.readerPaper]).colorSpace(.perceptual),
                startRadius: 0, endRadius: 1))
        halo = night.halo
        haloColor = Theme.readerInk.opacity(night.halo.opacity)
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
    let night: PaintedNight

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
        night = PaintedNight(art.night)
    }
}

/// What the scene shows at one moment of its loop.
struct SceneMoment: Equatable {
    /// Whether the window across the street is lit.
    var isLit = false
    /// Whether the character looks up from the activity.
    var isPeeking = false
    /// How far the cloud has drifted, as an index into the sky frames (0 to 9). The night sky has no cloud.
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

/// The live reading room above the schedule: by day in the light appearance, by night in the dark one. Still under
/// Reduce Motion: reading, lamp off across the street.
struct ReadingRoomView: View {
    var character: SceneCharacter = .tom
    var activity: SceneActivity = .newspaper
    /// A fixed moment instead of the loop, for snapshots and previews.
    var moment: SceneMoment?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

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

    /// The scene at one moment, redrawn only when what it shows changes, not on every tick of the loop.
    private func canvas(_ scene: PaintedScene, _ moment: SceneMoment) -> some View {
        let isNight = colorScheme == .dark
        // The night sky has no cloud, so cloud steps don't redraw it.
        let shown = isNight ? SceneMoment(isLit: moment.isLit, isPeeking: moment.isPeeking) : moment
        return SceneCanvas(
            scene: scene, moment: shown, character: character, activity: activity, isNight: isNight
        )
        .equatable()
    }
}

/// The reading room drawn at one moment, by day or by night.
struct SceneCanvas: View, Equatable {
    let scene: PaintedScene
    let moment: SceneMoment
    let character: SceneCharacter
    let activity: SceneActivity
    let isNight: Bool

    nonisolated static func == (lhs: SceneCanvas, rhs: SceneCanvas) -> Bool {
        lhs.scene === rhs.scene && lhs.moment == rhs.moment && lhs.character == rhs.character
            && lhs.activity == rhs.activity && lhs.isNight == rhs.isNight
    }

    var body: some View {
        Canvas { context, _ in
            if isNight {
                drawNight(in: context)
                return
            }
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

    /// A square from -1 to 1, which the glow's radii scale into its ellipse.
    private static let unitSquare = Path(CGRect(x: -1, y: -1, width: 2, height: 2))

    /// The night scene, in the order of `night-scene.md`: paper, glow, dimmed back, night sky, lamp light, the
    /// window, the dimmed side table, then the seat, reader, armrest and activity, each with its own halo.
    private func drawNight(in context: GraphicsContext) {
        let night = scene.night
        let bounds = CGRect(origin: .zero, size: scene.size)
        context.fill(Path(bounds), with: .color(Theme.readerPaper))
        var glow = context
        glow.clip(to: Path(bounds))
        glow.translateBy(x: night.glow.x, y: night.glow.y)
        glow.scaleBy(x: night.glow.radiusX, y: night.glow.radiusY)
        glow.fill(Self.unitSquare, with: night.glowShading)
        scene.back.forEach { $0.draw(in: context, colors: night.colors, swap: night.dim) }
        night.sky.draw(in: context, colors: night.colors)
        night.lampLight.draw(in: context, colors: night.colors)
        if moment.isLit { scene.trigger.draw(in: context, colors: night.colors) }
        scene.middle.first?.draw(in: context, colors: night.colors, swap: night.dim)
        var lit: [(PaintedLayer, [Character: Character])] = [(night.armchair, [:])]
        if let figure = scene.characters[character] {
            lit.append((moment.isPeeking ? figure.peek : figure.idle, night.invert))
        }
        lit.append((night.armrest, [:]))
        if let held = scene.activities[activity] {
            lit.append((moment.isPeeking ? held.peek : held.idle, night.invert))
        }
        for (layer, swap) in lit {
            context.drawLayer { haloed in
                haloed.addFilter(.shadow(color: night.haloColor, radius: night.halo.blur))
                layer.draw(in: haloed, colors: night.colors, swap: swap)
            }
        }
    }
}
