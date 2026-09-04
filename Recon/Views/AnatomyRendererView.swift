import MuscleMap
import SwiftUI

struct AnatomyRendererView: View {
    var current: AnatomyRenderState
    var goal: AnatomyRenderState
    var mix: Double
    var angle: AnatomyViewAngle
    var sex: BiologicalSex = .male
    var allowsRegionSelection = true
    var onRegionTap: (MuscleRegion) -> Void = { _ in }

    private var proportions: AnatomyIllustrationProportions {
        AnatomyIllustrationProportions(
            torso: normalized(mixed(\.torsoWidth), baseline: 0.52),
            waist: normalized(mixed(\.waistWidth), baseline: 0.44),
            hips: normalized(mixed(\.hipWidth), baseline: 0.52),
            arms: normalized(mixed(\.armWidth), baseline: 0.17),
            thighs: normalized(mixed(\.thighWidth), baseline: 0.30),
            calves: normalized(mixed(\.calfWidth), baseline: 0.20)
        )
    }

    var body: some View {
        Group {
            if angle == .side {
                GeometryReader { proxy in
                    Canvas(opaque: false, rendersAsynchronously: false) { context, size in
                        var context = context
                        AnatomyIllustration.draw(
                            context: &context,
                            size: size,
                            angle: angle,
                            proportions: proportions,
                            highlights: highlightLevels
                        )
                    }
                    .contentShape(Rectangle())
                    .gesture(
                        SpatialTapGesture()
                            .onEnded { value in
                                selectRegion(at: value.location, in: proxy.size)
                            }
                    )
                    .allowsHitTesting(allowsRegionSelection)
                }
            } else {
                ReconMuscleMapFigure(
                    current: current,
                    goal: goal,
                    mix: clampedMix,
                    angle: angle,
                    sex: sex,
                    allowsRegionSelection: allowsRegionSelection,
                    onRegionTap: onRegionTap
                )
            }
        }
        .accessibilityLabel("Interactive anatomy goal illustration")
        .accessibilityHint(allowsRegionSelection ? "Tap a body region to change its training priority" : "Shows your selected goal proportions")
    }

    private var highlightLevels: [MuscleRegion: Double] {
        Dictionary(uniqueKeysWithValues: MuscleRegion.allCases.map { region in
            let from = Double(current.highlights[region.rawValue] ?? 0)
            let to = Double(goal.highlights[region.rawValue] ?? 0)
            return (region, from + (to - from) * clampedMix)
        })
    }

    private var clampedMix: Double {
        min(max(mix, 0), 1)
    }

    private func mixed(_ keyPath: KeyPath<AnatomyRenderState, Double>) -> Double {
        current[keyPath: keyPath] + (goal[keyPath: keyPath] - current[keyPath: keyPath]) * clampedMix
    }

    private func normalized(_ value: Double, baseline: Double) -> CGFloat {
        CGFloat(min(max(value / baseline, 0.82), 1.18))
    }

    private func selectRegion(at point: CGPoint, in size: CGSize) {
        guard allowsRegionSelection else { return }
        let layout = AnatomyIllustration.layout(in: size)
        guard layout.scale > 0 else { return }

        let designPoint = CGPoint(
            x: (point.x - layout.origin.x) / layout.scale,
            y: (point.y - layout.origin.y) / layout.scale
        )
        guard let target = AnatomyIllustration.targets(for: angle).first(where: {
            CGRect(
                x: $0.center.x - $0.size.width / 2,
                y: $0.center.y - $0.size.height / 2,
                width: $0.size.width,
                height: $0.size.height
            ).contains(designPoint)
        }) else { return }

        onRegionTap(target.region)
    }
}

private struct ReconMuscleMapFigure: View {
    var current: AnatomyRenderState
    var goal: AnatomyRenderState
    var mix: Double
    var angle: AnatomyViewAngle
    var sex: BiologicalSex
    var allowsRegionSelection: Bool
    var onRegionTap: (MuscleRegion) -> Void

    private var bodySide: BodySide {
        angle == .back ? .back : .front
    }

    private var bodyGender: BodyGender {
        switch sex {
        case .female: .female
        case .male, .nonBinary, .preferNotToSay: .male
        }
    }

    private var style: BodyViewStyle {
        BodyViewStyle(
            defaultFillColor: Color(white: 0.18),
            strokeColor: Color.white.opacity(0.2),
            strokeWidth: 0.65,
            selectionColor: ReconTheme.accentBright,
            selectionStrokeColor: ReconTheme.accentBright,
            selectionStrokeWidth: 1.2,
            headColor: Color(white: 0.18),
            hairColor: Color(white: 0.18)
        )
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                neutralBody
                bodySegment(scale: torsoScale, x: 0.27...0.73, y: 0.10...0.54)
                bodySegment(scale: armScale, x: 0.02...0.36, y: 0.14...0.64)
                bodySegment(scale: armScale, x: 0.64...0.98, y: 0.14...0.64)
                bodySegment(scale: waistScale, x: 0.30...0.70, y: 0.35...0.62)
                bodySegment(scale: hipScale, x: 0.26...0.74, y: 0.51...0.72)
                bodySegment(scale: thighScale, x: 0.22...0.78, y: 0.62...0.85)
                bodySegment(scale: calfScale, x: 0.24...0.76, y: 0.80...1.00)
            }
            .accessibilityHidden(true)
            .allowsHitTesting(false)

