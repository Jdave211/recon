import PhotosUI
import SwiftUI
import UIKit

enum ReconTheme {
    static let canvas = Color(red: 0.025, green: 0.027, blue: 0.035)
    static let surface = Color(red: 0.095, green: 0.112, blue: 0.125)
    static let raisedSurface = Color(red: 0.135, green: 0.158, blue: 0.178)
    static let stroke = Color.white.opacity(0.10)
    static let accent = Color(red: 0.13, green: 0.76, blue: 0.67)
    static let accentBright = Color(red: 0.22, green: 0.86, blue: 0.74)
    static let accentSoft = Color(red: 0.05, green: 0.22, blue: 0.20)
    static let success = Color(red: 0.22, green: 0.78, blue: 0.52)
    static let warmWhite = Color(red: 0.965, green: 0.97, blue: 0.955)
    static let mutedRed = Color(red: 0.08, green: 0.39, blue: 0.34)

    static func progressColor(_ progress: Double) -> Color {
        let value = min(max(progress, 0), 1)
        let darkTeal = (r: 0.05, g: 0.40, b: 0.36)
        let brightTeal = (r: 0.22, g: 0.86, b: 0.74)
        let darkGreen = (r: 0.08, g: 0.42, b: 0.22)
        let brightGreen = (r: 0.20, g: 0.85, b: 0.40)
        let isFirstHalf = value <= 0.5
        let start = isFirstHalf ? darkTeal : darkGreen
        let end = isFirstHalf ? brightTeal : brightGreen
        let amount = isFirstHalf ? value * 2 : (value - 0.5) * 2
        return Color(
            red: start.r + (end.r - start.r) * amount,
            green: start.g + (end.g - start.g) * amount,
            blue: start.b + (end.b - start.b) * amount
        )
    }
}

enum ReconTypography {
    static let pageTitle = Font.system(size: 31, weight: .bold)
    static let sectionTitle = Font.system(.title2, design: .default, weight: .bold)
    static let featureTitle = Font.system(size: 34, weight: .bold)
    static let heroNumber = Font.system(size: 42, weight: .bold, design: .rounded)
    static let rewardValue = Font.system(.subheadline, design: .rounded, weight: .bold)
}

struct AppleHealthBrandIcon: View {
    let size: CGFloat

    var body: some View {
        Group {
            if let path = Bundle.main.path(forResource: "AppleHealthIcon", ofType: "png"),
               let image = UIImage(contentsOfFile: path) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

extension View {
    func reconCard(color: Color = ReconTheme.surface) -> some View {
        background(color, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(ReconTheme.stroke, lineWidth: 1)
            }
    }

    func reconScreenBackground() -> some View {
        background(ReconTheme.canvas.ignoresSafeArea())
    }
}

struct MetricCard<Content: View>: View {
    var title: String
    var value: String
    var footnote: String
    @ViewBuilder var content: Content

    init(title: String, value: String, footnote: String, @ViewBuilder content: () -> Content = { EmptyView() }) {
        self.title = title
        self.value = value
        self.footnote = footnote
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            Text(value)
                .font(.title2.bold())
                .contentTransition(.numericText())
            if !footnote.isEmpty {
                Text(footnote)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .reconCard()
    }
}

struct MacroBar: View {
    var label: String
    var current: Double
    var target: Double
    var unit: String
    var tint: Color

    private var progress: Double {
        guard target > 0 else { return 0 }
        return min(current / target, 1.0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label)
                    .font(.subheadline.weight(.medium))
                Spacer()
                Text("\(Int(current.rounded())) / \(Int(target.rounded())) \(unit)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.tertiary)
                    Capsule()
                        .fill(tint)
                        .frame(width: proxy.size.width * progress)
                }
            }
            .frame(height: 8)
        }
        .accessibilityElement(children: .combine)
    }
}

struct EmptyState: View {
    var systemImage: String
    var title: String
    var message: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.title)
                .foregroundStyle(.secondary)
            Text(title)
                .font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
    }
}

struct ProgressPhotoPickerRow: View {
    @Binding var photos: [BodyPhotoPose: Data]
    var tileHeight: CGFloat = 118

    var body: some View {
        HStack(spacing: 10) {
            ForEach(BodyPhotoPose.allCases) { pose in
                ProgressPhotoTile(
                    pose: pose,
                    height: tileHeight,
                    label: pose.title,
                    showsAddBadge: false,
                    imageData: Binding(
                        get: { photos[pose] },
                        set: { photos[pose] = $0 }
                    )
                )
            }
        }
    }
}