            interactiveBody
                .opacity(0.002)
                .allowsHitTesting(allowsRegionSelection)
        }
    }

    private var renderedBody: BodyView {
        var body = BodyView(gender: bodyGender, side: bodySide, style: style)
        for region in MuscleRegion.allCases {
            let level = mixedHighlight(for: region)
            guard level > 0.02 else { continue }
            body = body.highlight(
                muscles(for: region),
                color: highlightColor(for: level),
                opacity: min(0.42 + level * 0.28, 0.98)
            )
        }
        return body
    }

    private var neutralBody: BodyView {
        BodyView(gender: bodyGender, side: bodySide, style: style)
    }

    private var interactiveBody: BodyView {
        renderedBody.onMuscleSelected { muscle, _ in
            guard let region = region(for: muscle) else { return }
            onRegionTap(region)
        }
    }

    private var torsoScale: CGFloat {
        absoluteScale(current: current.torsoWidth, goal: goal.torsoWidth, baseline: 0.52)
    }

    private var waistScale: CGFloat {
        absoluteScale(current: current.waistWidth, goal: goal.waistWidth, baseline: 0.44)
    }

    private var hipScale: CGFloat {
        absoluteScale(current: current.hipWidth, goal: goal.hipWidth, baseline: 0.52)
    }

    private var armScale: CGFloat {
        absoluteScale(current: current.armWidth, goal: goal.armWidth, baseline: 0.17)
    }

    private var thighScale: CGFloat {
        absoluteScale(current: current.thighWidth, goal: goal.thighWidth, baseline: 0.30)
    }

    private var calfScale: CGFloat {
        absoluteScale(current: current.calfWidth, goal: goal.calfWidth, baseline: 0.20)
    }

    private func absoluteScale(current: Double, goal: Double, baseline: Double) -> CGFloat {
        let progress = min(max(mix, 0), 1)
        let value = current + (goal - current) * progress
        return CGFloat(min(max(value / baseline, 0.84), 1.16))
    }

    private func bodySegment(
        scale: CGFloat,
        x: ClosedRange<CGFloat>,
        y: ClosedRange<CGFloat>
    ) -> some View {
        renderedBody
            .scaleEffect(x: scale, y: 1, anchor: .center)
            .mask {
                GeometryReader { proxy in
                    Rectangle()
                        .frame(
                            width: proxy.size.width * (x.upperBound - x.lowerBound),
                            height: proxy.size.height * (y.upperBound - y.lowerBound)
                        )
                        .position(
                            x: proxy.size.width * (x.lowerBound + x.upperBound) / 2,
                            y: proxy.size.height * (y.lowerBound + y.upperBound) / 2
                        )
                }
            }
    }

    private func mixedHighlight(for region: MuscleRegion) -> Double {
        let from = Double(current.highlights[region.rawValue] ?? 0)
        let to = Double(goal.highlights[region.rawValue] ?? 0)
        return from + (to - from) * min(max(mix, 0), 1)
    }

    private func highlightColor(for priorityLevel: Double) -> Color {
        priorityLevel >= 1.5
            ? Color(red: 1, green: 0.34, blue: 0.30)
            : ReconTheme.accentBright
    }

    private func muscles(for region: MuscleRegion) -> [Muscle] {
        switch region {
        case .chest: [.chest]
        case .shoulders: [.deltoids, .trapezius]
        case .arms: [.biceps, .triceps, .forearm]
        case .back: [.upperBack, .lowerBack, .rhomboids]
        case .core: [.abs, .obliques]
        case .glutes: [.gluteal]
        case .quads: [.quadriceps]
        case .hamstrings: [.hamstring]
        case .calves: [.calves]
        }
    }

    private func region(for muscle: Muscle) -> MuscleRegion? {
        switch muscle {
        case .chest, .upperChest, .lowerChest:
            .chest
        case .deltoids, .frontDeltoid, .rearDeltoid, .trapezius, .upperTrapezius, .lowerTrapezius:
            .shoulders
        case .biceps, .triceps, .forearm:
            .arms
        case .upperBack, .lowerBack, .rhomboids, .rotatorCuff:
            .back
        case .abs, .upperAbs, .lowerAbs, .obliques, .serratus:
            .core
        case .gluteal:
            .glutes
        case .quadriceps, .innerQuad, .outerQuad, .hipFlexors:
            .quads
        case .hamstring, .adductors:
            .hamstrings
        case .calves, .tibialis:
            .calves
        default:
            nil
        }
    }
}

private struct AnatomyIllustrationProportions {
    var torso: CGFloat
    var waist: CGFloat
    var hips: CGFloat
    var arms: CGFloat
    var thighs: CGFloat
    var calves: CGFloat
}

private struct AnatomyTapTarget: Identifiable {
    var id: String
    var region: MuscleRegion
    var center: CGPoint
    var size: CGSize
}

private enum AnatomyIllustration {
    static let designSize = CGSize(width: 300, height: 500)
    private static let base = Color(red: 0.15, green: 0.15, blue: 0.17)
    private static let raised = Color(red: 0.21, green: 0.21, blue: 0.24)
    private static let outline = Color.white.opacity(0.44)
    private static let detail = Color.white.opacity(0.22)
    private static let accent = Color(red: 0.22, green: 0.86, blue: 0.74)

    struct Layout {
        var scale: CGFloat
        var origin: CGPoint
    }

    static func layout(in size: CGSize) -> Layout {
        let scale = min(size.width / designSize.width, size.height / designSize.height)
        return Layout(
            scale: scale,
            origin: CGPoint(
                x: (size.width - designSize.width * scale) / 2,
                y: (size.height - designSize.height * scale) / 2
            )
        )
    }

    static func draw(
        context: inout GraphicsContext,
        size: CGSize,
        angle: AnatomyViewAngle,
        proportions: AnatomyIllustrationProportions,
        highlights: [MuscleRegion: Double]
    ) {
        let layout = layout(in: size)
        context.translateBy(x: layout.origin.x, y: layout.origin.y)
        context.scaleBy(x: layout.scale, y: layout.scale)

        switch angle {
        case .front:
            drawFront(context: &context, p: proportions, highlights: highlights)
        case .side:
            drawSide(context: &context, p: proportions, highlights: highlights)
        case .back:
            drawBack(context: &context, p: proportions, highlights: highlights)
        }
    }