struct OnboardingPhotoPickerRow: View {
    @Binding var photos: [BodyPhotoPose: Data]
    var tileHeight: CGFloat = 150
    @State private var initialSelections: [PhotosPickerItem] = []

    var body: some View {
        Group {
            if photos.isEmpty {
                PhotosPicker(
                    selection: $initialSelections,
                    maxSelectionCount: 3,
                    selectionBehavior: .ordered,
                    matching: .images
                ) {
                    HStack(spacing: 10) {
                        ForEach(BodyPhotoPose.allCases) { pose in
                            ProgressPhotoTileLabel(
                                pose: pose,
                                label: pose == .back ? "Back\noptional" : pose.title,
                                showsAddBadge: true,
                                imageData: nil,
                                height: tileHeight
                            )
                        }
                    }
                }
                .buttonStyle(.plain)
                .onChange(of: initialSelections) { _, selections in
                    guard !selections.isEmpty else { return }
                    Task { await loadInitialPhotos(from: selections) }
                }
                .accessibilityLabel("Add up to three body photos")
            } else {
                HStack(spacing: 10) {
                    ForEach(BodyPhotoPose.allCases) { pose in
                        ProgressPhotoTile(
                            pose: pose,
                            height: tileHeight,
                            label: pose == .back ? "Back\noptional" : pose.title,
                            showsAddBadge: true,
                            imageData: Binding(
                                get: { photos[pose] },
                                set: { photos[pose] = $0 }
                            )
                        )
                    }
                }
            }
        }
    }

    @MainActor
    private func loadInitialPhotos(from selections: [PhotosPickerItem]) async {
        var selectedPhotos: [BodyPhotoPose: Data] = [:]
        for (pose, selection) in zip(BodyPhotoPose.allCases, selections) {
            guard let data = try? await selection.loadTransferable(type: Data.self) else { continue }
            selectedPhotos[pose] = reconResizedJPEGData(from: data) ?? data
        }
        guard !selectedPhotos.isEmpty else { return }
        photos = selectedPhotos
        initialSelections = []
    }
}

private struct ProgressPhotoTile: View {
    var pose: BodyPhotoPose
    var height: CGFloat
    var label: String
    var showsAddBadge: Bool
    @Binding var imageData: Data?
    @State private var selection: PhotosPickerItem?

    var body: some View {
        let tileLabel = ProgressPhotoTileLabel(
            pose: pose,
            label: label,
            showsAddBadge: showsAddBadge,
            imageData: imageData,
            height: height
        )

        ZStack(alignment: .topTrailing) {
            PhotosPicker(selection: $selection, matching: .images) {
                tileLabel
            }
            .buttonStyle(.plain)

            if imageData != nil {
                Button {
                    imageData = nil
                    selection = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(Color.black.opacity(0.72), in: Circle())
                }
                .buttonStyle(.plain)
                .padding(6)
                .accessibilityLabel("Remove \(pose.title.lowercased()) photo")
            }
        }
        .frame(maxWidth: .infinity)
        .onChange(of: selection) { _, newValue in
            guard let newValue else { return }
            Task {
                guard let data = try? await newValue.loadTransferable(type: Data.self) else { return }
                imageData = resizedJPEGData(from: data) ?? data
            }
        }
    }

    private func resizedJPEGData(from data: Data) -> Data? {
        reconResizedJPEGData(from: data)
    }
}

private func reconResizedJPEGData(from data: Data) -> Data? {
    guard let image = UIImage(data: data) else { return nil }
    let maxDimension: CGFloat = 1_600
    let longestSide = max(image.size.width, image.size.height)
    let scale = min(1, maxDimension / longestSide)
    let targetSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
    let renderer = UIGraphicsImageRenderer(size: targetSize)
    let resized = renderer.image { _ in
        image.draw(in: CGRect(origin: .zero, size: targetSize))
    }
    return resized.jpegData(compressionQuality: 0.82)
}

private struct ProgressPhotoTileLabel: View {
    var pose: BodyPhotoPose
    var label: String
    var showsAddBadge: Bool
    var imageData: Data?
    var height: CGFloat

    var body: some View {
        Group {
            if let imageData, let image = UIImage(data: imageData) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                VStack(spacing: 12) {
                    ZStack(alignment: .bottomTrailing) {
                        PhotoPoseGuide(pose: pose)
                            .frame(width: 48, height: 66)
                        if showsAddBadge {
                            Image(systemName: "plus")
                                .font(.caption2.weight(.black))
                                .foregroundStyle(ReconTheme.warmWhite)
                                .frame(width: 20, height: 20)
                                .background(ReconTheme.accentBright, in: Circle())
                                .offset(x: 8, y: 7)
                        }
                    }
                    Text(label)
                        .font(.caption.weight(.bold))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                }
                .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .clipped()
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    imageData == nil ? Color.white.opacity(0.32) : ReconTheme.accentBright.opacity(0.8),
                    style: StrokeStyle(lineWidth: 1.25, dash: imageData == nil ? [6, 5] : [])
                )
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityLabel("Add \(pose.title.lowercased()) progress photo")
    }
}

private struct PhotoPoseGuide: View {
    var pose: BodyPhotoPose

    var body: some View {
        Canvas { context, size in
            let scaleX = size.width / 48
            let scaleY = size.height / 66
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: x * scaleX, y: y * scaleY)
            }

            var figure = Path()
            figure.addEllipse(in: CGRect(x: 18 * scaleX, y: 2 * scaleY, width: 12 * scaleX, height: 12 * scaleY))

            switch pose {
            case .front:
                figure.move(to: point(24, 14))
                figure.addLine(to: point(24, 39))
                figure.move(to: point(14, 21))
                figure.addLine(to: point(24, 18))
                figure.addLine(to: point(34, 21))
                figure.move(to: point(14, 21))
                figure.addLine(to: point(10, 42))
                figure.move(to: point(34, 21))
                figure.addLine(to: point(38, 42))
                figure.move(to: point(24, 39))
                figure.addLine(to: point(17, 62))
                figure.move(to: point(24, 39))
                figure.addLine(to: point(31, 62))
            case .side:
                figure.move(to: point(24, 14))
                figure.addLine(to: point(23, 39))
                figure.move(to: point(24, 20))
                figure.addLine(to: point(30, 39))
                figure.move(to: point(23, 39))
                figure.addLine(to: point(19, 62))
                figure.move(to: point(23, 39))
                figure.addLine(to: point(29, 62))
                figure.move(to: point(30, 8))
                figure.addLine(to: point(34, 10))
            case .back:
                figure.move(to: point(24, 14))
                figure.addLine(to: point(24, 39))
                figure.move(to: point(14, 21))
                figure.addLine(to: point(24, 18))
                figure.addLine(to: point(34, 21))
                figure.move(to: point(14, 21))
                figure.addLine(to: point(11, 42))
                figure.move(to: point(34, 21))
                figure.addLine(to: point(37, 42))
                figure.move(to: point(24, 39))
                figure.addLine(to: point(17, 62))
                figure.move(to: point(24, 39))
                figure.addLine(to: point(31, 62))
                figure.move(to: point(17, 22))
                figure.addLine(to: point(24, 29))
                figure.addLine(to: point(31, 22))
            }

            context.stroke(
                figure,
                with: .color(ReconTheme.warmWhite.opacity(0.72)),
                style: StrokeStyle(lineWidth: 2.1, lineCap: .round, lineJoin: .round)
            )
        }
        .accessibilityHidden(true)
    }
}

struct BodyProgressMap: View {
    var coverage: [MuscleRegion: Double]
    var caption: String

    init(coverage: [MuscleRegion: Double], caption: String = "Last 28 days") {
        self.coverage = coverage
        self.caption = caption
    }

    init(progress: Double) {
        let value = min(max(progress, 0), 1)
        self.coverage = Dictionary(uniqueKeysWithValues: MuscleRegion.allCases.map { ($0, value) })
        self.caption = "Plan preview"
    }

    private var averageCoverage: Double {
        guard !coverage.isEmpty else { return 0 }
        return coverage.values.reduce(0, +) / Double(coverage.count)
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 18) {
                anatomyFigure(isFront: true, label: "Front")
                anatomyFigure(isFront: false, label: "Back")
            }

            HStack(spacing: 7) {
                Circle()
                    .fill(averageCoverage > 0 ? ReconTheme.accentBright : Color.secondary)
                    .frame(width: 7, height: 7)
                Text(caption)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Front and back training coverage map")
        .accessibilityValue(caption)
    }

    private func anatomyFigure(isFront: Bool, label: String) -> some View {
        VStack(spacing: 4) {
            ZStack {
                BodySilhouetteShape()
                    .fill(Color.white.opacity(0.055))
                BodySilhouetteShape()
                    .stroke(Color.white.opacity(0.28), lineWidth: 1)

                ForEach(MuscleRegion.allCases) { region in
                    let intensity = min(max(coverage[region] ?? 0, 0), 1)
                    MuscleRegionShape(region: region, isFront: isFront)
                        .fill(ReconTheme.accentBright.opacity(intensity * 0.82))
                        .overlay {
                            MuscleRegionShape(region: region, isFront: isFront)
                                .stroke(ReconTheme.accentBright.opacity(intensity), lineWidth: 0.7)
                        }
                }
            }
            .frame(width: 78, height: 148)

            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }
}

private struct BodySilhouetteShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var path = Path()