    static func targets(for angle: AnatomyViewAngle) -> [AnatomyTapTarget] {
        switch angle {
        case .front:
            return [
                target("front-chest", .chest, 150, 147, 112, 58),
                target("front-shoulders", .shoulders, 150, 123, 190, 55),
                target("front-arms", .arms, 150, 211, 245, 145),
                target("front-core", .core, 150, 220, 74, 118),
                target("front-quads", .quads, 150, 355, 105, 118),
                target("front-calves", .calves, 150, 447, 92, 90)
            ]
        case .side:
            return [
                target("side-chest", .chest, 165, 148, 82, 66),
                target("side-shoulder", .shoulders, 170, 119, 72, 54),
                target("side-arm", .arms, 195, 210, 54, 170),
                target("side-core", .core, 148, 216, 76, 115),
                target("side-glutes", .glutes, 135, 282, 90, 72),
                target("side-quads", .quads, 164, 355, 62, 125),
                target("side-hamstrings", .hamstrings, 126, 355, 58, 125),
                target("side-calves", .calves, 144, 447, 64, 92)
            ]
        case .back:
            return [
                target("back-shoulders", .shoulders, 150, 121, 190, 55),
                target("back-back", .back, 150, 176, 125, 120),
                target("back-arms", .arms, 150, 211, 245, 145),
                target("back-glutes", .glutes, 150, 283, 108, 68),
                target("back-hamstrings", .hamstrings, 150, 361, 106, 118),
                target("back-calves", .calves, 150, 448, 92, 90)
            ]
        }
    }

    private static func drawFront(
        context: inout GraphicsContext,
        p: AnatomyIllustrationProportions,
        highlights: [MuscleRegion: Double]
    ) {
        let center: CGFloat = 150
        let shoulder = 78 * p.torso
        let chest = 62 * p.torso
        let waist = 43 * p.waist
        let hips = 51 * p.hips
        let arm = 17 * p.arms
        let thigh = 29 * p.thighs
        let calf = 19 * p.calves

        drawConnectedArm(context: &context, center: center, shoulder: shoulder, arm: arm, side: -1, highlights: highlights)
        drawConnectedArm(context: &context, center: center, shoulder: shoulder, arm: arm, side: 1, highlights: highlights)
        drawConnectedLeg(context: &context, center: center, hips: hips, thigh: thigh, calf: calf, side: -1, rear: false, highlights: highlights)
        drawConnectedLeg(context: &context, center: center, hips: hips, thigh: thigh, calf: calf, side: 1, rear: false, highlights: highlights)

        let torso = torsoPath(center: center, shoulder: shoulder, chest: chest, waist: waist, hips: hips)
        fillStroke(torso, context: &context, fill: base)

        drawShoulder(context: &context, x: center - shoulder, highlights: highlights)
        drawShoulder(context: &context, x: center + shoulder, highlights: highlights)
        drawChest(context: &context, center: center, chest: chest, highlights: highlights)
        drawCore(context: &context, center: center, waist: waist, highlights: highlights)
        drawPelvisLines(context: &context, center: center, hips: hips)
        drawHeadAndNeck(context: &context, center: center)
    }

    private static func drawBack(
        context: inout GraphicsContext,
        p: AnatomyIllustrationProportions,
        highlights: [MuscleRegion: Double]
    ) {
        let center: CGFloat = 150
        let shoulder = 78 * p.torso
        let chest = 62 * p.torso
        let waist = 43 * p.waist
        let hips = 51 * p.hips
        let arm = 17 * p.arms
        let thigh = 29 * p.thighs
        let calf = 19 * p.calves

        drawConnectedArm(context: &context, center: center, shoulder: shoulder, arm: arm, side: -1, highlights: highlights)
        drawConnectedArm(context: &context, center: center, shoulder: shoulder, arm: arm, side: 1, highlights: highlights)
        drawConnectedLeg(context: &context, center: center, hips: hips, thigh: thigh, calf: calf, side: -1, rear: true, highlights: highlights)
        drawConnectedLeg(context: &context, center: center, hips: hips, thigh: thigh, calf: calf, side: 1, rear: true, highlights: highlights)

        let torso = torsoPath(center: center, shoulder: shoulder, chest: chest, waist: waist, hips: hips)
        fillStroke(torso, context: &context, fill: base)
        drawShoulder(context: &context, x: center - shoulder, highlights: highlights)
        drawShoulder(context: &context, x: center + shoulder, highlights: highlights)

        var back = Path()
        back.move(to: CGPoint(x: center, y: 102))
        back.addCurve(to: CGPoint(x: center - waist * 0.72, y: 232), control1: CGPoint(x: center - chest * 0.28, y: 123), control2: CGPoint(x: center - chest, y: 166))
        back.addCurve(to: CGPoint(x: center, y: 250), control1: CGPoint(x: center - waist * 0.55, y: 244), control2: CGPoint(x: center - waist * 0.18, y: 249))
        back.addCurve(to: CGPoint(x: center + waist * 0.72, y: 232), control1: CGPoint(x: center + waist * 0.18, y: 249), control2: CGPoint(x: center + waist * 0.55, y: 244))
        back.addCurve(to: CGPoint(x: center, y: 102), control1: CGPoint(x: center + chest, y: 166), control2: CGPoint(x: center + chest * 0.28, y: 123))
        context.fill(back, with: .color(regionFill(.back, highlights: highlights)))
        context.stroke(back, with: .color(detail), lineWidth: 1.2)

        context.stroke(line(from: CGPoint(x: center, y: 103), to: CGPoint(x: center, y: 251)), with: .color(outline), lineWidth: 1.5)
        context.stroke(curve(from: CGPoint(x: center - 42, y: 126), control: CGPoint(x: center, y: 151), to: CGPoint(x: center + 42, y: 126)), with: .color(detail), lineWidth: 1.2)
        drawGlutes(context: &context, center: center, hips: hips, highlights: highlights)
        drawHeadAndNeck(context: &context, center: center)
    }

    private static func drawSide(
        context: inout GraphicsContext,
        p: AnatomyIllustrationProportions,
        highlights: [MuscleRegion: Double]
    ) {
        let center: CGFloat = 150
        let torso = 52 * p.torso
        let waist = 35 * p.waist
        let hips = 46 * p.hips
        let arm = 18 * p.arms
        let thigh = 32 * p.thighs
        let calf = 20 * p.calves

        drawSideConnectedLeg(context: &context, x: center - 12, thigh: thigh, calf: calf, front: false, highlights: highlights)
        drawSideConnectedLeg(context: &context, x: center + 11, thigh: thigh, calf: calf, front: true, highlights: highlights)

        var body = Path()
        body.move(to: CGPoint(x: center - 18, y: 91))
        body.addCurve(to: CGPoint(x: center + torso, y: 151), control1: CGPoint(x: center + 10, y: 92), control2: CGPoint(x: center + torso, y: 111))
        body.addCurve(to: CGPoint(x: center + waist, y: 239), control1: CGPoint(x: center + torso * 0.95, y: 185), control2: CGPoint(x: center + waist, y: 210))
        body.addCurve(to: CGPoint(x: center + hips, y: 282), control1: CGPoint(x: center + waist, y: 257), control2: CGPoint(x: center + hips, y: 260))
        body.addCurve(to: CGPoint(x: center - hips * 0.72, y: 283), control1: CGPoint(x: center + hips * 0.85, y: 305), control2: CGPoint(x: center - hips * 0.45, y: 306))
        body.addCurve(to: CGPoint(x: center - waist * 0.8, y: 181), control1: CGPoint(x: center - hips * 0.84, y: 250), control2: CGPoint(x: center - waist, y: 214))
        body.addCurve(to: CGPoint(x: center - 18, y: 91), control1: CGPoint(x: center - torso * 0.7, y: 135), control2: CGPoint(x: center - 30, y: 105))
        fillStroke(body, context: &context, fill: base)

        var chest = Path()
        chest.move(to: CGPoint(x: center + 4, y: 119))
        chest.addCurve(
            to: CGPoint(x: center + torso * 1.02, y: 148),
            control1: CGPoint(x: center + torso * 0.45, y: 116),
            control2: CGPoint(x: center + torso * 0.98, y: 128)
        )
        chest.addCurve(
            to: CGPoint(x: center + 8, y: 179),
            control1: CGPoint(x: center + torso * 0.92, y: 174),
            control2: CGPoint(x: center + torso * 0.38, y: 184)
        )
        chest.closeSubpath()
        context.fill(chest, with: .color(regionFill(.chest, highlights: highlights)))
        context.stroke(chest, with: .color(detail), lineWidth: 1.2)

        var shoulder = Path()
        shoulder.move(to: CGPoint(x: center - 8, y: 111))
        shoulder.addCurve(
            to: CGPoint(x: center + 39, y: 127),
            control1: CGPoint(x: center + 3, y: 94),
            control2: CGPoint(x: center + 31, y: 101)
        )
        shoulder.addCurve(
            to: CGPoint(x: center + 10, y: 152),
            control1: CGPoint(x: center + 39, y: 145),
            control2: CGPoint(x: center + 23, y: 153)
        )
        shoulder.closeSubpath()
        context.fill(shoulder, with: .color(regionFill(.shoulders, highlights: highlights)))
        context.stroke(shoulder, with: .color(detail), lineWidth: 1.1)

        var core = Path()
        core.move(to: CGPoint(x: center - 5, y: 177))
        core.addCurve(to: CGPoint(x: center + waist * 0.95, y: 192), control1: CGPoint(x: center + waist * 0.4, y: 174), control2: CGPoint(x: center + waist * 0.9, y: 181))
        core.addCurve(to: CGPoint(x: center + waist * 0.78, y: 251), control1: CGPoint(x: center + waist, y: 214), control2: CGPoint(x: center + waist * 0.9, y: 236))
        core.addCurve(to: CGPoint(x: center - 5, y: 245), control1: CGPoint(x: center + waist * 0.38, y: 257), control2: CGPoint(x: center + 7, y: 252))
        core.closeSubpath()
        context.fill(core, with: .color(regionFill(.core, highlights: highlights)))
        context.stroke(core, with: .color(detail), lineWidth: 1)

        var glute = Path()
        glute.move(to: CGPoint(x: center - waist * 0.55, y: 246))
        glute.addCurve(
            to: CGPoint(x: center - hips * 1.05, y: 278),
            control1: CGPoint(x: center - hips * 0.95, y: 246),
            control2: CGPoint(x: center - hips * 1.12, y: 260)
        )
        glute.addCurve(
            to: CGPoint(x: center - hips * 0.2, y: 304),
            control1: CGPoint(x: center - hips * 0.98, y: 301),
            control2: CGPoint(x: center - hips * 0.52, y: 310)
        )
        glute.addCurve(
            to: CGPoint(x: center + hips * 0.22, y: 274),
            control1: CGPoint(x: center + hips * 0.04, y: 297),
            control2: CGPoint(x: center + hips * 0.18, y: 287)
        )
        glute.closeSubpath()
        context.fill(glute, with: .color(regionFill(.glutes, highlights: highlights)))
        context.stroke(glute, with: .color(detail), lineWidth: 1.2)

        drawSideConnectedArm(context: &context, center: center, torso: torso, arm: arm, highlights: highlights)
        drawHeadAndNeck(context: &context, center: center + 2, side: true)
    }