        path.addEllipse(in: CGRect(x: w * 0.41, y: h * 0.02, width: w * 0.18, height: h * 0.12))
        path.addRoundedRect(in: CGRect(x: w * 0.455, y: h * 0.12, width: w * 0.09, height: h * 0.08), cornerSize: .init(width: 3, height: 3))

        path.move(to: CGPoint(x: w * 0.28, y: h * 0.19))
        path.addLine(to: CGPoint(x: w * 0.72, y: h * 0.19))
        path.addLine(to: CGPoint(x: w * 0.64, y: h * 0.51))
        path.addLine(to: CGPoint(x: w * 0.36, y: h * 0.51))
        path.closeSubpath()

        limb(&path, points: [
            (0.29, 0.2), (0.18, 0.22), (0.07, 0.55), (0.17, 0.58), (0.37, 0.29)
        ], w: w, h: h)
        limb(&path, points: [
            (0.71, 0.2), (0.82, 0.22), (0.93, 0.55), (0.83, 0.58), (0.63, 0.29)
        ], w: w, h: h)
        limb(&path, points: [
            (0.36, 0.48), (0.5, 0.5), (0.46, 0.98), (0.32, 0.98), (0.29, 0.7)
        ], w: w, h: h)
        limb(&path, points: [
            (0.64, 0.48), (0.5, 0.5), (0.54, 0.98), (0.68, 0.98), (0.71, 0.7)
        ], w: w, h: h)

        return path
    }

    private func limb(_ path: inout Path, points: [(CGFloat, CGFloat)], w: CGFloat, h: CGFloat) {
        guard let first = points.first else { return }
        path.move(to: CGPoint(x: first.0 * w, y: first.1 * h))
        for point in points.dropFirst() {
            path.addLine(to: CGPoint(x: point.0 * w, y: point.1 * h))
        }
        path.closeSubpath()
    }
}

private struct MuscleRegionShape: Shape {
    var region: MuscleRegion
    var isFront: Bool

    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var path = Path()

        if isFront {
            switch region {
            case .chest:
                path.addEllipse(in: CGRect(x: w * 0.29, y: h * 0.2, width: w * 0.2, height: h * 0.11))
                path.addEllipse(in: CGRect(x: w * 0.51, y: h * 0.2, width: w * 0.2, height: h * 0.11))
            case .shoulders:
                path.addEllipse(in: CGRect(x: w * 0.18, y: h * 0.2, width: w * 0.15, height: h * 0.12))
                path.addEllipse(in: CGRect(x: w * 0.67, y: h * 0.2, width: w * 0.15, height: h * 0.12))
            case .arms:
                path.addRoundedRect(in: CGRect(x: w * 0.1, y: h * 0.29, width: w * 0.11, height: h * 0.22), cornerSize: .init(width: 6, height: 6))
                path.addRoundedRect(in: CGRect(x: w * 0.79, y: h * 0.29, width: w * 0.11, height: h * 0.22), cornerSize: .init(width: 6, height: 6))
            case .core:
                path.addRoundedRect(in: CGRect(x: w * 0.42, y: h * 0.31, width: w * 0.16, height: h * 0.17), cornerSize: .init(width: 4, height: 4))
            case .quads:
                path.addRoundedRect(in: CGRect(x: w * 0.31, y: h * 0.55, width: w * 0.15, height: h * 0.22), cornerSize: .init(width: 7, height: 7))
                path.addRoundedRect(in: CGRect(x: w * 0.54, y: h * 0.55, width: w * 0.15, height: h * 0.22), cornerSize: .init(width: 7, height: 7))
            case .calves:
                path.addRoundedRect(in: CGRect(x: w * 0.34, y: h * 0.79, width: w * 0.11, height: h * 0.17), cornerSize: .init(width: 6, height: 6))
                path.addRoundedRect(in: CGRect(x: w * 0.55, y: h * 0.79, width: w * 0.11, height: h * 0.17), cornerSize: .init(width: 6, height: 6))
            case .back, .glutes, .hamstrings:
                break
            }
        } else {
            switch region {
            case .shoulders:
                path.addEllipse(in: CGRect(x: w * 0.18, y: h * 0.2, width: w * 0.15, height: h * 0.12))
                path.addEllipse(in: CGRect(x: w * 0.67, y: h * 0.2, width: w * 0.15, height: h * 0.12))
            case .arms:
                path.addRoundedRect(in: CGRect(x: w * 0.1, y: h * 0.29, width: w * 0.11, height: h * 0.22), cornerSize: .init(width: 6, height: 6))
                path.addRoundedRect(in: CGRect(x: w * 0.79, y: h * 0.29, width: w * 0.11, height: h * 0.22), cornerSize: .init(width: 6, height: 6))
            case .back:
                path.move(to: CGPoint(x: w * 0.29, y: h * 0.23))
                path.addLine(to: CGPoint(x: w * 0.71, y: h * 0.23))
                path.addLine(to: CGPoint(x: w * 0.59, y: h * 0.47))
                path.addLine(to: CGPoint(x: w * 0.41, y: h * 0.47))
                path.closeSubpath()
            case .glutes:
                path.addEllipse(in: CGRect(x: w * 0.34, y: h * 0.49, width: w * 0.17, height: h * 0.12))
                path.addEllipse(in: CGRect(x: w * 0.49, y: h * 0.49, width: w * 0.17, height: h * 0.12))
            case .hamstrings:
                path.addRoundedRect(in: CGRect(x: w * 0.32, y: h * 0.61, width: w * 0.13, height: h * 0.18), cornerSize: .init(width: 7, height: 7))
                path.addRoundedRect(in: CGRect(x: w * 0.55, y: h * 0.61, width: w * 0.13, height: h * 0.18), cornerSize: .init(width: 7, height: 7))
            case .calves:
                path.addRoundedRect(in: CGRect(x: w * 0.34, y: h * 0.8, width: w * 0.11, height: h * 0.16), cornerSize: .init(width: 6, height: 6))
                path.addRoundedRect(in: CGRect(x: w * 0.55, y: h * 0.8, width: w * 0.11, height: h * 0.16), cornerSize: .init(width: 6, height: 6))
            case .chest, .core, .quads:
                break
            }
        }