    private static func drawHeadAndNeck(context: inout GraphicsContext, center: CGFloat, side: Bool = false) {
        var neck = Path()
        neck.move(to: CGPoint(x: center - 15, y: 63))
        neck.addCurve(to: CGPoint(x: center - 18, y: 100), control1: CGPoint(x: center - 15, y: 80), control2: CGPoint(x: center - 18, y: 91))
        neck.addLine(to: CGPoint(x: center + 18, y: 100))
        neck.addCurve(to: CGPoint(x: center + 15, y: 63), control1: CGPoint(x: center + 18, y: 91), control2: CGPoint(x: center + 15, y: 80))
        neck.closeSubpath()
        context.fill(neck, with: .color(base))

        var head = Path()
        head.move(to: CGPoint(x: center - 25, y: 24))
        head.addCurve(to: CGPoint(x: center, y: 8), control1: CGPoint(x: center - 20, y: 12), control2: CGPoint(x: center - 10, y: 8))
        head.addCurve(to: CGPoint(x: center + (side ? 29 : 25), y: 25), control1: CGPoint(x: center + 11, y: 8), control2: CGPoint(x: center + 22, y: 14))
        head.addCurve(to: CGPoint(x: center + 18, y: 60), control1: CGPoint(x: center + (side ? 32 : 26), y: 40), control2: CGPoint(x: center + 25, y: 54))
        head.addCurve(to: CGPoint(x: center, y: 70), control1: CGPoint(x: center + 12, y: 66), control2: CGPoint(x: center + 6, y: 70))
        head.addCurve(to: CGPoint(x: center - 18, y: 60), control1: CGPoint(x: center - 6, y: 70), control2: CGPoint(x: center - 13, y: 66))
        head.addCurve(to: CGPoint(x: center - 25, y: 24), control1: CGPoint(x: center - 26, y: 52), control2: CGPoint(x: center - 30, y: 38))
        head.closeSubpath()
        fillStroke(head, context: &context, fill: raised)

        context.stroke(
            curve(
                from: CGPoint(x: center - 9, y: 56),
                control: CGPoint(x: center, y: 61),
                to: CGPoint(x: center + 9, y: 56)
            ),
            with: .color(detail),
            lineWidth: 0.8
        )
    }

    private static func drawShoulder(context: inout GraphicsContext, x: CGFloat, highlights: [MuscleRegion: Double]) {
        var shape = Path()
        shape.move(to: CGPoint(x: x - 24, y: 125))
        shape.addCurve(
            to: CGPoint(x: x + 24, y: 125),
            control1: CGPoint(x: x - 17, y: 96),
            control2: CGPoint(x: x + 17, y: 96)
        )
        shape.addCurve(
            to: CGPoint(x: x, y: 151),
            control1: CGPoint(x: x + 20, y: 141),
            control2: CGPoint(x: x + 8, y: 149)
        )
        shape.addCurve(
            to: CGPoint(x: x - 24, y: 125),
            control1: CGPoint(x: x - 8, y: 149),
            control2: CGPoint(x: x - 20, y: 141)
        )
        context.fill(shape, with: .color(regionFill(.shoulders, highlights: highlights)))
        context.stroke(shape, with: .color(detail), lineWidth: 1.1)
    }

    private static func drawChest(context: inout GraphicsContext, center: CGFloat, chest: CGFloat, highlights: [MuscleRegion: Double]) {
        for side: CGFloat in [-1, 1] {
            var path = Path()
            path.move(to: CGPoint(x: center, y: 126))
            path.addCurve(to: CGPoint(x: center + side * chest, y: 144), control1: CGPoint(x: center + side * chest * 0.35, y: 119), control2: CGPoint(x: center + side * chest * 0.9, y: 124))
            path.addCurve(to: CGPoint(x: center + side * 8, y: 177), control1: CGPoint(x: center + side * chest * 0.72, y: 170), control2: CGPoint(x: center + side * chest * 0.25, y: 180))
            path.closeSubpath()
            context.fill(path, with: .color(regionFill(.chest, highlights: highlights)))
            context.stroke(path, with: .color(detail), lineWidth: 1.25)
        }
    }

    private static func drawCore(context: inout GraphicsContext, center: CGFloat, waist: CGFloat, highlights: [MuscleRegion: Double]) {
        let core = roundedRect(x: center - waist * 0.58, y: 178, width: waist * 1.16, height: 78, radius: 16)
        context.fill(core, with: .color(regionFill(.core, highlights: highlights)))
        context.stroke(core, with: .color(detail), lineWidth: 1)
        context.stroke(line(from: CGPoint(x: center, y: 182), to: CGPoint(x: center, y: 251)), with: .color(detail), lineWidth: 1)
        for y: CGFloat in [199, 221, 243] {
            context.stroke(curve(from: CGPoint(x: center - waist * 0.4, y: y), control: CGPoint(x: center, y: y + 6), to: CGPoint(x: center + waist * 0.4, y: y)), with: .color(detail), lineWidth: 1)
        }
    }

    private static func drawPelvisLines(context: inout GraphicsContext, center: CGFloat, hips: CGFloat) {
        context.stroke(curve(from: CGPoint(x: center - hips * 0.78, y: 266), control: CGPoint(x: center, y: 286), to: CGPoint(x: center + hips * 0.78, y: 266)), with: .color(detail), lineWidth: 1.1)
    }

    private static func drawGlutes(context: inout GraphicsContext, center: CGFloat, hips: CGFloat, highlights: [MuscleRegion: Double]) {
        for side: CGFloat in [-1, 1] {
            let shape = ellipse(centerX: center + side * hips * 0.43, centerY: 282, width: hips * 0.92, height: 57)
            context.fill(shape, with: .color(regionFill(.glutes, highlights: highlights)))
            context.stroke(shape, with: .color(detail), lineWidth: 1.1)
        }
    }

    private static func drawConnectedArm(
        context: inout GraphicsContext,
        center: CGFloat,
        shoulder: CGFloat,
        arm: CGFloat,
        side: CGFloat,
        highlights: [MuscleRegion: Double]
    ) {
        func point(_ distance: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: center + side * distance, y: y)
        }

        let fullness = max(arm - 14, 0)
        var shape = Path()
        shape.move(to: point(shoulder - 28, 111))
        shape.addCurve(
            to: point(shoulder + 18 + fullness, 137),
            control1: point(shoulder - 2, 101),
            control2: point(shoulder + 18 + fullness, 111)
        )
        shape.addCurve(
            to: point(shoulder + 18 + fullness * 0.7, 215),
            control1: point(shoulder + 23 + fullness, 163),
            control2: point(shoulder + 18 + fullness, 193)
        )
        shape.addCurve(
            to: point(shoulder + 13 + fullness * 0.35, 307),
            control1: point(shoulder + 15 + fullness * 0.5, 247),
            control2: point(shoulder + 16 + fullness * 0.35, 280)
        )
        shape.addCurve(
            to: point(shoulder - 3, 307),
            control1: point(shoulder + 10, 318),
            control2: point(shoulder + 1, 317)
        )
        shape.addCurve(
            to: point(shoulder - 1, 216),
            control1: point(shoulder - 5, 276),
            control2: point(shoulder - 6, 247)
        )
        shape.addCurve(
            to: point(shoulder - 23, 146),
            control1: point(shoulder - 4, 184),
            control2: point(shoulder - 12, 160)
        )
        shape.closeSubpath()