        return path
    }
}

struct PlanOverviewCard: View {
    var plan: CutBulkPlan

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(plan.goal.title) plan")
                        .font(.headline)
                    Text(plan.summary)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Text(plan.targetMacros.calories.formatted())
                    .font(.title2.bold())
                Text("kcal")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                PlanStat(title: "Maint.", value: "\(plan.maintenanceCalories)")
                PlanStat(title: "Week", value: "\(plan.timeline.currentWeek)/\(plan.timeline.effectiveWeeks)")
                PlanStat(title: "Protein", value: "\(plan.weeklyAverageMacros.proteinGrams)g")
                PlanStat(title: "Status", value: plan.timeline.safetyStatus.title)
            }

            VStack(alignment: .leading, spacing: 8) {
                Label(
                    "\(abs(plan.weeklyWeightChangePounds), specifier: "%.1f") lb/week target",
                    systemImage: plan.goal == .cut ? "arrow.down.forward.circle" : "arrow.up.forward.circle"
                )
                if plan.timeline.hasWeightChangeProjection {
                    Label("Estimated target: \(plan.timeline.estimatedCompletionDate, style: .date)", systemImage: "flag.checkered")
                } else {
                    Label("Maintain intake and review training progress", systemImage: "flag.checkered")
                }
                Label("Review after \(plan.adjustmentWindowDays) days of weight and macro data", systemImage: "calendar.badge.clock")
                if plan.timeline.safetyStatus != .recommended {
                    Label(plan.timeline.safetyNote, systemImage: plan.timeline.safetyStatus == .unsafe ? "xmark.octagon" : "exclamationmark.triangle")
                }
            }
            .font(.caption)
            .foregroundStyle(plan.timeline.safetyStatus == .unsafe ? .red : .secondary)

            HStack(spacing: 8) {
                PlanStat(title: "Train day", value: "\(plan.trainingDayMacros.calories)")
                PlanStat(title: "Rest day", value: "\(plan.restDayMacros.calories)")
                PlanStat(title: "Carbs", value: "\(plan.weeklyAverageMacros.carbsGrams)g")
                PlanStat(title: "Fat", value: "\(plan.weeklyAverageMacros.fatGrams)g")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .reconCard()
    }
}

private struct PlanStat: View {
    var title: String
    var value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .reconCard(color: ReconTheme.raisedSurface)
    }
}

struct PlanGuidanceCard: View {
    var title: String
    var items: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
            ForEach(items, id: \.self) { item in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "checkmark.circle")
                        .font(.caption)
                        .foregroundStyle(ReconTheme.accentBright)
                        .padding(.top, 2)
                    Text(item)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .reconCard()
    }
}