        context.fill(shape, with: .color(blendedBase(.arms, highlights: highlights)))
        context.stroke(shape, with: .color(outline), lineWidth: 1.2)
        context.stroke(
            curve(
                from: point(shoulder + 13, 213),
                control: point(shoulder + 5, 219),
                to: point(shoulder - 1, 214)
            ),
            with: .color(detail),
            lineWidth: 0.9
        )
    }

    private static func drawConnectedLeg(
        context: inout GraphicsContext,
        center: CGFloat,
        hips: CGFloat,
        thigh: CGFloat,
        calf: CGFloat,
        side: CGFloat,
        rear: Bool,
        highlights: [MuscleRegion: Double]
    ) {
        let centerX = center + side * hips * 0.47
        func point(_ offset: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: centerX + side * offset, y: y)
        }

        var shape = Path()
        shape.move(to: point(-thigh * 0.62, 278))
        shape.addCurve(
            to: point(thigh * 0.56, 365),
            control1: point(thigh * 0.5, 286),
            control2: point(thigh * 0.7, 331)
        )
        shape.addCurve(
            to: point(calf * 0.76, 426),
            control1: point(thigh * 0.37, 388),
            control2: point(calf * 0.8, 401)
        )
        shape.addCurve(
            to: point(calf * 0.36, 487),
            control1: point(calf * 0.72, 451),
            control2: point(calf * 0.45, 476)
        )
        shape.addCurve(
            to: point(-calf * 0.38, 487),
            control1: point(calf * 0.12, 493),
            control2: point(-calf * 0.22, 493)
        )
        shape.addCurve(
            to: point(-calf * 0.54, 426),
            control1: point(-calf * 0.42, 467),
            control2: point(-calf * 0.66, 448)
        )
        shape.addCurve(
            to: point(-thigh * 0.42, 366),
            control1: point(-calf * 0.46, 403),
            control2: point(-thigh * 0.34, 389)
        )
        shape.addCurve(
            to: point(-thigh * 0.62, 278),
            control1: point(-thigh * 0.62, 335),
            control2: point(-thigh * 0.72, 301)
        )
        shape.closeSubpath()

        let upperRegion: MuscleRegion = rear ? .hamstrings : .quads
        context.fill(shape, with: .color(base))
        context.stroke(shape, with: .color(outline), lineWidth: 1.2)

        var upper = Path()
        upper.move(to: point(-thigh * 0.5, 286))
        upper.addCurve(
            to: point(thigh * 0.44, 367),
            control1: point(thigh * 0.45, 291),
            control2: point(thigh * 0.56, 334)
        )
        upper.addCurve(
            to: point(-thigh * 0.34, 367),
            control1: point(thigh * 0.12, 381),
            control2: point(-thigh * 0.18, 380)
        )
        upper.closeSubpath()
        context.fill(upper, with: .color(regionFill(upperRegion, highlights: highlights)))
        context.stroke(upper, with: .color(detail), lineWidth: 0.9)

        var lower = Path()
        lower.move(to: point(-calf * 0.38, 390))
        lower.addCurve(
            to: point(calf * 0.63, 428),
            control1: point(calf * 0.35, 390),
            control2: point(calf * 0.7, 407)
        )
        lower.addCurve(
            to: point(-calf * 0.3, 472),
            control1: point(calf * 0.4, 458),
            control2: point(-calf * 0.16, 474)
        )
        lower.closeSubpath()
        context.fill(lower, with: .color(regionFill(.calves, highlights: highlights)))
        context.stroke(lower, with: .color(detail), lineWidth: 0.8)
    }

    private static func drawSideConnectedArm(
        context: inout GraphicsContext,
        center: CGFloat,
        torso: CGFloat,
        arm: CGFloat,
        highlights: [MuscleRegion: Double]
    ) {
        let x = center + torso * 0.78
        let width = max(arm, 15)
        var shape = Path()
        shape.move(to: CGPoint(x: x - width * 0.55, y: 126))
        shape.addCurve(to: CGPoint(x: x + width * 0.78, y: 153), control1: CGPoint(x: x + width * 0.15, y: 120), control2: CGPoint(x: x + width * 0.8, y: 135))
        shape.addCurve(to: CGPoint(x: x + width * 0.62, y: 221), control1: CGPoint(x: x + width * 0.85, y: 176), control2: CGPoint(x: x + width * 0.65, y: 199))
        shape.addCurve(to: CGPoint(x: x + width * 0.35, y: 309), control1: CGPoint(x: x + width * 0.45, y: 252), control2: CGPoint(x: x + width * 0.5, y: 282))
        shape.addCurve(to: CGPoint(x: x - width * 0.48, y: 309), control1: CGPoint(x: x + width * 0.1, y: 318), control2: CGPoint(x: x - width * 0.25, y: 318))
        shape.addCurve(to: CGPoint(x: x - width * 0.42, y: 220), control1: CGPoint(x: x - width * 0.58, y: 280), control2: CGPoint(x: x - width * 0.58, y: 249))
        shape.addCurve(to: CGPoint(x: x - width * 0.55, y: 126), control1: CGPoint(x: x - width * 0.62, y: 183), control2: CGPoint(x: x - width * 0.7, y: 147))
        shape.closeSubpath()
        context.fill(shape, with: .color(blendedBase(.arms, highlights: highlights)))
        context.stroke(shape, with: .color(outline), lineWidth: 1.2)
        context.stroke(line(from: CGPoint(x: x - width * 0.42, y: 219), to: CGPoint(x: x + width * 0.58, y: 219)), with: .color(detail), lineWidth: 0.8)
    }

    private static func drawSideConnectedLeg(
        context: inout GraphicsContext,
        x: CGFloat,
        thigh: CGFloat,
        calf: CGFloat,
        front: Bool,
        highlights: [MuscleRegion: Double]
    ) {
        let offset: CGFloat = front ? 10 : -10
        let centerX = x + offset
        var shape = Path()
        shape.move(to: CGPoint(x: centerX - thigh * 0.55, y: 278))
        shape.addCurve(to: CGPoint(x: centerX + thigh * 0.62, y: 365), control1: CGPoint(x: centerX + thigh * 0.5, y: 278), control2: CGPoint(x: centerX + thigh * 0.72, y: 326))
        shape.addCurve(to: CGPoint(x: centerX + calf * 0.7, y: 429), control1: CGPoint(x: centerX + thigh * 0.35, y: 390), control2: CGPoint(x: centerX + calf * 0.75, y: 402))
        shape.addCurve(to: CGPoint(x: centerX + calf * 0.3, y: 487), control1: CGPoint(x: centerX + calf * 0.62, y: 457), control2: CGPoint(x: centerX + calf * 0.42, y: 476))
        shape.addLine(to: CGPoint(x: centerX - calf * 0.38, y: 487))
        shape.addCurve(to: CGPoint(x: centerX - calf * 0.48, y: 427), control1: CGPoint(x: centerX - calf * 0.42, y: 467), control2: CGPoint(x: centerX - calf * 0.6, y: 448))
        shape.addCurve(to: CGPoint(x: centerX - thigh * 0.42, y: 365), control1: CGPoint(x: centerX - calf * 0.38, y: 403), control2: CGPoint(x: centerX - thigh * 0.35, y: 389))
        shape.addCurve(to: CGPoint(x: centerX - thigh * 0.55, y: 278), control1: CGPoint(x: centerX - thigh * 0.62, y: 332), control2: CGPoint(x: centerX - thigh * 0.68, y: 297))
        shape.closeSubpath()

        let upperRegion: MuscleRegion = front ? .quads : .hamstrings
        context.fill(shape, with: .color(blendedBase(upperRegion, highlights: highlights)))
        context.stroke(shape, with: .color(outline), lineWidth: 1.1)

        let calfLine = curve(
            from: CGPoint(x: centerX - calf * 0.42, y: 426),
            control: CGPoint(x: centerX, y: 441),
            to: CGPoint(x: centerX + calf * 0.62, y: 426)
        )
        context.stroke(calfLine, with: .color(regionStroke(.calves, highlights: highlights)), lineWidth: 1.2)
    }

    private static func drawLimb(
        context: inout GraphicsContext,
        x: CGFloat,
        y: CGFloat,
        width: CGFloat,
        height: CGFloat,
        rotation: CGFloat,
        region: MuscleRegion,
        highlights: [MuscleRegion: Double]
    ) {
        context.drawLayer { layer in
            layer.translateBy(x: x, y: y)
            layer.rotate(by: .radians(rotation))
            let shape = roundedRect(x: -width / 2, y: 0, width: width, height: height, radius: width / 2)
            fillStroke(shape, context: &layer, fill: blendedBase(region, highlights: highlights))
            layer.stroke(curve(from: CGPoint(x: -width * 0.32, y: height * 0.48), control: CGPoint(x: 0, y: height * 0.38), to: CGPoint(x: width * 0.32, y: height * 0.48)), with: .color(detail), lineWidth: 0.9)
        }
    }

    private static func drawLeg(context: inout GraphicsContext, centerX: CGFloat, thigh: CGFloat, calf: CGFloat, region: MuscleRegion, highlights: [MuscleRegion: Double]) {
        let upper = roundedRect(x: centerX - thigh / 2, y: 288, width: thigh, height: 112, radius: thigh / 2)
        fillStroke(upper, context: &context, fill: blendedBase(region, highlights: highlights))
        context.stroke(line(from: CGPoint(x: centerX, y: 297), to: CGPoint(x: centerX, y: 389)), with: .color(detail), lineWidth: 0.9)

        let lower = roundedRect(x: centerX - calf / 2, y: 397, width: calf, height: 91, radius: calf / 2)
        fillStroke(lower, context: &context, fill: blendedBase(.calves, highlights: highlights))
    }

    private static func drawRearLeg(context: inout GraphicsContext, centerX: CGFloat, thigh: CGFloat, calf: CGFloat, highlights: [MuscleRegion: Double]) {
        let upper = roundedRect(x: centerX - thigh / 2, y: 288, width: thigh, height: 112, radius: thigh / 2)
        fillStroke(upper, context: &context, fill: blendedBase(.hamstrings, highlights: highlights))
        context.stroke(curve(from: CGPoint(x: centerX - thigh * 0.35, y: 315), control: CGPoint(x: centerX, y: 345), to: CGPoint(x: centerX + thigh * 0.35, y: 315)), with: .color(detail), lineWidth: 0.9)

        let lower = roundedRect(x: centerX - calf / 2, y: 397, width: calf, height: 91, radius: calf / 2)
        fillStroke(lower, context: &context, fill: blendedBase(.calves, highlights: highlights))
    }

    private static func drawSideLeg(context: inout GraphicsContext, x: CGFloat, thigh: CGFloat, calf: CGFloat, front: Bool, highlights: [MuscleRegion: Double]) {
        let upperRegion: MuscleRegion = front ? .quads : .hamstrings
        let offset: CGFloat = front ? 9 : -9
        let upper = roundedRect(x: x + offset - thigh / 2, y: 287, width: thigh, height: 113, radius: thigh / 2)
        fillStroke(upper, context: &context, fill: blendedBase(upperRegion, highlights: highlights))
        let lower = roundedRect(x: x + offset - calf / 2, y: 397, width: calf, height: 91, radius: calf / 2)
        fillStroke(lower, context: &context, fill: blendedBase(.calves, highlights: highlights))
    }

    private static func torsoPath(center: CGFloat, shoulder: CGFloat, chest: CGFloat, waist: CGFloat, hips: CGFloat) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: center - 18, y: 89))
        path.addCurve(to: CGPoint(x: center - shoulder, y: 116), control1: CGPoint(x: center - 32, y: 91), control2: CGPoint(x: center - shoulder * 0.72, y: 94))
        path.addCurve(to: CGPoint(x: center - chest, y: 170), control1: CGPoint(x: center - shoulder, y: 136), control2: CGPoint(x: center - chest, y: 143))
        path.addCurve(to: CGPoint(x: center - waist, y: 244), control1: CGPoint(x: center - chest * 0.92, y: 196), control2: CGPoint(x: center - waist, y: 219))
        path.addCurve(to: CGPoint(x: center - hips, y: 286), control1: CGPoint(x: center - waist, y: 264), control2: CGPoint(x: center - hips, y: 266))
        path.addCurve(to: CGPoint(x: center - 10, y: 294), control1: CGPoint(x: center - hips * 0.72, y: 292), control2: CGPoint(x: center - hips * 0.34, y: 294))
        path.addQuadCurve(to: CGPoint(x: center, y: 310), control: CGPoint(x: center - 6, y: 303))
        path.addQuadCurve(to: CGPoint(x: center + 10, y: 294), control: CGPoint(x: center + 6, y: 303))
        path.addCurve(to: CGPoint(x: center + hips, y: 286), control1: CGPoint(x: center + hips * 0.34, y: 294), control2: CGPoint(x: center + hips * 0.72, y: 292))
        path.addCurve(to: CGPoint(x: center + waist, y: 244), control1: CGPoint(x: center + hips, y: 266), control2: CGPoint(x: center + waist, y: 264))
        path.addCurve(to: CGPoint(x: center + chest, y: 170), control1: CGPoint(x: center + waist, y: 219), control2: CGPoint(x: center + chest * 0.92, y: 196))
        path.addCurve(to: CGPoint(x: center + shoulder, y: 116), control1: CGPoint(x: center + chest, y: 143), control2: CGPoint(x: center + shoulder, y: 136))
        path.addCurve(to: CGPoint(x: center + 18, y: 89), control1: CGPoint(x: center + shoulder * 0.72, y: 94), control2: CGPoint(x: center + 32, y: 91))
        path.closeSubpath()
        return path
    }

    private static func blendedBase(_ region: MuscleRegion, highlights: [MuscleRegion: Double]) -> Color {
        let level = min(max(highlights[region] ?? 0, 0), 2) / 2
        return level > 0.03 ? accent.opacity(0.42 + level * 0.45) : raised
    }

    private static func regionFill(_ region: MuscleRegion, highlights: [MuscleRegion: Double]) -> Color {
        let level = min(max(highlights[region] ?? 0, 0), 2) / 2
        return level > 0.03 ? accent.opacity(0.5 + level * 0.42) : Color.white.opacity(0.025)
    }

    private static func regionStroke(_ region: MuscleRegion, highlights: [MuscleRegion: Double]) -> Color {
        (highlights[region] ?? 0) > 0.03 ? accent : detail
    }

    private static func fillStroke(_ path: Path, context: inout GraphicsContext, fill: Color) {
        context.fill(path, with: .color(fill))
        context.stroke(path, with: .color(outline), lineWidth: 1.2)
    }

    private static func roundedRect(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, radius: CGFloat) -> Path {
        Path(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerRadius: radius)
    }

    private static func ellipse(centerX: CGFloat, centerY: CGFloat, width: CGFloat, height: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: centerX - width / 2, y: centerY - height / 2, width: width, height: height))
    }

    private static func line(from: CGPoint, to: CGPoint) -> Path {
        var path = Path()
        path.move(to: from)
        path.addLine(to: to)
        return path
    }

    private static func curve(from: CGPoint, control: CGPoint, to: CGPoint) -> Path {
        var path = Path()
        path.move(to: from)
        path.addQuadCurve(to: to, control: control)
        return path
    }

    private static func target(_ id: String, _ region: MuscleRegion, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> AnatomyTapTarget {
        AnatomyTapTarget(id: id, region: region, center: CGPoint(x: x, y: y), size: CGSize(width: width, height: height))
    }
}
