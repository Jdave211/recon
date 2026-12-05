import AuthenticationServices
import AVFoundation
import Foundation
import SwiftData
import SwiftUI
import UIKit

struct WelcomeView: View {
    @EnvironmentObject private var authSession: AuthSessionStore
    @Environment(\.scenePhase) private var scenePhase
    var onLocalContinue: (() -> Void)?

    @State private var showsTour = ProcessInfo.processInfo.arguments.contains("-reconTour")

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                WelcomeMediaBackground(isPlaying: scenePhase == .active)
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .zIndex(0)

                Color.black.opacity(0.12)
                    .frame(width: proxy.size.width, height: proxy.size.height)

                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.36), location: 0),
                        .init(color: .clear, location: 0.34),
                        .init(color: .black.opacity(0.18), location: 0.62),
                        .init(color: .black.opacity(0.9), location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(width: proxy.size.width, height: proxy.size.height)

                VStack(spacing: 0) {
                    Color.clear
                        .frame(height: proxy.size.height * 0.24)

                    VStack(spacing: 10) {
                        (Text("re").foregroundColor(.white)
                            + Text("’").foregroundColor(.white)
                            + Text("con").foregroundColor(.white))
                            .font(.custom("ChalkboardSE-Regular", fixedSize: 54))

                        (Text("Build your ").foregroundColor(.white.opacity(0.86))
                            + Text("best").foregroundColor(ReconTheme.accentBright)
                            + Text(" self").foregroundColor(.white.opacity(0.86))
                            + Text(".").foregroundColor(.white.opacity(0.86)))
                            .font(.title3.weight(.semibold))
                    }
                    .shadow(color: .black.opacity(0.55), radius: 14, y: 4)

                    Spacer(minLength: 32)

                    VStack(spacing: 12) {
                        Button { showsTour = true } label: {
                            Text("Take a quick tour")
                                .font(.headline.weight(.semibold))
                                .foregroundStyle(Color.black.opacity(0.72))
                                .frame(maxWidth: .infinity)
                                .frame(height: 48)
                                .background(Color.white.opacity(0.76), in: Capsule())
                        }
                        .buttonStyle(.plain)

                        appleAccessButton
                    }
                    .padding(.bottom, max(proxy.safeAreaInsets.bottom, 34) + 42)
                }
                .padding(.horizontal, 40)
                .frame(width: proxy.size.width, height: proxy.size.height)
                .zIndex(2)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .ignoresSafeArea()
        .fullScreenCover(isPresented: $showsTour) {
            QuickTourView(onStart: {
                showsTour = false
                onLocalContinue?()
            })
        }
        .alert("Couldn’t sign in", isPresented: Binding(
            get: { authSession.lastError != nil },
            set: { if !$0 { authSession.clearError() } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(authSession.lastError ?? "Please try again.")
        }
    }

    @ViewBuilder
    private var appleAccessButton: some View {
        if let onLocalContinue {
            Button(action: onLocalContinue) {
                HStack(spacing: 9) {
                    Image(systemName: "apple.logo")
                        .font(.system(size: 19, weight: .semibold))
                    Text("Sign in with Apple")
                        .font(.headline.weight(.semibold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(.black, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Continue to plan setup")
        } else {
            SignInWithAppleButton(.signIn) { request in
                authSession.prepareAppleRequest(request)
            } onCompletion: { result in
                Task { await authSession.completeAppleSignIn(result) }
            }
            .signInWithAppleButtonStyle(.black)
            .frame(height: 48)
            .clipShape(Capsule())
            .accessibilityHint("Sign in, then continue to plan setup")
        }
    }
}

private struct WelcomeMediaBackground: View {
    var isPlaying: Bool

    var body: some View {
        if let url = Bundle.main.url(forResource: "WelcomeLoop", withExtension: "mp4") {
            LoopingBackgroundVideo(url: url, isPlaying: isPlaying)
        } else {
            WelcomeBackgroundImage()
        }
    }
}

private struct LoopingBackgroundVideo: UIViewRepresentable {
    var url: URL
    var isPlaying: Bool

    func makeUIView(context: Context) -> LoopingPlayerView {
        LoopingPlayerView(url: url)
    }

    func updateUIView(_ view: LoopingPlayerView, context: Context) {
        isPlaying ? view.play() : view.pause()
    }

    static func dismantleUIView(_ view: LoopingPlayerView, coordinator: Void) {
        view.pause()
    }
}

private final class LoopingPlayerView: UIView {
    private let queuePlayer = AVQueuePlayer()
    private var looper: AVPlayerLooper?

    override class var layerClass: AnyClass {
        AVPlayerLayer.self
    }

    private var playerLayer: AVPlayerLayer {
        layer as! AVPlayerLayer
    }

    init(url: URL) {
        super.init(frame: .zero)
        backgroundColor = .black
        queuePlayer.isMuted = true
        queuePlayer.actionAtItemEnd = .none
        playerLayer.player = queuePlayer
        playerLayer.videoGravity = .resizeAspectFill
        looper = AVPlayerLooper(player: queuePlayer, templateItem: AVPlayerItem(url: url))
        queuePlayer.play()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func play() {
        queuePlayer.play()
    }

    func pause() {
        queuePlayer.pause()
    }

    deinit {
        queuePlayer.pause()
    }
}

private struct WelcomeBackgroundImage: View {
    var body: some View {
        Group {
            if let path = Bundle.main.path(forResource: "WelcomeGym", ofType: "jpg"),
               let image = UIImage(contentsOfFile: path) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ReconTheme.canvas
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .accessibilityHidden(true)
    }
}

private struct QuickTourView: View {
    @Environment(\.dismiss) private var dismiss
    var onStart: () -> Void

    @State private var page: Int

    init(onStart: @escaping () -> Void) {
        self.onStart = onStart
        let arguments = ProcessInfo.processInfo.arguments
        let requestedPage = arguments.firstIndex(of: "-reconTourPage")
            .flatMap { index in
                arguments.indices.contains(index + 1) ? Int(arguments[index + 1]) : nil
            }
        _page = State(initialValue: min(max(requestedPage ?? 0, 0), 2))
    }

    private let pages = [
        TourPage(
            scene: .plan,
            eyebrow: "PLAN",
            title: "A lifting plan that fits your week",
            detail: "Pick your training goal, equipment, and the days you can lift.",
            actionTitle: "See today"
        ),
        TourPage(
            scene: .execute,
            eyebrow: "EXECUTE",
            title: "Show up and lift",
            detail: "Open Today for the next workout. Log your sets and swap exercises if the equipment is busy.",
            actionTitle: "See progress"
        ),
        TourPage(
            scene: .adapt,
            eyebrow: "ADAPT",
            title: "See how training is going",
            detail: "Review your sessions and check-ins, then adjust your plan when your schedule changes.",
            actionTitle: "Build my plan"
        )
    ]

    var body: some View {
        ZStack {
            ReconTheme.canvas.ignoresSafeArea()

            VStack(spacing: 0) {
                HStack(spacing: 16) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(ReconTheme.warmWhite)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Close tour")

                    HStack(spacing: 6) {
                        ForEach(pages.indices, id: \.self) { index in
                            Capsule()
                                .fill(index <= page ? ReconTheme.accentBright : Color.white.opacity(0.14))
                                .frame(maxWidth: .infinity)
                                .frame(height: 5)
                        }
                    }

                    Text("\(page + 1)/\(pages.count)")
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 34, alignment: .trailing)
                }
                .padding(.top, 8)

                TabView(selection: $page) {
                    ForEach(Array(pages.enumerated()), id: \.offset) { index, tourPage in
                        TourPageView(page: tourPage)
                            .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                ReconPrimaryButton(
                    title: pages[page].actionTitle,
                    systemImage: "arrow.right"
                ) {
                    if page == pages.count - 1 {
                        onStart()
                    } else {
                        withAnimation(.snappy) { page += 1 }
                    }
                }
                .padding(.bottom, 8)
            }
            .padding(.horizontal, 24)
        }
    }
}

private enum TourScene: Hashable {
    case plan
    case execute
    case adapt
}

private struct TourPage: Hashable {
    var scene: TourScene
    var eyebrow: String
    var title: String
    var detail: String
    var actionTitle: String
}

private struct TourPageView: View {
    var page: TourPage

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 10) {
                Text(page.eyebrow)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(ReconTheme.accentBright)
                Text(page.title)
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(ReconTheme.warmWhite)
                    .fixedSize(horizontal: false, vertical: true)
                Text(page.detail)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Group {
                switch page.scene {
                case .plan:
                    TourPlanPreview()
                case .execute:
                    TourExecutionPreview()
                case .adapt:
                    TourProgressPreview()
                }
            }
            .frame(maxHeight: .infinity)
        }
        .padding(.top, 28)
        .padding(.bottom, 20)
    }
}

private struct TourPlanPreview: View {
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Label("Cut", systemImage: "arrow.down.right")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(ReconTheme.accent, in: RoundedRectangle(cornerRadius: 8))

                Label("Bulk", systemImage: "arrow.up.right")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .overlay {
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.white.opacity(0.14), lineWidth: 1)
                    }
            }
            .padding(.bottom, 28)

            HStack(alignment: .lastTextBaseline) {
                TourWeightValue(label: "START", value: "185", unit: "lb")

                Spacer()

                VStack(spacing: 7) {
                    Text("8 WEEKS")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(ReconTheme.accentBright)
                    HStack(spacing: 3) {
                        ForEach(0..<8, id: \.self) { index in
                            Capsule()
                                .fill(index < 5 ? ReconTheme.accentBright : Color.white.opacity(0.16))
                                .frame(width: 13, height: 4)
                        }
                    }
                }
                .padding(.bottom, 8)

                Spacer()

                TourWeightValue(label: "TARGET", value: "170", unit: "lb")
            }

            Divider()
                .overlay(Color.white.opacity(0.12))
                .padding(.vertical, 24)

            HStack(spacing: 12) {
                TourMetric(label: "CALORIES", value: "2,210")
                TourMetric(label: "PROTEIN", value: "170 g")
                TourMetric(label: "GYM", value: "4 days")
            }

            Spacer(minLength: 8)

            HStack(spacing: 8) {
                Image(systemName: "calendar.badge.clock")
                    .foregroundStyle(ReconTheme.accentBright)
                Text("Base  ·  Build  ·  Push  ·  Reassess")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.top, 8)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Example cut plan from 185 to 170 pounds over 8 weeks")
    }
}

private struct TourWeightValue: View {
    var label: String
    var value: String
    var unit: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
            HStack(alignment: .lastTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(ReconTheme.warmWhite)
                Text(unit)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct TourMetric: View {
    var label: String
    var value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline.weight(.bold))
                .foregroundStyle(ReconTheme.warmWhite)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct TourExecutionPreview: View {
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("TODAY")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(ReconTheme.accentBright)
                    Text("Three priorities")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(ReconTheme.warmWhite)
                }

                Spacer()

                Text("THU 8")
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(.secondary)
            }
            .padding(.bottom, 12)

            TourExecutionRow(
                icon: "dumbbell.fill",
                title: "Upper strength",
                detail: "5 exercises  ·  about 52 min",
                progress: 0.0,
                trailing: "Start"
            )

            TourExecutionRow(
                icon: "fork.knife",
                title: "Calories & protein",
                detail: "1,820 / 2,210 kcal  ·  142 / 170 g",
                progress: 0.82,
                trailing: "82%"
            )

            TourExecutionRow(
                icon: "figure.walk",
                title: "Daily movement",
                detail: "6,420 / 8,000 steps",
                progress: 0.8,
                trailing: "1,580 left"
            )

            Spacer(minLength: 16)

            HStack(spacing: 10) {
                Image(systemName: "bolt.fill")
                    .foregroundStyle(ReconTheme.accentBright)
                Text("One day at a time. Everything supports the same goal.")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.top, 8)
    }
}

private struct TourExecutionRow: View {
    var icon: String
    var title: String
    var detail: String
    var progress: Double
    var trailing: String

    var body: some View {
        VStack(spacing: 12) {
            Divider()
                .overlay(Color.white.opacity(0.1))

            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(ReconTheme.accentBright)
                    .frame(width: 32)

                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(title)
                            .font(.headline.weight(.bold))
                            .foregroundStyle(ReconTheme.warmWhite)
                        Spacer()
                        Text(trailing)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(progress == 0 ? ReconTheme.accentBright : .secondary)
                    }

                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if progress > 0 {
                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.1))
                                Capsule()
                                    .fill(ReconTheme.accentBright)
                                    .frame(width: proxy.size.width * progress)
                            }
                        }
                        .frame(height: 5)
                    }
                }
            }
            .padding(.vertical, 4)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct TourProgressPreview: View {
    var body: some View {
        VStack(spacing: 20) {
            HStack(spacing: 24) {
                ZStack {
                    Circle()
                        .stroke(Color.white.opacity(0.1), lineWidth: 14)
                    Circle()
                        .trim(from: 0, to: 0.64)
                        .stroke(
                            ReconTheme.progressColor(0.64),
                            style: StrokeStyle(lineWidth: 14, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))

                    VStack(spacing: 1) {
                        Text("64%")
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .foregroundStyle(ReconTheme.warmWhite)
                        Text("TO GOAL")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 142, height: 142)

                VStack(alignment: .leading, spacing: 9) {
                    Text("ON PACE")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(ReconTheme.progressColor(0.64))
                    Text("Week 5 of 8")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(ReconTheme.warmWhite)
                    Text("5.4 lb down\n9.6 lb to go")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }

            Divider()
                .overlay(Color.white.opacity(0.1))

            HStack(spacing: 12) {
                TourMetric(label: "WEIGHT", value: "-0.8 lb")
                TourMetric(label: "TRAINING", value: "3 / 3")
                TourMetric(label: "PROTEIN", value: "5 / 7")
            }

            Divider()
                .overlay(Color.white.opacity(0.1))

            HStack(spacing: 12) {
                Image(systemName: "equal.circle.fill")
                    .font(.title2)
                    .foregroundStyle(ReconTheme.progressColor(0.64))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Keep the plan steady")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(ReconTheme.warmWhite)
                    Text("Your trend and execution support the current targets.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 4)
        }
        .padding(.top, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Example progress review, 64 percent to goal and on pace")
    }
}

struct OnboardingDraft: Codable, Equatable {
    static let schemaVersion = 13

    var version = schemaVersion
    var stepRaw = 0
    var goal: GoalType?
    var sex: BiologicalSex?
    var age = 28
    var feet = 5
    var inches = 10
    var weight = 185.0
    var measurementSystemRaw = "us"
    var targetWeight = 170.0
    var hasCustomizedTargetWeight = false
    var usesCustomTimeline: Bool?
    var paceDifficultyRaw: String?
    var desiredWeeks = 8
    var activityLevel: ActivityLevel?
    var experience: TrainingExperience?
    var equipment: Set<EquipmentAccess> = []
    var requestedTrainingDayCount: Int?
    var trainingDays: Set<Int> = []
    var wantsCardio = false
    var gymSessionMinutes: Int?
    var preferredConditioning: Set<ConditioningActivity> = []
    var preferredSport: PreferredSport?
    var preferredSports: Set<PreferredSport>?
    var openToConditioningSuggestions = false
    var anatomyPriorities: [MuscleRegion: AnatomyPriority] = [:]
    var morphSettings = AnatomyMorphSettings.neutral
    var bodyGoalMix = 1.0
    var bodyGoalAngleRaw = AnatomyViewAngle.front.rawValue
    var mappedBodyMeasurements: [BodyScanMeasurementValue] = []
    var bodyMappingConfidence: Double?
    var bodyMappingSourceRaw: String?
    var profileID: UUID?
    var planGenerationRequestID: UUID?
    var planGenerationInputHash: String?
    var generatedProgramData: Data?
}

enum OnboardingDraftStore {
    static let storageKey = "recon.onboardingDraft.v1"

    static func load(defaults: UserDefaults = .standard) -> OnboardingDraft? {
        guard let data = defaults.data(forKey: storageKey),
              var draft = try? JSONDecoder().decode(OnboardingDraft.self, from: data) else { return nil }
        if draft.version == 1 {
            if draft.stepRaw >= 6 { draft.stepRaw += 1 }
            draft.version = 2
        }
        if draft.version == 2 {
            let reorderedSteps = [0: 0, 1: 1, 2: 2, 3: 3, 4: 10, 5: 7, 6: 11, 7: 8, 8: 4, 9: 5, 10: 6, 11: 9]
            draft.stepRaw = reorderedSteps[draft.stepRaw] ?? 0
            draft.version = 3
        }
        if draft.version == 3 {
            let reorderedSteps = [0: 0, 1: 1, 2: 2, 3: 3, 4: 7, 5: 8, 6: 9, 7: 5, 8: 10, 9: 11, 10: 4, 11: 6]
            draft.stepRaw = reorderedSteps[draft.stepRaw] ?? 0
            draft.version = 4
        }
        if draft.version == 4 {
            let reorderedSteps = [0: 0, 1: 1, 2: 2, 3: 3, 4: 4, 5: 5, 6: 6, 7: 7, 8: 10, 9: 8, 10: 9, 11: 11]
            draft.stepRaw = reorderedSteps[draft.stepRaw] ?? 0
            draft.version = 5
        }
        if draft.version == 5 {
            let reorderedSteps = [0: 0, 1: 1, 2: 2, 3: 3, 4: 5, 5: 4, 6: 6, 7: 7, 8: 8, 9: 9, 10: 10, 11: 11]
            draft.stepRaw = reorderedSteps[draft.stepRaw] ?? 0
            draft.version = 6
        }
        if draft.version == 6 {
            let reorderedSteps = [0: 0, 1: 1, 2: 2, 3: 3, 4: 4, 5: 5, 6: 5, 7: 6, 8: 7, 9: 8, 10: 9, 11: 10]
            draft.stepRaw = reorderedSteps[draft.stepRaw] ?? 0
            draft.version = 7
        }
        if draft.version == 7 {
            let reorderedSteps = [0: 0, 1: 1, 2: 2, 3: 3, 4: 4, 5: 5, 6: 6, 7: 6, 8: 7, 9: 8, 10: 9]
            draft.stepRaw = reorderedSteps[draft.stepRaw] ?? 0
            draft.version = 8
        }
        if draft.version == 8 {
            let reorderedSteps = [0: 0, 1: 1, 2: 2, 3: 3, 4: 4, 5: 4, 6: 4, 7: 6, 8: 7, 9: 7]
            draft.stepRaw = reorderedSteps[draft.stepRaw] ?? 0
            draft.version = 9
        }
        if draft.version == 9 {
            let reorderedSteps = [0: 0, 1: 1, 2: 2, 3: 3, 4: 5, 5: 4, 6: 6, 7: 7]
            draft.stepRaw = reorderedSteps[draft.stepRaw] ?? 0
            draft.version = 10
        }
        if draft.version == 10 {
            draft.version = 11
        }
        if draft.version == 11 {
            if draft.stepRaw >= 6 { draft.stepRaw += 1 }
            draft.version = 12
        }
        if draft.version == 12 {
            let redesignedSteps = [0: 0, 1: 1, 2: 3, 3: 4, 4: 8, 5: 9, 6: 10, 7: 11, 8: 12]
            draft.stepRaw = redesignedSteps[draft.stepRaw] ?? 0
            draft.requestedTrainingDayCount = draft.trainingDays.isEmpty ? nil : draft.trainingDays.count
            draft.version = OnboardingDraft.schemaVersion
        }
        guard draft.version == OnboardingDraft.schemaVersion else { return nil }
        return draft
    }

    static func save(_ draft: OnboardingDraft, defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(draft) else { return }
        defaults.set(data, forKey: storageKey)
    }

    static func clear(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: storageKey)
    }
}

struct OnboardingView: View {
    @Query(sort: \DailyActivitySummary.date) private var activitySummaries: [DailyActivitySummary]
    private let onComplete: (() -> Void)?
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var authSession: AuthSessionStore

    @State private var step: LiftingOnboardingStep = .dateOfBirth
    @State private var intent: LiftingGoalIntent?
    @State private var selectedPreset: LiftingPlanPreset?
    @State private var lastLifted: LiftingRecency?
    @State private var sex: BiologicalSex?
    @State private var birthDate = Calendar.current.date(byAdding: .year, value: -28, to: .now) ?? .now
    @State private var hasSelectedBirthDate = false
    @State private var showsBirthDatePicker = false
    @State private var exerciseHabit: ExerciseHabit?
    @State private var measurementSystem: OnboardingMeasurementSystem = .us
    @State private var feet = 5
    @State private var inches = 10
    @State private var weight = 185.0
    @State private var targetWeight = 195.0
    @State private var hasCustomizedTargetWeight = false
    @State private var equipment: Set<EquipmentAccess> = [.fullGym]
    @State private var gymSessionMinutes: Int?
    @State private var requestedTrainingDayCount: Int?
    @State private var availableDays = Set(1...7)
    @State private var anatomyPriorities: [MuscleRegion: AnatomyPriority] = [:]
    @State private var startDate = Calendar.current.startOfDay(for: .now)
    @State private var usesCustomStartDate = false
    @State private var planLengthWeeks: Int?
    @State private var showsCustomPlanLength = false
    @State private var showsPlanLengthInfo = false
    @State private var showsRecommendationInfo = false
    @State private var selectedRecommendationIndex = 0
    @State private var planSelectionPulse = false
    @State private var planPhotoSeed = Int.random(in: 0..<10_000)
    @State private var showsAllPlans = false
    @State private var planDetailPreset: LiftingPlanPreset?
    @State private var showsExitConfirmation = false
    @State private var hasRestoredDraft = false
    @State private var hasCompletedOnboarding = false
    @State private var interactionFeedback = 0
    @State private var saveErrorMessage: String?
    @State private var profileID = UUID()
    @State private var planGenerationRequestID: UUID?
    @State private var planGenerationInputHash: String?
    @State private var generatedProgram: GeneratedWorkoutProgram?
    @State private var generationState: LiftingPlanBuildState = .idle
    @State private var generationTask: Task<Void, Never>?
    @State private var showsOptionalPlanDetails = false

    private static let programEncoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static let programDecoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    init(onComplete: (() -> Void)? = nil) {
        self.onComplete = onComplete
        if let storedID = UserDefaults.standard.string(forKey: "recon.restartProfileID"),
           let existingID = UUID(uuidString: storedID) {
            _profileID = State(initialValue: existingID)
        }
#if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        let requestedStep = arguments.firstIndex(of: "-reconOnboardingStep")
            .flatMap { arguments.indices.contains($0 + 1) ? Int(arguments[$0 + 1]) : nil }
            .flatMap(LiftingOnboardingStep.init(rawValue:))
        _step = State(initialValue: requestedStep ?? .dateOfBirth)
        if arguments.contains("-reconMetric") {
            _measurementSystem = State(initialValue: .metric)
        }
#endif
    }

    var body: some View {
        ZStack {
            LiftingOnboardingStyle.canvas.ignoresSafeArea()

            VStack(spacing: 0) {
                if step != .dateOfBirth {
                    liftingHeader
                }

                liftingContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                liftingFooter
            }

            if generationState.isBuilding {
                ReconPlanGenerationLoader(preset: resolvedPreset)
                    .safeAreaInset(edge: .bottom) {
                        if generationTask != nil {
                            Button("Back to plan preview") { generationTask?.cancel() }
                                .buttonStyle(.bordered)
                                .padding()
                        }
                    }
                    .transition(.opacity)
                    .zIndex(10)
            }
        }
        .animation(.easeInOut(duration: 0.22), value: generationState.isBuilding)
        .preferredColorScheme(.dark)
        .sensoryFeedback(.selection, trigger: interactionFeedback)
        .onAppear {
            restoreLiftingDraftIfNeeded()
#if DEBUG
            UserDefaults.standard.set("onboarding", forKey: "recon.lastPresentedRoute")
#endif
            if let requestedDebugLiftingStep {
                step = requestedDebugLiftingStep
            }
        }
        .onChange(of: liftingDraft) { _, draft in
            guard hasRestoredDraft, !hasCompletedOnboarding else { return }
            LiftingOnboardingDraftStore.save(draft)
        }
        .task {
#if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-reconVerifyOnboardingPlan") {
                restoreLiftingDraftIfNeeded()
                step = .summary
                await buildLiftingPlan()
            }
#endif
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase != .active else { return }
            persistLiftingDraft()
        }
        .sheet(isPresented: $showsAllPlans) {
            allPlansSheet
        }
        .sheet(item: $planDetailPreset) { preset in
            LiftingPlanLearnMoreSheet(preset: preset)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showsBirthDatePicker) {
            birthDatePickerSheet
        }
        .alert("Leave setup?", isPresented: $showsExitConfirmation) {
            Button("Keep going", role: .cancel) {}
            Button("Start over", role: .destructive) { resetOnboarding() }
        } message: {
            Text("Your choices are saved if you keep going. Starting over clears them.")
        }
        .alert("Couldn't build your plan", isPresented: Binding(
            get: { saveErrorMessage != nil },
            set: { if !$0 { saveErrorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(saveErrorMessage ?? "Please try again.")
        }
    }

    private var liftingHeader: some View {
        ZStack {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(LiftingOnboardingStyle.progressTrack)
                    Capsule()
                        .fill(LiftingOnboardingStyle.primaryText)
                        .frame(width: proxy.size.width * onboardingProgress)
                        .animation(.snappy(duration: 0.25), value: step)
                }
            }
            .frame(width: 140)
            .frame(height: 5)

            HStack(spacing: 0) {
                Button {
                    goBack()
                } label: {
                    Image(systemName: "arrow.left")
                        .font(.system(size: 25, weight: .medium))
                        .frame(width: 44, height: 44)
                }
                .foregroundStyle(LiftingOnboardingStyle.primaryText)
                .accessibilityLabel("Back")

                Spacer(minLength: 0)

                Button {
                    showsExitConfirmation = true
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 25, weight: .medium))
                        .frame(width: 44, height: 44)
                }
                .foregroundStyle(LiftingOnboardingStyle.primaryText)
                .accessibilityLabel("Close setup")
            }
            .padding(.leading, 6)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 6)
        .padding(.bottom, 12)
        .background(LiftingOnboardingStyle.canvas)
    }

    private var liftingContent: some View {
        ScrollView {
            liftingStepContent
                .padding(.horizontal, step == .recommendation ? 0 : 16)
                .padding(.top, step == .dateOfBirth ? 32 : 10)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .scrollIndicators(.hidden)
        .id(step)
    }

    @ViewBuilder
    private var liftingFooter: some View {
        VStack(spacing: 10) {
            if step == .recommendation {
                LiftingOnboardingButton(title: "Select plan", isEnabled: selectedPreset != nil) {
                    advance()
                }
                .scaleEffect(planSelectionPulse ? 0.975 : 1)
                .brightness(planSelectionPulse ? 0.08 : 0)

                Button("View all plans") {
                    showsAllPlans = true
                }
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(LiftingOnboardingStyle.primaryText)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .overlay {
                    Capsule().stroke(LiftingOnboardingStyle.progressTrack, lineWidth: 1)
                }
            } else {
                LiftingOnboardingButton(
                    title: footerTitle,
                    isEnabled: canAdvance && !generationState.isBuilding,
                    showsProgress: generationState.isBuilding
                ) {
                    advance()
                }

                if step == .gender || step == .health {
                    Button("Maybe later") {
                        if step == .gender, sex == nil {
                            sex = .preferNotToSay
                        }
                        advance()
                    }
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(LiftingOnboardingStyle.primaryText)
                    .frame(height: 34)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 4)
        .background(LiftingOnboardingStyle.canvas)
    }

    private var footerTitle: String {
        guard step == .summary else { return "Continue" }
        if generatedProgram?.requestHash == currentPlanRequestHash { return "Start my plan" }
        if case .failed = generationState { return "Resume plan setup" }
        if generationState.isBuilding { return "Building your plan…" }
        return planGenerationRequestID == nil ? "Generate my plan" : "Resume plan setup"
    }

    @ViewBuilder
    private var liftingStepContent: some View {
        switch step {
        case .dateOfBirth: dateOfBirthStep
        case .goal: liftingGoalStep
        case .recommendation: liftingRecommendationStep
        case .lastLifted: lastLiftedStep
        case .gender: genderStep
        case .trainingHistory: liftingHistoryStep
        case .units: liftingUnitsStep
        case .height: liftingHeightStep
        case .weight: liftingWeightStep
        case .target: liftingTargetStep
        case .equipment: liftingEquipmentStep
        case .activityLevel: liftingFrequencyStep
        case .sessionLength: liftingFrequencyStep
        case .frequency: liftingFrequencyStep
        case .availability: liftingAvailabilityStep
        case .muscleFocus: liftingMuscleFocusStep
        case .health: liftingHealthStep
        case .startDate: liftingStartDateStep
        case .length: liftingLengthStep
        case .summary: liftingSummaryStep
        }
    }

    private var liftingGoalStep: some View {
        LiftingStepLayout(
            title: "What is your goal?",
            subtitle: "Pick the goal that suits you best."
        ) {
            VStack(spacing: 12) {
                ForEach(LiftingGoalIntent.onboardingChoices) { option in
                    LiftingGoalRow(intent: option, isSelected: intent == option) {
                        selectIntent(option)
                    }
                }
            }
        }
    }

    private var liftingRecommendationStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top, spacing: 14) {
                Text("Based on your goal, we recommend")
                    .font(LiftingOnboardingStyle.titleFont)
                    .foregroundStyle(LiftingOnboardingStyle.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button {
                    showsRecommendationInfo = true
                } label: {
                    Image(systemName: "questionmark.circle")
                        .font(.system(size: 25, weight: .medium))
                        .foregroundStyle(LiftingOnboardingStyle.primaryText)
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("About these recommendations")
            }
            .padding(.horizontal, 16)

            TabView(selection: $selectedRecommendationIndex) {
                ForEach(Array(recommendedPresets.enumerated()), id: \.element.id) { index, preset in
                    LiftingPlanCard(
                        preset: preset,
                        photoStem: recommendationPhotoStems[index],
                        onLearnMore: { planDetailPreset = preset }
                    )
                        .frame(height: 400)
                        .padding(.horizontal, 20)
                        .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: 400)
            .onChange(of: selectedRecommendationIndex) { _, index in
                guard recommendedPresets.indices.contains(index) else { return }
                selectedPreset = recommendedPresets[index]
                withAnimation(.easeOut(duration: 0.08)) { planSelectionPulse = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.72)) {
                        planSelectionPulse = false
                    }
                }
                interactionFeedback += 1
            }
            .sensoryFeedback(.impact(weight: .medium), trigger: selectedRecommendationIndex)

            HStack(spacing: 10) {
                ForEach(recommendedPresets.indices, id: \.self) { index in
                    Circle()
                        .fill(index == selectedRecommendationIndex
                              ? LiftingOnboardingStyle.accent
                              : LiftingOnboardingStyle.progressTrack)
                        .frame(width: 10, height: 10)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .onAppear { syncSelectedRecommendation() }
        .alert("Why these plans?", isPresented: $showsRecommendationInfo) {
            Button("Got it", role: .cancel) {}
        } message: {
            Text("Recon checks your equipment, session time and weekly schedule before comparing goals and training history. Your time away controls the opening ramp. Muscle and strength goals also receive different nutrition targets from a bulk.")
        }
    }

    private var lastLiftedStep: some View {
        LiftingStepLayout(
            title: "How long has it been since you last lifted?",
            subtitle: "This helps us tailor your plan to where you are right now."
        ) {
            VStack(spacing: 12) {
                ForEach(LiftingRecency.allCases) { option in
                    LiftingChoiceRow(title: option.title, isSelected: lastLifted == option) {
                        lastLifted = option
                        if option == .neverLifted {
                            exerciseHabit = .rarely
                        }
                        interactionFeedback += 1
                    }
                }
            }
        }
    }

    private var genderStep: some View {
        LiftingStepLayout(
            title: "What's your gender?",
            subtitle: "Help us give you a more personalized experience."
        ) {
            VStack(spacing: 12) {
                ForEach(BiologicalSex.allCases) { option in
                    LiftingChoiceRow(title: option.title, isSelected: sex == option) {
                        sex = option
                        interactionFeedback += 1
                    }
                }
            }
        }
    }

    private var dateOfBirthStep: some View {
        LiftingStepLayout(
            title: "Welcome to Recon!\nWhat's your date of birth?",
            subtitle: "We'll use this to personalize your training intensity, reduce injury risk, and keep younger users safe."
        ) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Date of birth")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(LiftingOnboardingStyle.primaryText)

                Button {
                    showsBirthDatePicker = true
                } label: {
                    Text(hasSelectedBirthDate
                         ? birthDate.formatted(.dateTime.month(.abbreviated).day().year())
                         : " ")
                        .font(.system(size: 18))
                        .foregroundStyle(LiftingOnboardingStyle.primaryText)
                        .padding(.horizontal, 18)
                        .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
                        .background(LiftingOnboardingStyle.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(LiftingOnboardingStyle.cardStroke, lineWidth: 1)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Choose date of birth")

                Text("Your date of birth or age will not appear on your profile publicly.")
                    .font(.system(size: 14))
                    .foregroundStyle(LiftingOnboardingStyle.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
        }
    }

    private var birthDatePickerSheet: some View {
        NavigationStack {
            DatePicker(
                "Date of birth",
                selection: $birthDate,
                in: allowedBirthDates,
                displayedComponents: .date
            )
            .datePickerStyle(.wheel)
            .labelsHidden()
            .tint(LiftingOnboardingStyle.accent)
            .padding(.horizontal, 16)
            .navigationTitle("Date of birth")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showsBirthDatePicker = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        hasSelectedBirthDate = true
                        showsBirthDatePicker = false
                        interactionFeedback += 1
                    }
                }
            }
        }
        .presentationDetents([.height(310)])
        .presentationBackground(LiftingOnboardingStyle.canvas)
    }

    private var liftingHistoryStep: some View {
        LiftingStepLayout(
            title: "How often do you lift?",
            subtitle: "Use your recent normal, not your best-ever month. We'll start with a workload you can recover from."
        ) {
            VStack(spacing: 12) {
                ForEach(ExerciseHabit.allCases) { option in
                    LiftingChoiceRow(title: option.title, isSelected: exerciseHabit == option) {
                        if exerciseHabit != option {
                            selectedPreset = nil
                            selectedRecommendationIndex = 0
                            generatedProgram = nil
                            generationState = .idle
                        }
                        exerciseHabit = option
                        interactionFeedback += 1
                    }
                }
            }
        }
    }

    private var liftingUnitsStep: some View {
        LiftingStepLayout(
            title: "Which units would you like your plan generated in?",
            subtitle: "Choose the same unit you want to use when logging your lifts."
        ) {
            VStack(spacing: 12) {
                LiftingChoiceRow(
                    title: "Pounds",
                    detail: "Example: Bench press 135 lb",
                    isSelected: measurementSystem == .us
                ) {
                    measurementSystem = .us
                    interactionFeedback += 1
                }
                LiftingChoiceRow(
                    title: "Kilograms",
                    detail: "Example: Bench press 60 kg",
                    isSelected: measurementSystem == .metric
                ) {
                    measurementSystem = .metric
                    interactionFeedback += 1
                }
            }
        }
    }

    private var liftingHeightStep: some View {
        LiftingStepLayout(
            title: "What's your height?",
            subtitle: "We'll use this to personalize your training and nutrition targets."
        ) {
            LiftingMeasurementPrompt(title: "Height", value: measurementSystem.formattedHeight(inches: heightInches)) {
                heightPicker
            }
        }
    }

    private var liftingWeightStep: some View {
        LiftingStepLayout(
            title: "What's your current weight?",
            subtitle: "This gives Recon a starting point for your plan."
        ) {
            LiftingMeasurementPrompt(title: "Current weight", value: measurementSystem.formattedWeight(pounds: weight)) {
                weightPicker
            }
        }
    }

    private var liftingTargetStep: some View {
        LiftingStepLayout(
            title: "What's your target weight?",
            subtitle: resolvedGoal == .cut
                ? "Choose a realistic first milestone. You can adjust it later."
                : "Choose a controlled target for this build."
        ) {
            VStack(spacing: 22) {
                Text(resolvedGoal == .cut ? "🎯" : "💪")
                    .font(.system(size: 54))
                    .accessibilityHidden(true)

                VStack(spacing: 5) {
                    Text(resolvedGoal == .cut ? "TARGET CUT" : "TARGET BULK")
                        .font(.caption.weight(.black))
                        .foregroundStyle(LiftingOnboardingStyle.secondaryText)
                    Text(measurementSystem.formattedWeight(pounds: targetWeight))
                        .font(.system(size: 36, weight: .bold))
                        .foregroundStyle(LiftingOnboardingStyle.accent)
                }

                Slider(
                    value: Binding(
                        get: { targetWeight },
                        set: {
                            targetWeight = $0
                            hasCustomizedTargetWeight = true
                        }
                    ),
                    in: targetWeightBounds.minimumPounds...max(targetWeightBounds.maximumPounds, targetWeightBounds.minimumPounds + 0.1),
                    step: measurementSystem.sliderStepPounds
                )
                .tint(LiftingOnboardingStyle.accent)

                HStack {
                    Text(measurementSystem.formattedWeight(pounds: targetWeightBounds.minimumPounds))
                    Spacer()
                    Text(measurementSystem.formattedWeight(pounds: targetWeightBounds.maximumPounds))
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(LiftingOnboardingStyle.secondaryText)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 22)
        }
    }

    private var liftingEquipmentStep: some View {
        LiftingStepLayout(
            title: "What equipment do you have access to?",
            subtitle: "We'll build the same coaching goal around the equipment you can reliably use."
        ) {
            VStack(spacing: 12) {
                ForEach([EquipmentAccess.fullGym, .dumbbells, .bodyweight]) { option in
                    LiftingChoiceRow(
                        title: option.title,
                        detail: equipmentDetail(for: option),
                        isSelected: equipment.contains(option)
                    ) {
                        equipment = [option]
                        interactionFeedback += 1
                    }
                }
            }
        }
    }

    private var liftingFrequencyStep: some View {
        LiftingStepLayout(
            title: "How many days per week would you like to lift?",
            subtitle: "Pick how many days you'd like to train most weeks. You'll have the flexibility to adjust this as needed."
        ) {
            VStack(spacing: 12) {
                ForEach(2...5, id: \.self) { count in
                    LiftingChoiceRow(title: "\(count) Days", isSelected: requestedTrainingDayCount == count) {
                        if requestedTrainingDayCount != count {
                            planLengthWeeks = nil
                            showsCustomPlanLength = false
                            generatedProgram = nil
                            generationState = .idle
                        }
                        requestedTrainingDayCount = count
                        if availableDays.count < count {
                            availableDays = defaultAvailableDays(for: count)
                        }
                        interactionFeedback += 1
                    }
                }
            }
        }
    }

    private var liftingAvailabilityStep: some View {
        LiftingStepLayout(
            title: "Which days of the week are you free to lift on?",
            subtitle: "Select every day available to you, spaced throughout the week, so we can choose the most effective training days."
        ) {
            VStack(alignment: .leading, spacing: 18) {
                Text("Please select at least \(requestedTrainingDayCount ?? 1) days to continue")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(LiftingOnboardingStyle.accent)

                LiftingWeekdayList(selection: $availableDays) {
                    interactionFeedback += 1
                }
                if canAdvance {
                    VStack(alignment: .leading, spacing: 5) {
                        Label("First week preview", systemImage: "calendar")
                            .font(.headline)
                        Text(firstWeekPreview)
                            .font(.subheadline)
                        Text("Exercises and starting loads are set when you build your plan.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(LiftingOnboardingStyle.surface, in: RoundedRectangle(cornerRadius: 14))
                }
            }
        }
        .onAppear {
            if availableDays.isEmpty { availableDays = Set(1...7) }
        }
    }

    private var firstWeekPreview: String {
        let calendar = Calendar.current
        let days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: startDate) }
            .filter { plannedTrainingDays.contains(calendar.component(.weekday, from: $0)) }
        return days.map { $0.formatted(.dateTime.weekday(.wide)) }.joined(separator: " · ")
    }

    private var liftingMuscleFocusStep: some View {
        LiftingStepLayout(
            title: "Any muscle groups to focus on?",
            subtitle: "Optional — choose up to three. Recon still trains your whole body."
        ) {
            LiftingMuscleFocusGrid(priorities: $anatomyPriorities)
        }
    }

    private var liftingHealthStep: some View {
        LiftingStepLayout(
            title: "Connect Apple Health.",
            subtitle: "Recon can use your steps and completed workouts to keep your plan realistic."
        ) {
            AppleHealthConnectionSection(isOnboarding: true)
                .padding(20)
                .background(LiftingOnboardingStyle.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private var liftingStartDateStep: some View {
        LiftingStepLayout(
            title: "When do you want to start your plan?",
            subtitle: "Pick a start date that suits you best (you can change this later)."
        ) {
            VStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 14) {
                    Text(startDate.formatted(.dateTime.month(.abbreviated).day().year()))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(LiftingOnboardingStyle.tertiaryText)
                    Text(startDateLabel)
                        .font(.system(size: 24))
                        .foregroundStyle(LiftingOnboardingStyle.primaryText)

                    HStack(spacing: 8) {
                        ForEach(QuickStartDate.allCases) { option in
                            Button(option.title) {
                                usesCustomStartDate = false
                                startDate = option.date
                                interactionFeedback += 1
                            }
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(isQuickStartSelected(option) ? LiftingOnboardingStyle.canvas : LiftingOnboardingStyle.primaryText)
                            .frame(maxWidth: .infinity)
                            .frame(height: 36)
                            .background(
                                isQuickStartSelected(option) ? LiftingOnboardingStyle.accent : LiftingOnboardingStyle.pill,
                                in: Capsule()
                            )
                        }
                    }
                }
                .padding(20)
                .background(LiftingOnboardingStyle.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(usesCustomStartDate ? LiftingOnboardingStyle.cardStroke : LiftingOnboardingStyle.accent, lineWidth: 3)
                }

                VStack(alignment: .leading, spacing: 12) {
                    Button {
                        usesCustomStartDate.toggle()
                        interactionFeedback += 1
                    } label: {
                        HStack {
                            Text("Custom")
                            Spacer()
                            Image(systemName: usesCustomStartDate ? "chevron.up" : "chevron.down")
                        }
                        .font(.system(size: 20))
                        .foregroundStyle(LiftingOnboardingStyle.primaryText)
                        .frame(height: 44)
                    }
                    .buttonStyle(.plain)

                    if usesCustomStartDate {
                        DatePicker(
                            "Start date",
                            selection: $startDate,
                            in: Calendar.current.startOfDay(for: .now)...,
                            displayedComponents: .date
                        )
                        .datePickerStyle(.graphical)
                        .tint(LiftingOnboardingStyle.accent)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(LiftingOnboardingStyle.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    private var liftingLengthStep: some View {
        VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 14) {
                    Text("How long do you want your plan to be?")
                        .font(LiftingOnboardingStyle.titleFont)
                        .foregroundStyle(LiftingOnboardingStyle.primaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button {
                        showsPlanLengthInfo = true
                    } label: {
                        Image(systemName: "questionmark.circle")
                            .font(.system(size: 25, weight: .medium))
                            .foregroundStyle(LiftingOnboardingStyle.primaryText)
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("About plan length")
                }

                Text("Choose how many weeks you want to train.")
                    .font(.system(size: 15))
                    .lineSpacing(3)
                    .foregroundStyle(LiftingOnboardingStyle.secondaryText)
            }

            VStack(spacing: 12) {
                ForEach(lengthOptions, id: \.self) { weeks in
                    let isRecommended = weeks == recommendedLength
                    let isSelected = planLengthWeeks == weeks && !showsCustomPlanLength
                    Button {
                        withAnimation(.snappy(duration: 0.24)) {
                            planLengthWeeks = weeks
                            showsCustomPlanLength = false
                        }
                        interactionFeedback += 1
                    } label: {
                        VStack(alignment: .leading, spacing: 7) {
                            Text(planEndDate(weeks: weeks).formatted(.dateTime.month(.abbreviated).day().year()))
                                .font(.caption.weight(.bold))
                                .foregroundStyle(LiftingOnboardingStyle.tertiaryText)
                            Text("\(weeks) Weeks")
                                .font(.system(size: 21))
                                .foregroundStyle(LiftingOnboardingStyle.primaryText)
                            Text("\(plannedTrainingDays.count) workouts/week · \(weeks * plannedTrainingDays.count) planned sessions")
                                .font(.system(size: 13))
                                .foregroundStyle(LiftingOnboardingStyle.secondaryText)
                            if isSelected {
                                Text(lengthOptionDescription(weeks: weeks))
                                    .font(.system(size: 15))
                                    .foregroundStyle(LiftingOnboardingStyle.tertiaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .transition(.opacity.combined(with: .move(edge: .top)))
                                if isRecommended {
                                    Text("Recon's pick for you")
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(LiftingOnboardingStyle.primaryText)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .background(LiftingOnboardingStyle.pill, in: Capsule())
                                        .transition(.opacity.combined(with: .move(edge: .top)))
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(20)
                        .background(LiftingOnboardingStyle.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(isSelected ? LiftingOnboardingStyle.accent : Color.clear, lineWidth: 3)
                        }
                    }
                    .buttonStyle(.plain)
                }

                VStack(alignment: .leading, spacing: 12) {
                    Button {
                        showsCustomPlanLength.toggle()
                        planLengthWeeks = clampedPlanLength(planLengthWeeks ?? recommendedLength)
                        interactionFeedback += 1
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Set a custom plan length")
                                    .font(.system(size: 20))
                                if showsCustomPlanLength {
                                    Text("\(customPlanLength.wrappedValue) weeks")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(LiftingOnboardingStyle.tertiaryText)
                                }
                            }
                            Spacer()
                            Image(systemName: showsCustomPlanLength ? "chevron.up" : "chevron.down")
                                .font(.system(size: 15, weight: .semibold))
                        }
                        .foregroundStyle(LiftingOnboardingStyle.primaryText)
                        .frame(minHeight: 54)
                    }
                    .buttonStyle(.plain)

                    if showsCustomPlanLength {
                        Picker("Plan length", selection: customPlanLength) {
                            ForEach(customPlanLengthRange, id: \.self) { weeks in
                                Text("\(weeks) weeks").tag(weeks)
                            }
                        }
                        .pickerStyle(.wheel)
                        .frame(height: 132)
                        .clipped()

                        if intent?.usesExplicitWeightTarget == true {
                            Text("The shortest available option stays within Recon's weight-change safety limit.")
                                .font(.system(size: 14))
                                .foregroundStyle(LiftingOnboardingStyle.tertiaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(LiftingOnboardingStyle.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(showsCustomPlanLength ? LiftingOnboardingStyle.accent : Color.clear, lineWidth: 3)
                }

                Text("You can change this later under ‘Manage Plan’")
                    .font(.system(size: 15))
                    .foregroundStyle(LiftingOnboardingStyle.secondaryText)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
            }
        }
        .onAppear {
            if planLengthWeeks == nil || !customPlanLengthRange.contains(planLengthWeeks ?? 0) { planLengthWeeks = recommendedLength }
            showsCustomPlanLength = planLengthWeeks.map { !lengthOptions.contains($0) } ?? false
        }
        .alert("About plan length", isPresented: $showsPlanLengthInfo) {
            Button("Got it", role: .cancel) {}
        } message: {
            Text("Recon recommends a training block long enough to make measurable progress without pretending your finish date is fixed. Custom lengths stay between the shortest and longest options shown, and you can change the length later.")
        }
    }

    private var liftingSummaryStep: some View {
        LiftingStepLayout(title: "Your plan is nearly ready!") {
            VStack(alignment: .leading, spacing: 22) {
                LiftingSummaryHero(
                    preset: resolvedPreset,
                    photoStem: LiftingPlanPhotoCatalog.photoStem(
                        for: resolvedPreset,
                        sex: sex,
                        seed: planPhotoSeed
                    )
                )
                    .frame(height: 310)

                Text(resolvedPreset.title)
                    .font(.system(size: 29, weight: .bold))
                    .foregroundStyle(LiftingOnboardingStyle.primaryText)

                VStack(alignment: .leading, spacing: 14) {
                    Label("\(resolvedPlanLength) weeks", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                    Label(planEndDate(weeks: resolvedPlanLength).formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year()), systemImage: "calendar")
                }
                .font(.system(size: 19))
                .foregroundStyle(LiftingOnboardingStyle.primaryText)
                .symbolRenderingMode(.monochrome)
                .tint(LiftingOnboardingStyle.accent)

                Text("Your plan is customized based on these details")
                    .font(.system(size: 16))
                    .foregroundStyle(LiftingOnboardingStyle.tertiaryText)

                VStack(alignment: .leading, spacing: 16) {
                    LiftingSummaryBullet(text: "You are available to lift on \(formattedAvailableDays)")
                    LiftingSummaryBullet(text: "You would like to lift \(requestedTrainingDayCount ?? 3) times per week")
                    LiftingSummaryBullet(text: anatomySummary)
                }

                DisclosureGroup("Start date, length, and muscle focus", isExpanded: $showsOptionalPlanDetails) {
                    VStack(alignment: .leading, spacing: 14) {
                        DatePicker("Start date", selection: $startDate,
                                   in: Calendar.current.startOfDay(for: .now)..., displayedComponents: .date)
                        Stepper("\(resolvedPlanLength) weeks", value: customPlanLength,
                                in: customPlanLengthRange)
                        LiftingMuscleFocusGrid(priorities: $anatomyPriorities)
                    }
                    .padding(.top, 10)
                }

                if let generatedProgram,
                   generatedProgram.requestHash == currentPlanRequestHash,
                   !generatedProgram.blocks.isEmpty {
                    LiftingProgramRoadmap(program: generatedProgram)
                }

                if case .failed(let failure) = generationState {
                    Text(failure.localizedDescription + " Your setup is saved on this device.")
                        .font(.subheadline)
                        .foregroundStyle(LiftingOnboardingStyle.secondaryText)
                }
            }
        }
    }

    private var allPlansSheet: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(Array(LiftingPlanPreset.allCases.enumerated()), id: \.element.id) { index, preset in
                        Button {
                            selectedPreset = preset
                            showsAllPlans = false
                            interactionFeedback += 1
                        } label: {
                            HStack(spacing: 14) {
                                ZStack {
                                    LiftingPlanPhoto(
                                        photoStem: LiftingPlanPhotoCatalog.photoStem(
                                            for: preset,
                                            sex: sex,
                                            seed: planPhotoSeed + index
                                        )
                                    )
                                    Color.black.opacity(0.26)
                                }
                                .frame(width: 72, height: 72)
                                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(preset.title)
                                        .font(.headline.weight(.bold))
                                        .foregroundStyle(LiftingOnboardingStyle.primaryText)
                                    Text(preset.shortDescription)
                                        .font(.subheadline)
                                        .foregroundStyle(LiftingOnboardingStyle.secondaryText)
                                        .multilineTextAlignment(.leading)
                                }
                                Spacer()
                                if selectedPreset == preset {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(LiftingOnboardingStyle.accent)
                                }
                            }
                            .padding(16)
                            .background(LiftingOnboardingStyle.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
            .background(LiftingOnboardingStyle.canvas.ignoresSafeArea())
            .navigationTitle("All lifting plans")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { showsAllPlans = false }
                }
            }
        }
        .presentationBackground(LiftingOnboardingStyle.canvas)
    }

    private var liftingDraft: LiftingOnboardingDraft {
        LiftingOnboardingDraft(
            stepRaw: step.rawValue,
            intent: intent,
            selectedPreset: selectedPreset,
            lastLifted: lastLifted,
            sex: sex,
            birthDate: birthDate,
            hasSelectedBirthDate: hasSelectedBirthDate,
            liftingHistory: nil,
            exerciseHabit: exerciseHabit,
            equipment: equipment,
            gymSessionMinutes: gymSessionMinutes,
            baselineActivityLevel: nil,
            measurementSystemRaw: measurementSystem.rawValue,
            feet: feet,
            inches: inches,
            weight: weight,
            targetWeight: targetWeight,
            hasCustomizedTargetWeight: hasCustomizedTargetWeight,
            requestedTrainingDayCount: requestedTrainingDayCount,
            availableDays: availableDays,
            anatomyPriorities: anatomyPriorities,
            startDate: startDate,
            usesCustomStartDate: usesCustomStartDate,
            planLengthWeeks: planLengthWeeks,
            profileID: profileID,
            planGenerationRequestID: planGenerationRequestID,
            planGenerationInputHash: planGenerationInputHash,
            generatedProgramData: generatedProgram.flatMap { try? Self.programEncoder.encode($0) },
            sessionLengthIsExplicit: gymSessionMinutes != nil
        )
    }

    private func restoreLiftingDraftIfNeeded() {
        guard !hasRestoredDraft else { return }
        defer { hasRestoredDraft = true }
        guard let draft = LiftingOnboardingDraftStore.load() else { return }

        let draftStep = LiftingOnboardingStep(rawValue: draft.stepRaw) ?? .dateOfBirth
        let normalizedDraftStep: LiftingOnboardingStep
        switch draftStep {
        case .sessionLength, .activityLevel: normalizedDraftStep = .frequency
        case .health, .muscleFocus, .startDate, .length: normalizedDraftStep = .summary
        default: normalizedDraftStep = draftStep
        }
        let restoredStep = requestedDebugLiftingStep ?? normalizedDraftStep
        let restoredIntent = draft.intent.flatMap { LiftingGoalIntent.onboardingChoices.contains($0) ? $0 : nil }
        step = restoredIntent == nil && restoredStep.rawValue > LiftingOnboardingStep.goal.rawValue
            ? .goal
            : restoredStep
        intent = restoredIntent
        selectedPreset = draft.selectedPreset
        lastLifted = draft.lastLifted
        sex = draft.sex
        birthDate = min(max(draft.birthDate, allowedBirthDates.lowerBound), allowedBirthDates.upperBound)
        hasSelectedBirthDate = draft.hasSelectedBirthDate
        exerciseHabit = draft.exerciseHabit ?? draft.liftingHistory?.exerciseHabitFallback
        if lastLifted == .neverLifted {
            exerciseHabit = .rarely
            if step == .trainingHistory { step = .equipment }
        }
        equipment = draft.equipment.flatMap { $0.isEmpty ? nil : $0 } ?? [.fullGym]
        // Older drafts wrote 60 even when the user never answered the retired question.
        let hasExplicitLength = draft.sessionLengthIsExplicit ?? (draft.gymSessionMinutes != nil && draft.gymSessionMinutes != 60)
        gymSessionMinutes = hasExplicitLength
            ? draft.gymSessionMinutes.flatMap { [30, 45, 60, 75].contains($0) ? $0 : nil }
            : nil
        measurementSystem = OnboardingMeasurementSystem(rawValue: draft.measurementSystemRaw) ?? .us
        feet = min(max(draft.feet, 4), 7)
        inches = min(max(draft.inches, 0), 11)
        weight = min(max(draft.weight, 70), 650)
        targetWeight = draft.targetWeight
        hasCustomizedTargetWeight = draft.hasCustomizedTargetWeight
        let restoredTrainingDayCount = draft.requestedTrainingDayCount.map { min(max($0, 2), 5) }
        requestedTrainingDayCount = restoredTrainingDayCount
        let restoredAvailableDays = Set(draft.availableDays.filter { 1...7 ~= $0 })
        if restoredAvailableDays.isEmpty {
            availableDays = Set(1...7)
        } else if let restoredTrainingDayCount, restoredAvailableDays.count < restoredTrainingDayCount {
            availableDays = Set(1...7)
        } else {
            availableDays = restoredAvailableDays
        }
        anatomyPriorities = draft.anatomyPriorities
        startDate = max(Calendar.current.startOfDay(for: draft.startDate), Calendar.current.startOfDay(for: .now))
        usesCustomStartDate = draft.usesCustomStartDate
        planLengthWeeks = draft.planLengthWeeks
        profileID = draft.profileID ?? UUID()
        planGenerationRequestID = draft.planGenerationRequestID
        planGenerationInputHash = draft.planGenerationInputHash
        if let data = draft.generatedProgramData {
            generatedProgram = try? Self.programDecoder.decode(GeneratedWorkoutProgram.self, from: data)
        }
        syncSelectedRecommendation()
        normalizeLiftingTarget()
    }

    private var requestedDebugLiftingStep: LiftingOnboardingStep? {
#if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.firstIndex(of: "-reconOnboardingStep")
            .flatMap { arguments.indices.contains($0 + 1) ? Int(arguments[$0 + 1]) : nil }
            .flatMap(LiftingOnboardingStep.init(rawValue:))
#else
        return nil
#endif
    }

    private func persistLiftingDraft() {
        guard hasRestoredDraft, !hasCompletedOnboarding else { return }
        LiftingOnboardingDraftStore.save(liftingDraft)
    }

    private var canAdvance: Bool {
        switch step {
        case .dateOfBirth: hasSelectedBirthDate && age >= 16
        case .goal: intent != nil
        case .recommendation: selectedPreset != nil
        case .lastLifted: lastLifted != nil
        case .gender: sex != nil
        case .trainingHistory: exerciseHabit != nil
        case .target: targetWeightBounds.contains(targetWeight)
        case .equipment: !equipment.isEmpty
        case .activityLevel: requestedTrainingDayCount != nil
        case .sessionLength: requestedTrainingDayCount != nil
        case .frequency: requestedTrainingDayCount != nil
        case .availability: availableDays.count >= (requestedTrainingDayCount ?? 1)
        case .muscleFocus: true
        case .length: planLengthWeeks != nil
        case .summary: true
        case .units, .height, .weight, .health, .startDate: true
        }
    }

    private func advance() {
        interactionFeedback += 1
        if step == .summary {
            if generatedProgram?.requestHash == currentPlanRequestHash {
                saveLiftingProfile()
            } else {
                guard generationTask == nil else { return }
                generationTask = Task {
                    await buildLiftingPlan()
                    generationTask = nil
                }
            }
            return
        }

        let next = nextStep(after: step)
        withAnimation(.snappy(duration: 0.25)) { step = next }
    }

    private func goBack() {
        guard step != .dateOfBirth else { return }
        let previous = previousStep(before: step)
        withAnimation(.snappy(duration: 0.25)) { step = previous }
        interactionFeedback += 1
    }

    private var activeOnboardingJourney: [LiftingOnboardingStep] {
        LiftingOnboardingStep.journey.filter {
            ($0 != .target || intent?.usesExplicitWeightTarget == true)
                && ($0 != .trainingHistory || lastLifted != .neverLifted)
        }
    }

    private var onboardingProgress: Double {
        guard activeOnboardingJourney.count > 1,
              let index = activeOnboardingJourney.firstIndex(of: step) else { return 0 }
        return Double(index) / Double(activeOnboardingJourney.count - 1)
    }

    private func nextStep(after current: LiftingOnboardingStep) -> LiftingOnboardingStep {
        guard let index = activeOnboardingJourney.firstIndex(of: current),
              activeOnboardingJourney.indices.contains(index + 1) else { return current }
        return activeOnboardingJourney[index + 1]
    }

    private func previousStep(before current: LiftingOnboardingStep) -> LiftingOnboardingStep {
        guard let index = activeOnboardingJourney.firstIndex(of: current), index > 0 else { return current }
        return activeOnboardingJourney[index - 1]
    }

    private func selectIntent(_ option: LiftingGoalIntent) {
        intent = option
        selectedPreset = nil
        selectedRecommendationIndex = 0
        requestedTrainingDayCount = nil
        availableDays = Set(1...7)
        planLengthWeeks = nil
        showsCustomPlanLength = false
        hasCustomizedTargetWeight = false
        normalizeLiftingTarget()
        interactionFeedback += 1
    }

    private func syncSelectedRecommendation() {
        let options = recommendedPresets
        if let selectedPreset, let index = options.firstIndex(of: selectedPreset) {
            selectedRecommendationIndex = index
        } else {
            selectedPreset = options.first
            selectedRecommendationIndex = 0
        }
    }

    private func resetOnboarding() {
        LiftingOnboardingDraftStore.clear()
        step = .dateOfBirth
        intent = nil
        selectedPreset = nil
        lastLifted = nil
        sex = nil
        hasSelectedBirthDate = false
        exerciseHabit = nil
        equipment = [.fullGym]
        gymSessionMinutes = nil
        requestedTrainingDayCount = nil
        availableDays = Set(1...7)
        anatomyPriorities = [:]
        planLengthWeeks = nil
        showsCustomPlanLength = false
        generatedProgram = nil
        generationState = .idle
        profileID = UUID()
        planGenerationRequestID = nil
        planGenerationInputHash = nil
    }

    private var recommendedPresets: [LiftingPlanPreset] {
        OnboardingPlanRecommendationRules.recommendations(
            intent: intent, lastLifted: lastLifted, experience: resolvedExperience,
            liftingHabit: exerciseHabit, weight: weight, targetWeight: targetWeight,
            equipment: equipment,
            sessionMinutes: gymSessionMinutes ?? OnboardingPlanRecommendationRules.suggestedSessionMinutes(
                experience: resolvedExperience, equipment: equipment, trainingDays: requestedTrainingDayCount),
            trainingDays: requestedTrainingDayCount
        )
    }

    private var recommendationPhotoStems: [String] {
        LiftingPlanPhotoCatalog.photoStems(
            for: recommendedPresets,
            sex: sex,
            seed: planPhotoSeed
        )
    }

    private var resolvedPreset: LiftingPlanPreset {
        selectedPreset ?? recommendedPresets.first ?? .strengthBase
    }

    private var resolvedGoal: GoalType {
        intent?.nutritionGoal ?? .bulk
    }

    private var resolvedSex: BiologicalSex { sex ?? .preferNotToSay }

    private var resolvedExperience: TrainingExperience {
        OnboardingPlanRecommendationRules.startingExperience(lastLifted: lastLifted, liftingHabit: exerciseHabit)
    }

    private var resolvedActivityLevel: ActivityLevel {
        OnboardingPlanRecommendationRules.inferredActivityLevel(
            trainingDays: plannedTrainingDays.count, sessionMinutes: resolvedGymSessionMinutes,
            recentAverageSteps: WorkoutPlanner.adaptationContext(from: activitySummaries, on: .now).recentAverageSteps)
    }

    /// Plan length replaces the legacy intensity choice. Keeping this nil makes
    /// NutritionCalculator honor the user's selected `desiredTimelineWeeks`.
    private var resolvedPaceDifficulty: GoalPaceDifficulty? { nil }

    private var suggestedGymSessionMinutes: Int {
        OnboardingPlanRecommendationRules.suggestedSessionMinutes(
            experience: resolvedExperience, equipment: equipment,
            trainingDays: requestedTrainingDayCount, preset: selectedPreset)
    }

    private var resolvedGymSessionMinutes: Int { gymSessionMinutes ?? suggestedGymSessionMinutes }

    private func equipmentDetail(for option: EquipmentAccess) -> String {
        switch option {
        case .fullGym: "Barbells, machines, cables, and dumbbells"
        case .dumbbells: "Dumbbells and an adjustable bench"
        case .bodyweight: "Pull-up/row bar, resistance bands, bench and floor space"
        case .cardio: "Cardio equipment"
        }
    }

    private var age: Int {
        max(Calendar.current.dateComponents([.year], from: birthDate, to: .now).year ?? 28, 16)
    }

    private var allowedBirthDates: ClosedRange<Date> {
        let calendar = Calendar.current
        let oldest = calendar.date(byAdding: .year, value: -90, to: .now) ?? .distantPast
        let youngest = calendar.date(byAdding: .year, value: -16, to: .now) ?? .now
        return oldest...youngest
    }

    private var heightInches: Double { Double(feet * 12 + inches) }

    private func liftingProfile(
        desiredTimelineWeeks: Int?,
        paceDifficulty: GoalPaceDifficulty?
    ) -> ProfileSnapshot {
        ProfileSnapshot(
            goal: resolvedGoal,
            sex: resolvedSex,
            age: age,
            heightInches: heightInches,
            currentWeightPounds: weight,
            startingWeightPounds: weight,
            targetWeightPounds: targetWeight,
            planStartDate: startDate,
            desiredTimelineWeeks: desiredTimelineWeeks,
            paceDifficulty: paceDifficulty,
            activityLevel: resolvedActivityLevel,
            experience: resolvedExperience,
            equipment: equipment,
            preferredTrainingWeekdays: plannedTrainingDays,
            wantsCardio: false,
            anatomyPriorities: anatomyPriorities,
            gymSessionMinutes: resolvedGymSessionMinutes,
            preferredConditioning: [],
            preferredSports: [],
            openToConditioningSuggestions: false,
            trainingGoalIntent: intent
        )
    }

    private var previewProfile: ProfileSnapshot {
        liftingProfile(desiredTimelineWeeks: resolvedPlanLength, paceDifficulty: nil)
    }

    private var timelinePlanningProfile: ProfileSnapshot {
        liftingProfile(desiredTimelineWeeks: nil, paceDifficulty: nil)
    }

    private var planBlueprint: PlanBlueprint {
        PlanBlueprintBuilder.make(
            for: previewProfile,
            on: startDate,
            programID: resolvedPreset,
            archetype: resolvedPreset.trainingArchetype,
            openingRampWeeks: onboardingRampWeeks,
            liftingRecency: lastLifted?.rawValue,
            recentLifts: StartingLoadPolicy.references(
                sessions: (try? modelContext.fetch(FetchDescriptor<WorkoutSessionLog>())) ?? [],
                exercises: (try? modelContext.fetch(FetchDescriptor<ExercisePerformanceLog>())) ?? [],
                sets: (try? modelContext.fetch(FetchDescriptor<WorkoutSetLog>())) ?? [])
        )
    }

    private var onboardingRampWeeks: Int {
        switch lastLifted {
        case .currentlyLifting, .lessThanOneMonth: 1
        case .oneToThreeMonths: 2
        case .threeMonthsOrLonger, .neverLifted: 3
        case nil: 2
        }
    }

    private var currentPlanRequestHash: String? {
        try? PlanBlueprintBuilder.requestHash(profileID: profileID, blueprint: planBlueprint)
    }

    private var targetWeightBounds: TargetWeightBounds {
        NutritionCalculator.targetWeightBounds(for: previewProfile)
    }

    private func normalizeLiftingTarget() {
        guard weight > 0 else { return }
        let bounds = NutritionCalculator.targetWeightBounds(for: previewProfile)
        if intent?.usesExplicitWeightTarget == true, hasCustomizedTargetWeight {
            targetWeight = bounds.clamped(targetWeight)
            return
        }
        switch intent {
        case .cut, .bulk:
            targetWeight = bounds.suggestedPounds
        case .buildMuscle:
            targetWeight = weight * 1.025
        case .liftHeavier, .returnToGym, .generalStrength, nil:
            targetWeight = weight
        }
    }

    private var plannedTrainingDays: Set<Int> {
        let count = requestedTrainingDayCount ?? 3
        let available = availableDays.isEmpty ? defaultAvailableDays(for: count) : availableDays
        let preferred: [Int]
        switch count {
        case ...2: preferred = [2, 5, 3, 6, 4, 7, 1]
        case 3: preferred = [2, 4, 6, 3, 5, 7, 1]
        case 4: preferred = [2, 3, 5, 7, 4, 6, 1]
        default: preferred = [2, 3, 4, 6, 7, 5, 1]
        }
        return Set(preferred.filter { available.contains($0) }.prefix(count))
    }

    private func defaultAvailableDays(for count: Int) -> Set<Int> {
        switch count {
        case 1: [2]
        case 2: [2, 5]
        case 3: [2, 4, 6]
        case 4: [2, 3, 5, 7]
        case 5: [2, 3, 4, 6, 7]
        case 6: [2, 3, 4, 5, 6, 7]
        default: Set(1...7)
        }
    }

    private var lengthOptions: [Int] {
        if intent?.usesExplicitWeightTarget == true {
            let faster = max(
                minimumCustomPlanLength,
                NutritionCalculator.timelineWeeks(for: .hard, profile: timelinePlanningProfile)
            )
            let gradual = max(
                recommendedLength + 2,
                NutritionCalculator.timelineWeeks(for: .easy, profile: timelinePlanningProfile)
            )
            return Set([faster, recommendedLength, gradual]).sorted()
        }

        return OnboardingPlanLengthRules.trainingOptions(preset: resolvedPreset, trainingDays: plannedTrainingDays.count)
    }

    private var recommendedLength: Int {
        if intent?.usesExplicitWeightTarget == true {
            return min(
                max(NutritionCalculator.goalTimeline(for: timelinePlanningProfile).recommendedWeeks, 6),
                PlanningPolicy.current.maximumRequestedTimelineWeeks
            )
        }

        return OnboardingPlanLengthRules.recommendedTrainingWeeks(preset: resolvedPreset, trainingDays: plannedTrainingDays.count)
    }

    private var resolvedPlanLength: Int {
        let requested = planLengthWeeks ?? recommendedLength
        return NutritionCalculator.programWeeks(for: liftingProfile(desiredTimelineWeeks: requested, paceDifficulty: nil), requested: requested)
    }

    private var minimumCustomPlanLength: Int {
        guard intent?.usesExplicitWeightTarget == true else { return 4 }
        return min(
            max(NutritionCalculator.timelineWeeks(for: .elite, profile: timelinePlanningProfile), 6),
            PlanningPolicy.current.maximumRequestedTimelineWeeks
        )
    }

    private var customPlanLengthRange: ClosedRange<Int> {
        OnboardingPlanLengthRules.customRange(
            options: lengthOptions,
            recommendedLength: recommendedLength
        )
    }

    private var customPlanLength: Binding<Int> {
        Binding(
            get: { clampedPlanLength(planLengthWeeks ?? recommendedLength) },
            set: {
                planLengthWeeks = clampedPlanLength($0)
                showsCustomPlanLength = true
            }
        )
    }

    private func clampedPlanLength(_ weeks: Int) -> Int {
        min(max(weeks, customPlanLengthRange.lowerBound), customPlanLengthRange.upperBound)
    }

    private func lengthOptionDescription(weeks: Int) -> String {
        if intent?.usesExplicitWeightTarget == true {
            if weeks == recommendedLength {
                return "Recommended for a controlled weekly pace based on your target."
            }
            return weeks < recommendedLength
                ? "A faster timeline that stays within Recon's planning limits."
                : "A more gradual pace with extra time to adapt."
        }

        if weeks == recommendedLength {
            return "Recommended for your \(plannedTrainingDays.count)-day schedule, with time to practise and review your progress."
        }
        return weeks < recommendedLength
            ? "A shorter focused training block."
            : "More time to build, progress, and review your results."
    }

    private func planEndDate(weeks: Int) -> Date {
        Calendar.current.date(byAdding: .weekOfYear, value: weeks, to: startDate) ?? startDate
    }

    private var startDateLabel: String {
        if Calendar.current.isDateInToday(startDate) { return "Now" }
        if Calendar.current.isDateInTomorrow(startDate) { return "Tomorrow" }
        return startDate.formatted(.dateTime.weekday(.wide))
    }

    private func isQuickStartSelected(_ option: QuickStartDate) -> Bool {
        !usesCustomStartDate && Calendar.current.isDate(startDate, inSameDayAs: option.date)
    }

    private var formattedAvailableDays: String {
        let symbols = Calendar.current.shortWeekdaySymbols
        return availableDays
            .sorted { (($0 + 5) % 7) < (($1 + 5) % 7) }
            .map { symbols[$0 - 1] }
            .joined(separator: ", ")
    }

    private var anatomySummary: String {
        let names = anatomyPriorities
            .filter { $0.value != .maintain }
            .map(\.key.title)
            .sorted()
        return names.isEmpty
            ? "Your plan will keep full-body development balanced"
            : "Your priority muscles are \(names.formattedList)"
    }

    @ViewBuilder
    private var heightPicker: some View {
        switch measurementSystem {
        case .us:
            HStack(spacing: 0) {
                Picker("Feet", selection: $feet) {
                    ForEach(4...7, id: \.self) { Text("\($0) ft").tag($0) }
                }
                .pickerStyle(.wheel)
                Picker("Inches", selection: $inches) {
                    ForEach(0...11, id: \.self) { Text("\($0) in").tag($0) }
                }
                .pickerStyle(.wheel)
            }
        case .metric:
            Picker("Height in centimeters", selection: heightCentimeters) {
                ForEach(122...241, id: \.self) { Text("\($0) cm").tag($0) }
            }
            .pickerStyle(.wheel)
        }
    }

    @ViewBuilder
    private var weightPicker: some View {
        switch measurementSystem {
        case .us:
            Picker("Weight in pounds", selection: weightPounds) {
                ForEach(70...650, id: \.self) { Text("\($0) lb").tag($0) }
            }
            .pickerStyle(.wheel)
        case .metric:
            Picker("Weight in kilograms", selection: weightKilograms) {
                ForEach(32...295, id: \.self) { Text("\($0) kg").tag($0) }
            }
            .pickerStyle(.wheel)
        }
    }

    private var heightCentimeters: Binding<Int> {
        Binding(
            get: { Int(Measurement(value: heightInches, unit: UnitLength.inches).converted(to: .centimeters).value.rounded()) },
            set: {
                let totalInches = Int(Measurement(value: Double($0), unit: UnitLength.centimeters).converted(to: .inches).value.rounded())
                feet = totalInches / 12
                inches = totalInches % 12
                normalizeLiftingTarget()
            }
        )
    }

    private var weightPounds: Binding<Int> {
        Binding(
            get: { Int(weight.rounded()) },
            set: {
                weight = Double($0)
                normalizeLiftingTarget()
            }
        )
    }

    private var weightKilograms: Binding<Int> {
        Binding(
            get: { Int(Measurement(value: weight, unit: UnitMass.pounds).converted(to: .kilograms).value.rounded()) },
            set: {
                weight = Measurement(value: Double($0), unit: UnitMass.kilograms).converted(to: .pounds).value
                normalizeLiftingTarget()
            }
        )
    }

    @MainActor
    private func buildLiftingPlan() async {
        recordPlanBuildDiagnostic("building_blueprint")
        let blueprint = planBlueprint
        guard let hash = try? PlanBlueprintBuilder.requestHash(profileID: profileID, blueprint: blueprint) else {
            recordPlanBuildDiagnostic("failed", detail: "missing_request_hash")
            generationState = .failed(.invalidResult("missing request hash"))
            return
        }
        if generationState.isBuilding { return }

        if planGenerationInputHash != hash {
            generatedProgram = nil
            planGenerationInputHash = hash
            planGenerationRequestID = UUID()
        } else if planGenerationRequestID == nil {
            planGenerationRequestID = UUID()
        }
        guard let requestID = planGenerationRequestID else { return }

        generationState = .building
        persistLiftingDraft()
        do {
            let request = PlanGenerationRequest(
                requestID: requestID,
                profileID: profileID,
                requestHash: hash,
                blueprint: blueprint,
                useFallbackModel: false
            )
            recordPlanBuildDiagnostic("requesting", detail: hash)
            let selection = try await AIPlanServiceFactory.make(client: authSession.client).generatePlanWithRetry(for: request)
            try Task.checkCancellation()
            recordPlanBuildDiagnostic("validating", detail: hash)
            let program = try WorkoutProgramValidator.materialize(
                selection: selection,
                blueprint: blueprint,
                profileID: profileID,
                requestHash: hash,
                catalog: ExerciseCatalogService.loadCatalog(),
                effectiveDate: startDate
            )
            try WorkoutProgramValidator.validate(program, blueprint: blueprint, catalog: ExerciseCatalogService.loadCatalog())
            guard currentPlanRequestHash == hash else {
                recordPlanBuildDiagnostic("inputs_changed", detail: hash)
                generationState = .idle
                return
            }
            generatedProgram = program
            generationState = .ready
            recordPlanBuildDiagnostic("ready", detail: hash)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            persistLiftingDraft()
        } catch is CancellationError {
            recordPlanBuildDiagnostic("cancelled")
            generationState = .idle
        } catch let failure as PlanGenerationFailure {
            recordPlanBuildDiagnostic("failed", detail: String(describing: failure))
            generationState = .failed(failure)
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        } catch let validation as WorkoutProgramValidationError {
            recordPlanBuildDiagnostic("validation_failed", detail: String(describing: validation))
            generationState = .failed(.invalidResult(validation.localizedDescription))
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        } catch {
            recordPlanBuildDiagnostic("unexpected_failure", detail: String(describing: type(of: error)))
            generationState = .failed(.unknown)
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }

    private func recordPlanBuildDiagnostic(_ stage: String, detail: String = "") {
#if DEBUG
        // Local, bounded diagnostic only: no tokens, profile attributes, or provider payloads.
        UserDefaults.standard.set([
            "stage": stage,
            "detail": detail,
            "time": ISO8601DateFormatter().string(from: .now)
        ], forKey: "recon.lastOnboardingPlanDiagnostic")
#endif
    }

    private func saveLiftingProfile() {
        guard !hasCompletedOnboarding else { return }
        UserDefaults.standard.set(measurementSystem.rawValue, forKey: "recon.weightUnit")
        guard let generatedProgram,
              generatedProgram.requestHash == currentPlanRequestHash,
              generatedProgram.profileID == profileID else {
            saveErrorMessage = "Your personalized workout plan must finish before Recon can start week 1."
            return
        }

        let profile = UserProfile(
            id: profileID,
            goal: resolvedGoal,
            sex: resolvedSex,
            age: age,
            heightInches: heightInches,
            startingWeightPounds: weight,
            currentWeightPounds: weight,
            targetWeightPounds: targetWeight,
            planStartDate: startDate,
            desiredTimelineWeeks: resolvedPlanLength,
            paceDifficulty: resolvedPaceDifficulty,
            activityLevel: resolvedActivityLevel,
            experience: resolvedExperience,
            equipment: equipment,
            preferredTrainingWeekdays: plannedTrainingDays,
            wantsCardio: false,
            anatomyPriorities: anatomyPriorities.filter { $0.value != .maintain },
            gymSessionMinutes: resolvedGymSessionMinutes,
            preferredConditioning: [],
            preferredSports: [],
            openToConditioningSuggestions: false,
            trainingGoalIntent: intent
        )
        modelContext.insert(profile)

        do {
            modelContext.insert(try WorkoutProgramRecord(program: generatedProgram))
            modelContext.insert(WeightLog(date: startDate, weightPounds: weight))
            try modelContext.save()
            hasCompletedOnboarding = true
            UserDefaults.standard.removeObject(forKey: "recon.restartProfileID")
            LiftingOnboardingDraftStore.clear()
            OnboardingDraftStore.clear()
            onComplete?()
        } catch {
            modelContext.rollback()
            saveErrorMessage = error.localizedDescription
        }
    }
}

private struct LegacyOnboardingView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var authSession: AuthSessionStore

    @State private var step: OnboardingStep = .goal
    @State private var goal: GoalType?
    @State private var sex: BiologicalSex?
    @State private var age = 28
    @State private var feet = 5
    @State private var inches = 10
    @State private var weight = 185.0
    @State private var measurementSystem: OnboardingMeasurementSystem = .us
    @State private var targetWeight = 170.0
    @State private var hasCustomizedTargetWeight = false
    @State private var usesCustomTimeline: Bool?
    @State private var paceDifficulty: GoalPaceDifficulty?
    @State private var desiredWeeks = 8
    @State private var activityLevel: ActivityLevel?
    @State private var experience: TrainingExperience?
    @State private var equipment: Set<EquipmentAccess> = []
    @State private var requestedTrainingDayCount: Int?
    @State private var trainingDays: Set<Int> = []
    @State private var wantsCardio = false
    @State private var gymSessionMinutes: Int?
    @State private var preferredConditioning: Set<ConditioningActivity> = []
    @State private var preferredSports: Set<PreferredSport> = []
    @State private var openToConditioningSuggestions = false
    @State private var showsSportPicker = false
    @State private var isAdjustingSchedule = false
    @State private var showsScheduleAdjustment = false
    @State private var showsBaselinePhotos = false
    @State private var progressPhotos: [BodyPhotoPose: Data] = [:]
    @State private var anatomyPriorities: [MuscleRegion: AnatomyPriority] = [:]
    @State private var morphSettings = AnatomyMorphSettings.neutral
    @State private var bodyGoalMix = 1.0
    @State private var bodyGoalAngle = AnatomyViewAngle.front
    @State private var mappedBodyMeasurements: [BodyScanMeasurementValue] = []
    @State private var bodyMappingConfidence: Double?
    @State private var bodyMappingSource: BodyPhotoMappingSource?
    @State private var interactionFeedback = 0
    @State private var hasRestoredDraft = false
    @State private var hasCompletedOnboarding = false
    @State private var saveErrorMessage: String?
    @State private var profileID = UUID()
    @State private var planGenerationRequestID: UUID?
    @State private var planGenerationInputHash: String?
    @State private var generatedProgram: GeneratedWorkoutProgram?
    @State private var generationState: PlanBuildUIState = .idle
    @State private var showsPlanDetails = false

    private static var programEncoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private static var programDecoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    init() {
#if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        let requestedStep = arguments.firstIndex(of: "-reconOnboardingStep")
            .flatMap { index in
                arguments.indices.contains(index + 1) ? Int(arguments[index + 1]) : nil
            }
            .flatMap(OnboardingStep.init(rawValue:))
        _step = State(initialValue: requestedStep ?? .goal)
        _showsSportPicker = State(initialValue: arguments.contains("-reconSportPicker"))
        if arguments.contains("-reconMetric") {
            _measurementSystem = State(initialValue: .metric)
        }
        if arguments.contains("-reconBulkPreview") {
            _goal = State(initialValue: .bulk)
            _weight = State(initialValue: 180)
            var profile = ProfileSnapshot.preview
            profile.goal = .bulk
            profile.heightInches = 70
            profile.currentWeightPounds = 180
            _targetWeight = State(initialValue: NutritionCalculator.targetWeightBounds(for: profile).suggestedPounds)
        }
#endif
    }

    private var previewProfile: ProfileSnapshot {
        ProfileSnapshot(
            goal: resolvedGoal,
            sex: resolvedSex,
            age: age,
            heightInches: heightInches,
            currentWeightPounds: weight,
            targetWeightPounds: targetWeight,
            planStartDate: .now,
            desiredTimelineWeeks: nil,
            paceDifficulty: paceDifficulty,
            activityLevel: resolvedActivityLevel,
            experience: resolvedExperience,
            equipment: resolvedEquipment,
            preferredTrainingWeekdays: trainingDays,
            wantsCardio: wantsCardio,
            anatomyPriorities: anatomyPriorities,
            gymSessionMinutes: resolvedGymSessionMinutes,
            preferredConditioning: preferredConditioning,
            preferredSports: preferredSports,
            openToConditioningSuggestions: openToConditioningSuggestions
        )
    }

    private var draftSnapshot: OnboardingDraft {
        OnboardingDraft(
            stepRaw: step.rawValue,
            goal: goal,
            sex: sex,
            age: age,
            feet: feet,
            inches: inches,
            weight: weight,
            measurementSystemRaw: measurementSystem.rawValue,
            targetWeight: targetWeight,
            hasCustomizedTargetWeight: hasCustomizedTargetWeight,
            usesCustomTimeline: usesCustomTimeline,
            paceDifficultyRaw: paceDifficulty?.rawValue,
            desiredWeeks: desiredWeeks,
            activityLevel: activityLevel,
            experience: experience,
            equipment: equipment,
            requestedTrainingDayCount: requestedTrainingDayCount,
            trainingDays: trainingDays,
            wantsCardio: wantsCardio,
            gymSessionMinutes: gymSessionMinutes,
            preferredConditioning: preferredConditioning,
            preferredSport: preferredSports.first,
            preferredSports: preferredSports,
            openToConditioningSuggestions: openToConditioningSuggestions,
            anatomyPriorities: anatomyPriorities,
            morphSettings: morphSettings,
            bodyGoalMix: bodyGoalMix,
            bodyGoalAngleRaw: bodyGoalAngle.rawValue,
            mappedBodyMeasurements: mappedBodyMeasurements,
            bodyMappingConfidence: bodyMappingConfidence,
            bodyMappingSourceRaw: bodyMappingSource?.rawValue,
            profileID: profileID,
            planGenerationRequestID: planGenerationRequestID,
            planGenerationInputHash: planGenerationInputHash,
            generatedProgramData: generatedProgram.flatMap { try? Self.programEncoder.encode($0) }
        )
    }

    private var timelinePreview: GoalTimelinePlan {
        NutritionCalculator.goalTimeline(for: previewProfile)
    }

    private var planBlueprint: PlanBlueprint {
        PlanBlueprintBuilder.make(for: previewProfile)
    }

    private var currentPlanRequestHash: String? {
        try? PlanBlueprintBuilder.requestHash(profileID: profileID, blueprint: planBlueprint)
    }

    var body: some View {
        VStack(spacing: 0) {
            onboardingHeader
                .fixedSize(horizontal: false, vertical: true)

            onboardingContent
                .layoutPriority(1)

            onboardingFooter
                .fixedSize(horizontal: false, vertical: true)
        }
        .reconScreenBackground()
        .blur(radius: showsSportPicker ? 7 : 0)
        .animation(.easeOut(duration: 0.2), value: showsSportPicker)
        .sensoryFeedback(.selection, trigger: interactionFeedback)
        .onAppear { restoreDraftIfNeeded() }
        .onChange(of: draftSnapshot) { _, draft in
            guard hasRestoredDraft, !hasCompletedOnboarding else { return }
            OnboardingDraftStore.save(draft)
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase != .active else { return }
            persistDraft()
        }
        .onDisappear { persistDraft() }
        .sheet(isPresented: $showsScheduleAdjustment) {
            scheduleAdjustmentSheet
        }
        .sheet(isPresented: $showsBaselinePhotos) {
            baselinePhotoSheet
        }
        .sheet(isPresented: $showsSportPicker) {
            PreferredSportPicker(
                selection: preferredSports,
                onApply: applySports
            )
        }
        .alert("Couldn't build your plan", isPresented: saveErrorPresented) {
            Button("OK", role: .cancel) { saveErrorMessage = nil }
        } message: {
            Text(saveErrorMessage ?? "Please try again.")
        }
    }

    private var saveErrorPresented: Binding<Bool> {
        Binding(
            get: { saveErrorMessage != nil },
            set: { if !$0 { saveErrorMessage = nil } }
        )
    }

    private var onboardingContent: some View {
        ViewThatFits(in: .vertical) {
            stepContent
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(.horizontal, 24)
                .padding(.top, 18)
                .padding(.bottom, 8)

            ScrollView {
                stepContent
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(.horizontal, 24)
                    .padding(.top, 18)
                    .padding(.bottom, 16)
            }
            .scrollIndicators(.hidden)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipped()
    }

    private func restoreDraftIfNeeded() {
        guard !hasRestoredDraft else { return }
        defer { hasRestoredDraft = true }
        guard let draft = OnboardingDraftStore.load() else { return }

        step = requestedDebugStep ?? OnboardingStep(rawValue: draft.stepRaw) ?? .goal
        goal = draft.goal
        sex = draft.sex
        age = min(max(draft.age, 18), 90)
        feet = min(max(draft.feet, 4), 7)
        inches = min(max(draft.inches, 0), 11)
        weight = min(max(draft.weight, 70), 650)
        measurementSystem = OnboardingMeasurementSystem(rawValue: draft.measurementSystemRaw) ?? .us
        targetWeight = draft.targetWeight
        hasCustomizedTargetWeight = draft.hasCustomizedTargetWeight
        usesCustomTimeline = draft.usesCustomTimeline
        paceDifficulty = draft.paceDifficultyRaw.flatMap(GoalPaceDifficulty.init(rawValue:))
        if paceDifficulty == nil,
           draft.stepRaw > OnboardingStep.pace.rawValue || draft.usesCustomTimeline == false {
            paceDifficulty = .medium
        }
        desiredWeeks = min(max(draft.desiredWeeks, 1), 104)
        activityLevel = draft.activityLevel
        experience = draft.experience
        equipment = draft.equipment
        if equipment.isEmpty { equipment = [.fullGym] }
        trainingDays = Set(draft.trainingDays.filter { 1...7 ~= $0 })
        requestedTrainingDayCount = draft.requestedTrainingDayCount
            ?? (trainingDays.isEmpty ? nil : trainingDays.count)
        gymSessionMinutes = draft.gymSessionMinutes
        let restoredSports = draft.preferredSports
            ?? draft.preferredSport.map { Set([$0]) }
            ?? []
        var restoredConditioning = draft.preferredConditioning.subtracting([.walking])
        if restoredConditioning.contains(.sport), restoredSports.isEmpty {
            restoredConditioning.remove(.sport)
        }
        preferredConditioning = restoredConditioning
        preferredSports = restoredSports
        wantsCardio = !restoredConditioning.isEmpty
        openToConditioningSuggestions = !restoredConditioning.isEmpty
        anatomyPriorities = draft.anatomyPriorities
        morphSettings = AnatomyMorphEngine.capped(draft.morphSettings)
        bodyGoalMix = min(max(draft.bodyGoalMix, 0), 1)
        bodyGoalAngle = AnatomyViewAngle(rawValue: draft.bodyGoalAngleRaw) ?? .front
        mappedBodyMeasurements = draft.mappedBodyMeasurements
        bodyMappingConfidence = draft.bodyMappingConfidence
        bodyMappingSource = draft.bodyMappingSourceRaw.flatMap(BodyPhotoMappingSource.init(rawValue:))
        profileID = draft.profileID ?? UUID()
        planGenerationRequestID = draft.planGenerationRequestID
        planGenerationInputHash = draft.planGenerationInputHash
        if let data = draft.generatedProgramData {
            generatedProgram = try? Self.programDecoder.decode(GeneratedWorkoutProgram.self, from: data)
        }
        progressPhotos = [:]
        normalizeTarget(for: weight)
    }

    private var requestedDebugStep: OnboardingStep? {
#if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.firstIndex(of: "-reconOnboardingStep")
            .flatMap { index in
                arguments.indices.contains(index + 1) ? Int(arguments[index + 1]) : nil
            }
            .flatMap(OnboardingStep.init(rawValue:))
#else
        return nil
#endif
    }

    private func persistDraft() {
        guard hasRestoredDraft, !hasCompletedOnboarding else { return }
        OnboardingDraftStore.save(draftSnapshot)
    }

    private var onboardingFooter: some View {
        VStack(spacing: 0) {
            Divider()
                .overlay(Color.white.opacity(0.08))

            ReconPrimaryButton(
                title: step == .plan
                    ? planFooterTitle
                    : "Continue",
                systemImage: step == .plan && showsPlanDetails ? "bolt.fill" : "arrow.right"
            ) {
                advance()
            }
            .disabled(!canAdvance)
            .opacity(canAdvance ? 1 : 0.4)
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 10)
        }
        .background(ReconTheme.canvas)
    }

    private var onboardingHeader: some View {
        VStack(spacing: 14) {
            (Text("re").foregroundStyle(ReconTheme.warmWhite)
                + Text("'").foregroundStyle(ReconTheme.accentBright)
                + Text("con").foregroundStyle(ReconTheme.warmWhite))
                .font(.system(size: 22, weight: .black))
                .accessibilityLabel("Recon")

            HStack(spacing: 12) {
                if step != .goal {
                    Button {
                        if step == .plan, showsPlanDetails {
                            withAnimation(.snappy) { showsPlanDetails = false }
                            interactionFeedback += 1
                            return
                        }
                        guard let previous = OnboardingStep(rawValue: step.rawValue - 1) else { return }
                        step = previous
                        interactionFeedback += 1
                    } label: {
                        Image(systemName: "arrow.left")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(ReconTheme.warmWhite)
                            .frame(width: 44, height: 44)
                    }
                    .frame(width: 44, alignment: .leading)
                    .accessibilityLabel("Back")
                } else {
                    Color.clear.frame(width: 44, height: 44)
                }

                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.22))
                        Capsule()
                            .fill(ReconTheme.warmWhite)
                            .frame(width: proxy.size.width * step.progress)
                            .animation(.snappy, value: step)
                    }
                }
                .frame(height: 6)

                Color.clear.frame(width: 44, height: 44)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .background(ReconTheme.canvas)
    }

    @ViewBuilder
    private var stepContent: some View {
        switch step {
        case .goal:
            goalStep
        case .body:
            bodyStep
        case .units:
            unitsStep
        case .measurements:
            measurementsStep
        case .target:
            targetStep
        case .experience:
            experienceStep
        case .frequency:
            trainingFrequencyStep
        case .availability:
            trainingAvailabilityStep
        case .activities:
            activitiesStep
        case .fitnessConnection:
            fitnessConnectionStep
        case .bodyFocus:
            bodyFocusStep
        case .pace:
            paceStep
        case .plan:
            planStep
        }
    }

    private var goalStep: some View {
        OnboardingStepLayout(
            eyebrow: "YOUR PLAN",
            title: "What is your goal?",
            subtitle: "Choose the direction you want Recon to build around."
        ) {
            VStack(spacing: 12) {
                OnboardingChoiceRow(
                    title: "Cut",
                    detail: "Lose weight while protecting strength",
                    systemImage: "arrow.down.right",
                    isSelected: goal == .cut
                ) {
                    setGoal(.cut)
                }
                OnboardingChoiceRow(
                    title: "Bulk",
                    detail: "Gain weight at a controlled pace",
                    systemImage: "arrow.up.right",
                    isSelected: goal == .bulk
                ) {
                    setGoal(.bulk)
                }
            }
        }
    }

    private var bodyStep: some View {
        OnboardingStepLayout(
            eyebrow: "ABOUT YOU",
            title: "Tell us about you.",
            subtitle: "This sets safe calorie and training ranges."
        ) {
            VStack(spacing: 22) {
                OnboardingSegmentedControl(
                    options: BiologicalSex.allCases,
                    selection: $sex,
                    title: { $0.rawValue.capitalized }
                )

                AgeWheelPicker(age: $age)
                    .padding(.top, 30)
            }
        }
    }

    private var unitsStep: some View {
        OnboardingStepLayout(
            eyebrow: "UNITS",
            title: "How should Recon display your plan?",
            subtitle: "You can change this later."
        ) {
            VStack(spacing: 12) {
                OnboardingChoiceRow(
                    title: "US units",
                    detail: "Feet, inches, and pounds",
                    systemImage: "ruler",
                    isSelected: measurementSystem == .us
                ) {
                    measurementSystem = .us
                    interactionFeedback += 1
                }
                OnboardingChoiceRow(
                    title: "Metric units",
                    detail: "Centimetres and kilograms",
                    systemImage: "ruler.fill",
                    isSelected: measurementSystem == .metric
                ) {
                    measurementSystem = .metric
                    interactionFeedback += 1
                }
            }
        }
    }

    private var measurementsStep: some View {
        OnboardingStepLayout(
            eyebrow: "STARTING POINT",
            title: "What are your starting numbers?"
        ) {
            VStack(spacing: 18) {
                OnboardingMeasurementSection(
                    title: "Height",
                    value: measurementSystem.formattedHeight(inches: heightInches)
                ) {
                    heightPicker
                }

                OnboardingMeasurementSection(
                    title: "Current weight",
                    value: measurementSystem.formattedWeight(pounds: weight)
                ) {
                    weightPicker
                }
            }
        }
    }

    private var experienceStep: some View {
        OnboardingStepLayout(
            eyebrow: "TRAINING HISTORY",
            title: "How familiar are you with lifting?",
            subtitle: "Choose the option that best describes the last six months."
        ) {
            VStack(spacing: 12) {
                OnboardingChoiceRow(
                    title: "New to lifting",
                    detail: "Little or no consistent gym training",
                    systemImage: "figure.strengthtraining.traditional",
                    isSelected: experience == .beginner
                ) {
                    experience = .beginner
                    interactionFeedback += 1
                }
                OnboardingChoiceRow(
                    title: "Training consistently",
                    detail: "I know the main lifts and train most weeks",
                    systemImage: "dumbbell.fill",
                    isSelected: experience == .intermediate
                ) {
                    experience = .intermediate
                    interactionFeedback += 1
                }
                OnboardingChoiceRow(
                    title: "Experienced lifter",
                    detail: "I have followed structured programs before",
                    systemImage: "chart.line.uptrend.xyaxis",
                    isSelected: experience == .advanced
                ) {
                    experience = .advanced
                    interactionFeedback += 1
                }
            }
        }
    }

    private var trainingFrequencyStep: some View {
        OnboardingStepLayout(
            eyebrow: "WEEKLY TRAINING",
            title: "How many days can you train most weeks?",
            subtitle: "Pick what you can reliably sustain."
        ) {
            VStack(spacing: 12) {
                ForEach(2...5, id: \.self) { count in
                    OnboardingChoiceRow(
                        title: "\(count) days",
                        detail: trainingFrequencyDetail(count),
                        systemImage: count == 2 ? "calendar" : "calendar.badge.checkmark",
                        isSelected: requestedTrainingDayCount == count
                    ) {
                        setTrainingDayCount(count)
                    }
                }
            }
        }
    }

    private var trainingAvailabilityStep: some View {
        OnboardingStepLayout(
            eyebrow: "YOUR WEEK",
            title: "Which days work best?",
            subtitle: "Choose exactly \(requestedTrainingDayCount ?? 0). Recon will place recovery around them."
        ) {
            OnboardingWeekdayList(
                selection: $trainingDays,
                requiredCount: requestedTrainingDayCount ?? 0,
                onSelection: { interactionFeedback += 1 }
            )
        }
    }

    private func trainingFrequencyDetail(_ count: Int) -> String {
        switch count {
        case 2: "Full-body sessions with more recovery"
        case 3: "A balanced week for most schedules"
        case 4: "More training volume across shorter sessions"
        default: "High-frequency training for experienced lifters"
        }
    }

    private var targetStep: some View {
        OnboardingStepLayout(
            eyebrow: "TARGET",
            title: "What is your target weight?"
        ) {
            TargetWeightControl(
                value: $targetWeight,
                bounds: targetWeightBounds,
                goal: resolvedGoal,
                measurementSystem: measurementSystem,
                onEditingChanged: { isEditing in
                    if isEditing { hasCustomizedTargetWeight = true }
                }
            )
            .padding(.top, 18)
        }
    }

    private var bodyFocusStep: some View {
        OnboardingStepLayout(
            eyebrow: "MUSCLE FOCUS",
            title: "What do you want to focus on?"
        ) {
            OnboardingBodyGoalEditor(
                priorities: $anatomyPriorities
            )
        }
    }

    private var bodyGoalStep: some View {
        OnboardingStepLayout(
            eyebrow: "VISUAL GOAL",
            title: "Shape your goal.",
            subtitle: "This changes the illustration, not your calories or target weight."
        ) {
            VStack(spacing: 12) {
                AnatomyRendererView(
                    current: currentAnatomyState,
                    goal: goalAnatomyState,
                    mix: bodyGoalMix,
                    angle: bodyGoalAngle,
                    sex: resolvedSex,
                    allowsRegionSelection: false
                )
                .frame(height: 205)

                if !mappedBodyMeasurements.isEmpty {
                    OnboardingCurrentGoalPicker(mix: $bodyGoalMix)
                }

                HStack {
                    Text(mappedBodyMeasurements.isEmpty || bodyGoalMix >= 0.5 ? "ADJUST GOAL" : "YOUR BASELINE")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(ReconTheme.accentBright)
                    Spacer()
                    if bodyGoalMix >= 0.5 {
                        Button("Reset") { morphSettings = .neutral }
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                    }
                }

                if mappedBodyMeasurements.isEmpty || bodyGoalMix >= 0.5 {
                    VStack(spacing: 2) {
                        OnboardingCompactMorphSlider(
                            title: "Leaner torso",
                            value: goalShapeBinding(\.leanerTorso)
                        )
                        OnboardingCompactMorphSlider(
                            title: "Upper body",
                            value: goalShapeBinding(\.upperBodyDevelopment)
                        )
                        OnboardingCompactMorphSlider(
                            title: "Lower body",
                            value: goalShapeBinding(\.lowerBodyDevelopment)
                        )
                    }
                } else {
                    Text("Your baseline uses the measurements and optional photos you provided.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 94, alignment: .topLeading)
                }

                HStack(spacing: 10) {
                    ForEach(AnatomyViewAngle.allCases) { angle in
                        Button {
                            bodyGoalAngle = angle
                            interactionFeedback += 1
                        } label: {
                            Text(angle.title)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(bodyGoalAngle == angle ? ReconTheme.warmWhite : .secondary)
                                .frame(maxWidth: .infinity, minHeight: 34)
                                .background(bodyGoalAngle == angle ? ReconTheme.accent.opacity(0.24) : Color.clear, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .onAppear {
            if mappedBodyMeasurements.isEmpty {
                bodyGoalMix = 1
            }
        }
    }

    private var photosStep: some View {
        OnboardingStepLayout(
            eyebrow: "FIRST CHECK-IN",
            title: "Set your baseline.",
            subtitle: "Add 2–3 photos to compare against future check-ins. This is optional."
        ) {
            OnboardingPhotoMappingStep(
                photos: $progressPhotos,
                mappedMeasurements: $mappedBodyMeasurements,
                mappingConfidence: $bodyMappingConfidence,
                mappingSource: $bodyMappingSource,
                heightInches: heightInches,
                weightPounds: weight,
                sex: resolvedSex,
                mappingService: BodyPhotoMappingServiceFactory.make(client: authSession.client),
                usesRemoteAI: authSession.client != nil
            )
        }
    }

    private var paceStep: some View {
        OnboardingStepLayout(
            eyebrow: "PLAN INTENSITY",
            title: "Choose your plan intensity.",
            subtitle: "Pick the pace you can sustain week after week."
        ) {
            OnboardingIntensityPicker(
                selection: paceDifficulty,
                weeksForIntensity: weeks(for:)
            ) { intensity in
                applyPaceDifficulty(intensity)
                interactionFeedback += 1
            }
        }
        .onAppear {
            if let paceDifficulty {
                applyPaceDifficulty(paceDifficulty)
            }
        }
    }

    private var planStep: some View {
        let isReady = generatedProgram?.requestHash == currentPlanRequestHash
        return OnboardingStepLayout(
            eyebrow: showsPlanDetails ? "PLAN DETAILS" : "YOUR PLAN",
            title: planStepTitle(isReady: isReady)
        ) {
            if let generatedProgram, isReady {
                if showsPlanDetails {
                    planDetailsContent(program: generatedProgram)
                } else {
                    planTransformationContent(program: generatedProgram)
                }
            } else {
                planBuildingContent
            }
        }
        .onAppear {
            if trainingDays.isEmpty || gymSessionMinutes == nil {
                useRecommendedSchedule()
            }
        }
        .task(id: currentPlanRequestHash) {
            await buildPlanIfNeeded()
        }
        .onChange(of: currentPlanRequestHash) { _, _ in
            showsPlanDetails = false
        }
    }

    private func planTransformationContent(program: GeneratedWorkoutProgram) -> some View {
        VStack(spacing: 18) {
            PlanReadyExerciseGallery(program: program)
                .frame(height: 210)

            PlanBuildIdentity(
                goal: resolvedGoal.title,
                weeks: timelinePreview.effectiveWeeks,
                trainingDays: program.sessions.count
            )

            Text("\(trainingPlanPreview.sessionMinutes)-minute sessions · \(trainingPlanPreview.dailyStepTarget.formatted()) daily steps")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity)
        .clipped()
    }

    private func planDetailsContent(program: GeneratedWorkoutProgram) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            PlanSectionHeader(title: "DAILY TARGETS", systemImage: "scope")

            HStack(spacing: 0) {
                PlanRevealMetric(label: "CALORIES", value: planPreview.weeklyAverageMacros.calories.formatted())
                Divider().frame(height: 42).overlay(Color.white.opacity(0.1))
                PlanRevealMetric(label: "PROTEIN", value: "\(planPreview.weeklyAverageMacros.proteinGrams)g")
                Divider().frame(height: 42).overlay(Color.white.opacity(0.1))
                PlanRevealMetric(label: "STEPS", value: trainingPlanPreview.dailyStepTarget.formatted())
            }

            PlanSectionHeader(title: "OUTCOME", systemImage: "flag.checkered")

            HStack(alignment: .firstTextBaseline) {
                Text(measurementSystem.formattedWeight(pounds: weight))
                Image(systemName: "arrow.right")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(ReconTheme.accentBright)
                Text(measurementSystem.formattedWeight(pounds: targetWeight))
                Spacer()
                Text(timelinePreview.hasWeightChangeProjection ? timelinePreview.estimatedCompletionDate.formatted(.dateTime.month(.abbreviated).day()) : "Review after 14 days")
                    .foregroundStyle(ReconTheme.accentBright)
            }
            .font(.title3.weight(.bold))

            PlanSectionHeader(title: "TRAINING WEEK", systemImage: "calendar")

            VStack(spacing: 0) {
                PlanRevealRow(label: "Training", value: "\(program.splitName) · \(program.sessions.count)x/week")
                PlanRevealRow(label: "Sessions", value: "\(trainingPlanPreview.sessionMinutes) minutes")
                PlanRevealRow(label: "Gym days", value: formattedTrainingDays)
                PlanRevealRow(
                    label: "Conditioning",
                    value: trainingPlanPreview.weeklyConditioningMinutes > 0
                        ? "\(trainingPlanPreview.weeklyConditioningMinutes) min/week"
                        : "Steps only"
                )
            }

            VStack(alignment: .leading, spacing: 9) {
                PlanSectionHeader(title: "WHY THIS FITS", systemImage: "sparkles")
                Text(program.rationale)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            PlanSectionHeader(title: "FINISH SETUP", systemImage: "slider.horizontal.3")

            Button {
                isAdjustingSchedule = true
                showsScheduleAdjustment = true
            } label: {
                OnboardingPlanActionLabel(
                    title: "Adjust availability",
                    detail: "Changing availability rebuilds your workouts",
                    systemImage: "calendar"
                )
            }
            .buttonStyle(.plain)

            Button {
                showsBaselinePhotos = true
            } label: {
                OnboardingPlanActionLabel(
                    title: progressPhotos.isEmpty ? "Set baseline photos" : "Baseline ready",
                    detail: progressPhotos.isEmpty
                        ? "Optional · compare future check-ins"
                        : "\(progressPhotos.count) photo\(progressPhotos.count == 1 ? "" : "s") added on this device",
                    systemImage: progressPhotos.isEmpty ? "camera.fill" : "checkmark.seal.fill"
                )
            }
            .buttonStyle(.plain)
        }
    }

    private var planBuildingContent: some View {
        VStack(spacing: 24) {
            PlanBuildExerciseGallery(isActive: generationState.isBuilding)
                .frame(height: 250)

            Text("Expert exercise selection, built around you")
                .font(.title2.weight(.bold))
                .foregroundStyle(ReconTheme.warmWhite)
                .multilineTextAlignment(.center)

            VStack(alignment: .leading, spacing: 12) {
                PlanBuildMessageCarousel(messages: planBuildMessages)
                PlanBuildLoadingTrack(isActive: generationState.isBuilding)
                    .frame(height: 5)
            }

            if case .failed(let failure) = generationState {
                VStack(spacing: 14) {
                    Text(failure.localizedDescription)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Retry") {
                        Task { await buildPlan(force: true) }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(ReconTheme.accent)
                }
            }

        }
        .frame(maxWidth: .infinity)
    }

    private var planBuildMessages: [String] {
        let focus = planBlueprint.focusRegions.map(\.title)
        let movement = preferredConditioning.map(\.title).sorted()
        return [
            focus.isEmpty
                ? "Balancing your full body"
                : "Building around \(focus.formattedList)",
            "Choosing your strongest exercise mix",
            "Fitting every session into \(trainingPlanPreview.sessionMinutes) minutes",
            movement.isEmpty
                ? "Placing recovery between gym days"
                : "Fitting \(movement.formattedList) around recovery",
            "Checking your first four weeks"
        ]
    }

    private var scheduleAdjustmentSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("DAYS I CAN RELIABLY TRAIN")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                        Text("Recon may use fewer days when recovery or adherence calls for it.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 8) {
                        ForEach(2...maximumSelectableTrainingDays, id: \.self) { count in
                            Button {
                                setTrainingDayCount(count)
                            } label: {
                                Text("\(count)")
                                    .font(.headline.monospacedDigit().weight(.bold))
                                    .foregroundStyle(trainingDays.count == count ? ReconTheme.warmWhite : .secondary)
                                    .frame(maxWidth: .infinity, minHeight: 46)
                                    .background(
                                        trainingDays.count == count ? ReconTheme.accent : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    )
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .stroke(Color.white.opacity(0.14), lineWidth: 1)
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    WeekdayPicker(selection: $trainingDays)

                    VStack(alignment: .leading, spacing: 12) {
                        Text("TIME I CAN RELIABLY GIVE")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                        Picker("Gym session length", selection: $gymSessionMinutes) {
                            ForEach([30, 45, 60, 75], id: \.self) { minutes in
                                Text("\(minutes)m").tag(Optional(minutes))
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    Label(
                        "Your plan is now \(trainingPlanPreview.splitName), \(trainingPlanPreview.gymWeekdays.count)x\(trainingPlanPreview.sessionMinutes)m, with \(trainingPlanPreview.dailyStepTarget.formatted()) daily steps.",
                        systemImage: "arrow.triangle.2.circlepath"
                    )
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(ReconTheme.accentBright)
                }
                .padding(24)
            }
            .scrollIndicators(.hidden)
            .background(ReconTheme.canvas.ignoresSafeArea())
            .navigationTitle("Adjust availability")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        showsScheduleAdjustment = false
                    }
                    .fontWeight(.bold)
                    .disabled(trainingDays.count < PlanningPolicy.current.minimumStrengthDays || gymSessionMinutes == nil)
                }
            }
            .toolbarBackground(ReconTheme.canvas, for: .navigationBar)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(ReconTheme.canvas)
    }

    private var baselinePhotoSheet: some View {
        NavigationStack {
            ScrollView {
                photosStep
                    .padding(24)
            }
            .scrollIndicators(.hidden)
            .background(ReconTheme.canvas.ignoresSafeArea())
            .navigationTitle("First check-in")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        showsBaselinePhotos = false
                    }
                    .fontWeight(.bold)
                }
            }
            .toolbarBackground(ReconTheme.canvas, for: .navigationBar)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(ReconTheme.canvas)
    }

    private var activitiesStep: some View {
        OnboardingStepLayout(
            eyebrow: "OPTIONAL EXTRA MOVEMENT",
            title: "What else gets you moving?"
        ) {
            VStack(alignment: .leading, spacing: 18) {
                VStack(spacing: 10) {
                    ForEach(activityRows, id: \.self) { row in
                        HStack(spacing: 10) {
                            ForEach(row) { activity in
                            OnboardingSelectionTile(
                                title: activity == .sport ? sportSelectionTitle : activity.title,
                                systemImage: activity.systemImage,
                                isSelected: preferredConditioning.contains(activity)
                            ) {
                                selectConditioning(activity)
                            }
                        }
                        }
                    }
                }

                Label(
                    preferredConditioning.isEmpty
                        ? "Daily steps are already built into every plan."
                        : "Recon will fit these around your gym days.",
                    systemImage: preferredConditioning.isEmpty ? "figure.walk" : "checkmark.circle.fill"
                )
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.top, 10)
            }
        }
    }

    private var fitnessConnectionStep: some View {
        OnboardingStepLayout(
            eyebrow: "FITNESS CONNECTION",
            title: "Connect Apple Health."
        ) {
            AppleHealthConnectionSection(isOnboarding: true)
        }
    }

    private var activityRows: [[ConditioningActivity]] {
        [
            [.running, .cycling],
            [.swimming, .sport]
        ]
    }

    private var sportSelectionTitle: String {
        switch preferredSports.count {
        case 0: "Sport"
        case 1: preferredSports.first?.title ?? "Sport"
        default: "\(preferredSports.count) sports"
        }
    }

    private var planPreview: CutBulkPlan {
        NutritionCalculator.plan(for: previewProfile)
    }

    private var trainingPlanPreview: AdaptiveTrainingPlan {
        WorkoutPlanner.trainingPlan(for: previewProfile)
    }

    private var recommendedTrainingPlan: AdaptiveTrainingPlan {
        WorkoutPlanner.recommendedTrainingPlan(for: previewProfile)
    }

    private var maximumSelectableTrainingDays: Int {
        WorkoutPlanner.resolvedTrainingDemand(for: previewProfile).maximumStrengthDays
    }

    private var formattedTrainingDays: String {
        let symbols = Calendar.current.shortWeekdaySymbols
        return trainingPlanPreview.gymWeekdays
            .sorted { (($0 + 5) % 7) < (($1 + 5) % 7) }
            .map { symbols[$0 - 1] }
            .joined(separator: ", ")
    }

    private var recommendedTimeline: GoalTimelinePlan {
        var profile = previewProfile
        profile.desiredTimelineWeeks = nil
        return NutritionCalculator.goalTimeline(for: profile)
    }

    private func weeks(for difficulty: GoalPaceDifficulty) -> Int {
        var profile = previewProfile
        profile.paceDifficulty = difficulty
        profile.equipment = resolvedEquipment
        return NutritionCalculator.timelineWeeks(for: difficulty, profile: profile)
    }

    private func applyPaceDifficulty(_ difficulty: GoalPaceDifficulty) {
        let selectedWeeks = weeks(for: difficulty)
        paceDifficulty = difficulty
        if equipment.isEmpty { equipment = [.fullGym] }
        desiredWeeks = selectedWeeks
        usesCustomTimeline = false
        gymSessionMinutes = difficulty.trainingDemand.sessionMinutes
    }

    private var targetWeightBounds: TargetWeightBounds {
        NutritionCalculator.targetWeightBounds(for: previewProfile)
    }

    private var currentAnatomyState: AnatomyRenderState {
        AnatomyMorphEngine.renderState(
            measurements: mappedBodyMeasurements,
            heightInches: heightInches,
            weightPounds: weight,
            sex: resolvedSex
        )
    }

    private var goalAnatomyState: AnatomyRenderState {
        AnatomyMorphEngine.renderState(
            measurements: mappedBodyMeasurements,
            heightInches: heightInches,
            weightPounds: targetWeight,
            sex: resolvedSex,
            settings: morphSettings,
            priorities: anatomyPriorities,
            isGoal: true
        )
    }

    private var anatomyScanProvider: AnatomyScanProvider {
        switch bodyMappingSource {
        case .openAI:
            return .openAI
        case .profileEstimate:
            return .profileEstimate
        default:
            return .onDeviceVision
        }
    }

    private func goalShapeBinding(
        _ keyPath: WritableKeyPath<AnatomyMorphSettings, Double>
    ) -> Binding<Double> {
        Binding(
            get: { morphSettings[keyPath: keyPath] },
            set: { value in
                morphSettings[keyPath: keyPath] = value
                bodyGoalMix = 1
            }
        )
    }

    private var heightInches: Double {
        Double(feet * 12 + inches)
    }

    @ViewBuilder
    private var heightPicker: some View {
        switch measurementSystem {
        case .us:
            HStack(spacing: 0) {
                Picker("Feet", selection: $feet) {
                    ForEach(4...7, id: \.self) { value in
                        Text("\(value) ft").tag(value)
                    }
                }
                .pickerStyle(.wheel)

                Picker("Inches", selection: $inches) {
                    ForEach(0...11, id: \.self) { value in
                        Text("\(value) in").tag(value)
                    }
                }
                .pickerStyle(.wheel)
            }
            .onChange(of: feet) { _, _ in normalizeTarget(for: weight) }
            .onChange(of: inches) { _, _ in normalizeTarget(for: weight) }
        case .metric:
            Picker("Height in centimeters", selection: heightCentimeters) {
                ForEach(122...241, id: \.self) { value in
                    Text("\(value) cm").tag(value)
                }
            }
            .pickerStyle(.wheel)
        }
    }

    @ViewBuilder
    private var weightPicker: some View {
        switch measurementSystem {
        case .us:
            Picker("Weight in pounds", selection: weightPounds) {
                ForEach(70...650, id: \.self) { value in
                    Text("\(value) lb").tag(value)
                }
            }
            .pickerStyle(.wheel)
        case .metric:
            Picker("Weight in kilograms", selection: weightKilograms) {
                ForEach(32...295, id: \.self) { value in
                    Text("\(value) kg").tag(value)
                }
            }
            .pickerStyle(.wheel)
        }
    }

    private var heightCentimeters: Binding<Int> {
        Binding(
            get: {
                Int(Measurement(value: heightInches, unit: UnitLength.inches)
                    .converted(to: .centimeters).value.rounded())
            },
            set: { centimeters in
                let totalInches = Int(Measurement(value: Double(centimeters), unit: UnitLength.centimeters)
                    .converted(to: .inches).value.rounded())
                feet = totalInches / 12
                inches = totalInches % 12
                normalizeTarget(for: weight)
            }
        )
    }

    private var weightPounds: Binding<Int> {
        Binding(
            get: { Int(weight.rounded()) },
            set: { pounds in
                weight = Double(pounds)
                normalizeTarget(for: weight)
            }
        )
    }

    private var weightKilograms: Binding<Int> {
        Binding(
            get: {
                Int(Measurement(value: weight, unit: UnitMass.pounds)
                    .converted(to: .kilograms).value.rounded())
            },
            set: { kilograms in
                weight = Measurement(value: Double(kilograms), unit: UnitMass.kilograms)
                    .converted(to: .pounds).value
                normalizeTarget(for: weight)
            }
        )
    }

    private var selectionColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 10), count: 2)
    }

    private var resolvedGoal: GoalType { goal ?? .cut }
    private var resolvedSex: BiologicalSex { sex ?? .male }
    private var resolvedActivityLevel: ActivityLevel { activityLevel ?? .light }
    private var resolvedExperience: TrainingExperience {
        experience ?? .intermediate
    }
    private var resolvedEquipment: Set<EquipmentAccess> {
        equipment.isEmpty ? [.fullGym] : equipment
    }
    private var resolvedGymSessionMinutes: Int { gymSessionMinutes ?? 60 }

    private var planFooterTitle: String {
        guard generatedProgram?.requestHash == currentPlanRequestHash else {
            return "Building plan…"
        }
        return showsPlanDetails ? "Start plan" : "See plan"
    }

    private func planStepTitle(isReady: Bool) -> String {
        guard isReady else { return "Building your plan" }
        return showsPlanDetails
            ? "Your plan, at a glance."
            : "Your \(timelinePreview.effectiveWeeks)-week \(resolvedGoal.title.lowercased()) is ready."
    }

    private var canAdvance: Bool {
        switch step {
        case .goal:
            goal != nil
        case .body:
            sex != nil
        case .experience:
            experience != nil
        case .frequency:
            requestedTrainingDayCount != nil
        case .availability:
            requestedTrainingDayCount.map { trainingDays.count == $0 } ?? false
        case .target:
            targetWeightBounds.contains(targetWeight)
        case .bodyFocus:
            anatomyPriorities.contains { $0.value != .maintain }
        case .pace:
            paceDifficulty != nil
        case .plan:
            trainingDays.count >= PlanningPolicy.current.minimumStrengthDays
                && gymSessionMinutes != nil
                && generatedProgram?.requestHash == currentPlanRequestHash
        default:
            true
        }
    }

    private func advance() {
        interactionFeedback += 1
        if step == .plan {
            if generatedProgram?.requestHash == currentPlanRequestHash, !showsPlanDetails {
                withAnimation(.snappy) { showsPlanDetails = true }
                return
            }
            saveProfile()
            return
        }
        if step == .bodyFocus {
            bodyGoalMix = 1
        }
        guard let next = OnboardingStep(rawValue: step.rawValue + 1) else { return }
        withAnimation(.snappy) { step = next }
    }

    private func setGoal(_ newGoal: GoalType) {
        goal = newGoal
        var profile = previewProfile
        profile.goal = newGoal
        targetWeight = NutritionCalculator.targetWeightBounds(for: profile).suggestedPounds
        hasCustomizedTargetWeight = false
        usesCustomTimeline = nil
        paceDifficulty = nil
        requestedTrainingDayCount = nil
        trainingDays = []
        interactionFeedback += 1
    }

    private func normalizeTarget(for newWeight: Double) {
        guard newWeight > 0 else { return }
        let bounds = NutritionCalculator.targetWeightBounds(for: previewProfile)
        targetWeight = hasCustomizedTargetWeight
            ? bounds.clamped(targetWeight)
            : bounds.suggestedPounds
    }

    private func useRecommendedSchedule() {
        trainingDays = recommendedTrainingPlan.gymWeekdays
        requestedTrainingDayCount = trainingDays.count
        gymSessionMinutes = recommendedTrainingPlan.sessionMinutes
        isAdjustingSchedule = false
        interactionFeedback += 1
    }

    private func setTrainingDayCount(_ count: Int) {
        let spacedDays: [Int: Set<Int>] = [
            2: [2, 5],
            3: [2, 4, 6],
            4: [2, 3, 5, 7],
            5: [2, 3, 4, 6, 7]
        ]
        let resolvedCount = min(max(count, 2), 5)
        requestedTrainingDayCount = resolvedCount
        trainingDays = spacedDays[resolvedCount] ?? [2, 5]
        isAdjustingSchedule = true
        interactionFeedback += 1
    }

    @MainActor
    private func buildPlanIfNeeded() async {
        guard step == .plan, let hash = currentPlanRequestHash else { return }
        if let generatedProgram, generatedProgram.requestHash == hash {
            do {
                try WorkoutProgramValidator.validate(
                    generatedProgram,
                    blueprint: planBlueprint,
                    catalog: ExerciseCatalogService.loadCatalog()
                )
                generationState = .ready
                return
            } catch {
                self.generatedProgram = nil
            }
        }
        await buildPlan(force: false)
    }

    @MainActor
    private func buildPlan(force: Bool) async {
        guard let hash = currentPlanRequestHash else {
            generationState = .failed(.invalidResult("missing request hash"))
            return
        }
        if !force, case .building = generationState { return }

        if planGenerationInputHash != hash {
            generatedProgram = nil
            planGenerationInputHash = hash
            planGenerationRequestID = UUID()
        } else if planGenerationRequestID == nil {
            planGenerationRequestID = UUID()
        }
        guard let requestID = planGenerationRequestID else { return }

        let blueprint = planBlueprint
        let service = AIPlanServiceFactory.make(client: authSession.client)
        let retryDelays = PlanGenerationRetryPolicy.delaysInSeconds
        var finalFailure: PlanGenerationFailure = .unknown

        for (attempt, delay) in retryDelays.enumerated() {
            guard !Task.isCancelled, currentPlanRequestHash == hash else { return }
            if delay > 0 {
                do {
                    try await Task.sleep(for: .seconds(delay))
                } catch {
                    return
                }
            }
            generationState = .building(attempt: attempt)

            do {
                let request = PlanGenerationRequest(
                    requestID: requestID,
                    profileID: profileID,
                    requestHash: hash,
                    blueprint: blueprint,
                    useFallbackModel: PlanGenerationRetryPolicy.usesFallbackModel(onAttempt: attempt)
                )
                let selection = try await service.generatePlan(for: request)
                let program = try WorkoutProgramValidator.materialize(
                    selection: selection,
                    blueprint: blueprint,
                    profileID: profileID,
                    requestHash: hash,
                    catalog: ExerciseCatalogService.loadCatalog(),
                    effectiveDate: previewProfile.planStartDate
                )
                try WorkoutProgramValidator.validate(
                    program,
                    blueprint: blueprint,
                    catalog: ExerciseCatalogService.loadCatalog()
                )
                guard !Task.isCancelled, currentPlanRequestHash == hash else { return }
                generatedProgram = program
                generationState = .ready
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                persistDraft()
                return
            } catch let failure as PlanGenerationFailure {
                finalFailure = failure
            } catch let validation as WorkoutProgramValidationError {
                finalFailure = .invalidResult(validation.localizedDescription)
            } catch {
                finalFailure = .unknown
            }
        }

        guard currentPlanRequestHash == hash else { return }
        generationState = .failed(finalFailure)
        UINotificationFeedbackGenerator().notificationOccurred(.error)
        persistDraft()
    }

    private func saveProfile() {
        UserDefaults.standard.set(measurementSystem.rawValue, forKey: "recon.weightUnit")
        guard
            let goal,
            let sex,
            let paceDifficulty,
            let gymSessionMinutes,
            let generatedProgram,
            generatedProgram.requestHash == currentPlanRequestHash,
            generatedProgram.profileID == profileID
        else {
            saveErrorMessage = "Your personalized workout plan must finish before Recon can start week 1."
            return
        }

        saveErrorMessage = nil

        let profile = UserProfile(
            id: profileID,
            goal: goal,
            sex: sex,
            age: age,
            heightInches: heightInches,
            startingWeightPounds: weight,
            currentWeightPounds: weight,
            targetWeightPounds: targetWeight,
            planStartDate: .now,
            desiredTimelineWeeks: nil,
            paceDifficulty: paceDifficulty,
            activityLevel: resolvedActivityLevel,
            experience: resolvedExperience,
            equipment: resolvedEquipment,
            preferredTrainingWeekdays: trainingDays,
            wantsCardio: wantsCardio,
            anatomyPriorities: anatomyPriorities.filter { $0.value != .maintain },
            gymSessionMinutes: gymSessionMinutes,
            preferredConditioning: preferredConditioning,
            preferredSports: preferredSports,
            openToConditioningSuggestions: openToConditioningSuggestions
        )
        modelContext.insert(profile)
        do {
            modelContext.insert(try WorkoutProgramRecord(program: generatedProgram))
        } catch {
            modelContext.rollback()
            saveErrorMessage = "Recon could not save the generated workout plan. Try again."
            return
        }

        let baselineDate = profile.planStartDate ?? .now
        let baselineWeight = WeightLog(date: baselineDate, weightPounds: weight)
        modelContext.insert(baselineWeight)

        if !progressPhotos.isEmpty {
            let baselineCheckIn = BodyProgressCheckIn(
                weightLogID: baselineWeight.id,
                date: baselineDate,
                weightPounds: weight,
                notes: "Onboarding baseline"
            )
            modelContext.insert(baselineCheckIn)
            for (pose, imageData) in progressPhotos {
                modelContext.insert(
                    BodyProgressPhoto(
                        checkInID: baselineCheckIn.id,
                        date: baselineDate,
                        weightPounds: weight,
                        pose: pose,
                        imageData: imageData
                    )
                )
            }
        }

        if !mappedBodyMeasurements.isEmpty {
            let scan = BodyScanRecord(
                completedAt: .now,
                nextEligibleScanDate: Calendar.current.date(byAdding: .day, value: 28, to: .now),
                provider: anatomyScanProvider,
                status: .ready,
                heightInches: heightInches,
                weightPounds: weight,
                topologySignature: "recon-vision-silhouette-v1",
                sourcePhotosWereUploaded: bodyMappingSource == .openAI
            )
            modelContext.insert(scan)
            for measurement in mappedBodyMeasurements {
                modelContext.insert(
                    BodyScanMeasurement(
                        scanID: scan.id,
                        name: measurement.name,
                        value: measurement.value,
                        unit: measurement.unit
                    )
                )
            }
        }

        do {
            try modelContext.save()
            hasCompletedOnboarding = true
            OnboardingDraftStore.clear()
        } catch {
            modelContext.rollback()
            saveErrorMessage = error.localizedDescription
        }
    }

    private func safetyIcon(for status: PlanSafetyStatus) -> String {
        switch status {
        case .recommended: "checkmark.seal.fill"
        case .intensified: "flame.fill"
        case .maxSafe: "exclamationmark.triangle.fill"
        case .unsafe: "xmark.octagon.fill"
        }
    }

    private func selectConditioning(_ activity: ConditioningActivity) {
        if activity == .sport {
            showsSportPicker = true
        } else {
            toggleConditioning(activity)
        }
    }

    private func applySports(_ sports: Set<PreferredSport>) {
        preferredSports = sports
        if sports.isEmpty {
            preferredConditioning.remove(.sport)
        } else {
            preferredConditioning.insert(.sport)
        }
        updateConditioningPreferences()
    }

    private func toggleConditioning(_ activity: ConditioningActivity) {
        if preferredConditioning.contains(activity) {
            preferredConditioning.remove(activity)
        } else {
            preferredConditioning.insert(activity)
        }
        updateConditioningPreferences()
    }

    private func updateConditioningPreferences() {
        wantsCardio = !preferredConditioning.isEmpty
        openToConditioningSuggestions = !preferredConditioning.isEmpty
        interactionFeedback += 1
    }
}

private enum OnboardingStep: Int, CaseIterable {
    case goal
    case body
    case units
    case measurements
    case target
    case experience
    case frequency
    case availability
    case bodyFocus
    case activities
    case fitnessConnection
    case pace
    case plan

    var progress: Double {
        Double(rawValue + 1) / Double(Self.allCases.count)
    }

    var positionLabel: String {
        return "\(rawValue + 1)/\(Self.allCases.count)"
    }
}

private enum PlanBuildUIState: Equatable {
    case idle
    case building(attempt: Int)
    case ready
    case failed(PlanGenerationFailure)

    var isBuilding: Bool {
        if case .building = self { return true }
        return false
    }
}

private struct PlanSectionHeader: View {
    var title: String
    var systemImage: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.caption.weight(.bold))
                .foregroundStyle(ReconTheme.accentBright)
                .frame(width: 16)
            Text(title)
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
            Rectangle()
                .fill(Color.white.opacity(0.1))
                .frame(height: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

private struct PlanBuildIdentity: View {
    var goal: String
    var weeks: Int
    var trainingDays: Int

    var body: some View {
        HStack(spacing: 0) {
            identityValue(goal.uppercased(), label: "GOAL")
            Divider().frame(height: 38).overlay(Color.white.opacity(0.1))
            identityValue("\(weeks)", label: "WEEKS")
            Divider().frame(height: 38).overlay(Color.white.opacity(0.1))
            identityValue("\(trainingDays)", label: "GYM DAYS")
        }
    }

    private func identityValue(_ value: String, label: String) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.headline.monospacedDigit().weight(.bold))
                .foregroundStyle(ReconTheme.warmWhite)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(label)
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

private struct PlanBuildExerciseGallery: View {
    var isActive: Bool

    private let images = [
        "ExerciseImages/Barbell_Full_Squat/0.jpg",
        "ExerciseImages/Barbell_Bench_Press_-_Medium_Grip/0.jpg",
        "ExerciseImages/Bent_Over_Barbell_Row/0.jpg"
    ]

    var body: some View {
        GeometryReader { proxy in
            let cardWidth = max((proxy.size.width - 20) / 3, 1)
            HStack(spacing: 10) {
                ForEach(Array(images.enumerated()), id: \.offset) { index, imageName in
                    ExerciseImageView(imageName: imageName, fallbackURLs: [])
                        .frame(width: cardWidth, height: proxy.size.height)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(alignment: .bottomLeading) {
                            Text(["LOWER", "PUSH", "PULL"][index])
                                .font(.caption2.weight(.black))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 7)
                                .background(Color.black.opacity(0.72), in: UnevenRoundedRectangle(topTrailingRadius: 8))
                        }
                        .scaleEffect(isActive ? 1 : 0.98)
                        .opacity(isActive ? 1 : 0.8)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .animation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: isActive)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Recon is selecting exercises for your plan")
    }
}

private struct PlanReadyExerciseGallery: View {
    var program: GeneratedWorkoutProgram

    private var exercises: [CatalogExercise] {
        let catalog = ExerciseCatalogService.loadCatalog()
        let byID = Dictionary(uniqueKeysWithValues: catalog.map { ($0.id, $0) })
        return program.sessions
            .flatMap(\.exercises)
            .compactMap { byID[$0.catalogExerciseID] }
            .reduce(into: [CatalogExercise]()) { result, exercise in
                if !result.contains(where: { $0.id == exercise.id }) { result.append(exercise) }
            }
            .prefix(3)
            .map { $0 }
    }

    var body: some View {
        GeometryReader { proxy in
            let count = max(exercises.count, 1)
            let totalSpacing = CGFloat(max(count - 1, 0)) * 10
            let cardWidth = max((proxy.size.width - totalSpacing) / CGFloat(count), 1)

            HStack(spacing: 10) {
                ForEach(exercises) { exercise in
                    ExerciseImageView(exercise: exercise)
                        .frame(width: cardWidth, height: proxy.size.height)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(alignment: .bottom) {
                            Text(exercise.name)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.white)
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity)
                                .padding(7)
                                .background(Color.black.opacity(0.76))
                        }
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)

            if exercises.isEmpty {
                PlanBuildExerciseGallery(isActive: false)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct PlanBuildStageRail: View {
    var state: PlanBuildUIState

    var body: some View {
        HStack(spacing: 7) {
            stage(title: "TARGETS", systemImage: "checkmark", style: .complete)
            connector(isComplete: true)
            stage(
                title: "WORKOUTS",
                systemImage: workoutSystemImage,
                style: workoutStyle
            )
            connector(isComplete: false)
            stage(title: "FINAL CHECK", systemImage: "circle", style: .waiting)
        }
        .frame(maxWidth: .infinity)
    }

    private var workoutStyle: StageStyle {
        if case .failed = state { return .failed }
        return state.isBuilding ? .active : .waiting
    }

    private var workoutSystemImage: String {
        if case .failed = state { return "exclamationmark" }
        return "dumbbell.fill"
    }

    private func stage(title: String, systemImage: String, style: StageStyle) -> some View {
        VStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.caption.weight(.black))
                .foregroundStyle(style.foregroundColor)
                .frame(width: 28, height: 28)
                .background(style.backgroundColor, in: Circle())
                .overlay {
                    Circle().stroke(style.borderColor, lineWidth: 1)
                }
                .symbolEffect(.pulse, options: .repeating, isActive: style == .active)
            Text(title)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(style == .waiting ? Color.secondary : ReconTheme.warmWhite)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(width: 68)
        .accessibilityElement(children: .combine)
    }

    private func connector(isComplete: Bool) -> some View {
        Rectangle()
            .fill(isComplete ? ReconTheme.accentBright.opacity(0.7) : Color.white.opacity(0.12))
            .frame(maxWidth: .infinity)
            .frame(height: 2)
            .offset(y: -9)
    }

    private enum StageStyle: Equatable {
        case complete
        case active
        case waiting
        case failed

        var foregroundColor: Color {
            switch self {
            case .complete, .active: ReconTheme.warmWhite
            case .waiting: Color.white.opacity(0.28)
            case .failed: ReconTheme.accentBright
            }
        }

        var backgroundColor: Color {
            switch self {
            case .complete, .active: ReconTheme.accent
            case .waiting: Color.white.opacity(0.06)
            case .failed: ReconTheme.accent.opacity(0.14)
            }
        }

        var borderColor: Color {
            switch self {
            case .complete, .active, .failed: ReconTheme.accentBright
            case .waiting: Color.white.opacity(0.14)
            }
        }
    }
}

private struct PlanTransformationReveal: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealsGoal = false
    var current: AnatomyRenderState
    var goal: AnatomyRenderState
    var sex: BiologicalSex

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            figure(
                state: current,
                label: "CURRENT",
                labelColor: .secondary
            )

            Image(systemName: "arrow.right")
                .font(.title3.weight(.black))
                .foregroundStyle(ReconTheme.accentBright)
                .offset(x: revealsGoal ? 3 : -3)
                .frame(width: 34)

            figure(
                state: goal,
                label: "GOAL",
                labelColor: ReconTheme.accentBright
            )
            .opacity(revealsGoal ? 1 : 0.18)
            .scaleEffect(revealsGoal ? 1 : 0.92)
            .offset(x: revealsGoal ? 0 : 14)
        }
        .onAppear {
            guard !reduceMotion else {
                revealsGoal = true
                return
            }
            withAnimation(.spring(response: 0.7, dampingFraction: 0.78).delay(0.18)) {
                revealsGoal = true
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Current body illustration transitioning to goal body illustration")
    }

    private func figure(
        state: AnatomyRenderState,
        label: String,
        labelColor: Color
    ) -> some View {
        VStack(spacing: 10) {
            AnatomyRendererView(
                current: state,
                goal: state,
                mix: 1,
                angle: .front,
                sex: sex,
                allowsRegionSelection: false
            )
            .frame(maxWidth: 142, maxHeight: .infinity)

            Text(label)
                .font(.caption2.weight(.black))
                .foregroundStyle(labelColor)
        }
    }
}

private struct PlanBuildBodyPair: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isRaised = false
    var current: AnatomyRenderState
    var goal: AnatomyRenderState
    var sex: BiologicalSex
    var isActive: Bool

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 20) {
                anatomyFigure(angle: .front)
                    .offset(y: isRaised ? -4 : 4)
                anatomyFigure(angle: .back)
                    .offset(y: isRaised ? 4 : -4)
            }

            HStack(spacing: 12) {
                Circle()
                    .fill(ReconTheme.accentBright)
                    .frame(width: 6, height: 6)
                Text("YOUR TRAINING FOCUS")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
                Circle()
                    .fill(ReconTheme.accentBright)
                    .frame(width: 6, height: 6)
            }
        }
        .onAppear { updateAnimation() }
        .onChange(of: isActive) { _, _ in updateAnimation() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Front and back anatomy views showing your training focus")
    }

    private func anatomyFigure(angle: AnatomyViewAngle) -> some View {
        AnatomyRendererView(
            current: current,
            goal: goal,
            mix: 1,
            angle: angle,
            sex: sex,
            allowsRegionSelection: false
        )
        .frame(maxWidth: 148)
        .scaleEffect(isRaised ? 1.015 : 0.985)
        .shadow(color: ReconTheme.accentBright.opacity(isRaised ? 0.18 : 0.06), radius: 14)
    }

    private func updateAnimation() {
        guard isActive, !reduceMotion else {
            isRaised = false
            return
        }
        withAnimation(.easeInOut(duration: 0.92).repeatForever(autoreverses: true)) {
            isRaised = true
        }
    }
}

private struct PlanBuildLoadingTrack: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isTrailing = false
    var isActive: Bool

    var body: some View {
        GeometryReader { proxy in
            let segmentWidth = max(54, proxy.size.width * 0.28)
            Capsule()
                .fill(Color.white.opacity(0.1))
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(ReconTheme.accentBright)
                        .frame(width: segmentWidth)
                        .offset(x: isTrailing ? max(0, proxy.size.width - segmentWidth) : 0)
                }
                .clipShape(Capsule())
        }
        .onAppear { updateAnimation() }
        .onChange(of: isActive) { _, _ in updateAnimation() }
        .accessibilityLabel("Plan generation in progress")
    }

    private func updateAnimation() {
        guard isActive, !reduceMotion else {
            isTrailing = false
            return
        }
        withAnimation(.easeInOut(duration: 1.25).repeatForever(autoreverses: true)) {
            isTrailing = true
        }
    }
}

private struct PlanBuildMessageCarousel: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var messages: [String]

    var body: some View {
        TimelineView(.periodic(from: .now, by: reduceMotion ? 10 : 2.8)) { context in
            let index = messageIndex(at: context.date)
            Text(messages[index])
                .font(.title3.weight(.semibold))
                .foregroundStyle(ReconTheme.warmWhite)
                .multilineTextAlignment(.leading)
                .contentTransition(.opacity)
                .id(index)
                .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.28), value: index)
        }
    }

    private func messageIndex(at date: Date) -> Int {
        guard !messages.isEmpty else { return 0 }
        let interval = reduceMotion ? 10.0 : 2.8
        return Int(date.timeIntervalSinceReferenceDate / interval) % messages.count
    }
}

private extension Collection where Element == String {
    var formattedList: String {
        let values = Array(self)
        switch values.count {
        case 0: return "your plan"
        case 1: return values[0]
        case 2: return "\(values[0]) and \(values[1])"
        default: return "\(values.dropLast().joined(separator: ", ")), and \(values.last ?? "")"
        }
    }
}

extension GoalPaceDifficulty {
    var intensityDescription: String {
        switch self {
        case .easy: "Slow and steady."
        case .medium: "Now we're getting somewhere."
        case .hard: "Oh, so you're tough?"
        case .elite: "Okay, you came to work."
        }
    }

    var weeklyCommitment: String {
        if self == .elite {
            return "\(trainingDemand.recommendedStrengthDays)-\(trainingDemand.maximumStrengthDays) gym days / week"
        }
        return "\(trainingDemand.recommendedStrengthDays) gym days / week"
    }

    var color: Color {
        switch self {
        case .easy: Color(red: 0.22, green: 0.76, blue: 0.39)
        case .medium: Color(red: 0.25, green: 0.55, blue: 0.95)
        case .hard: Color(red: 0.96, green: 0.53, blue: 0.16)
        case .elite: ReconTheme.accentBright
        }
    }

}

private enum OnboardingMeasurementSystem: String, CaseIterable, Identifiable {
    case us
    case metric

    var id: String { rawValue }

    var title: String {
        switch self {
        case .us: "US"
        case .metric: "Metric"
        }
    }

    var detail: String {
        switch self {
        case .us: "ft · lb"
        case .metric: "cm · kg"
        }
    }

    var weightUnit: String {
        switch self {
        case .us: "lb"
        case .metric: "kg"
        }
    }

    var sliderStepPounds: Double {
        switch self {
        case .us:
            0.5
        case .metric:
            Measurement(value: 0.5, unit: UnitMass.kilograms).converted(to: .pounds).value
        }
    }

    func displayedWeight(pounds: Double) -> Double {
        switch self {
        case .us:
            pounds
        case .metric:
            Measurement(value: pounds, unit: UnitMass.pounds).converted(to: .kilograms).value
        }
    }

    func formattedWeight(pounds: Double) -> String {
        displayedWeight(pounds: pounds)
            .formatted(.number.precision(.fractionLength(0...1))) + " " + weightUnit
    }

    func formattedHeight(inches: Double) -> String {
        switch self {
        case .us:
            let totalInches = Int(inches.rounded())
            return "\(totalInches / 12) ft \(totalInches % 12) in"
        case .metric:
            let centimeters = Measurement(value: inches, unit: UnitLength.inches)
                .converted(to: .centimeters).value
            return "\(Int(centimeters.rounded())) cm"
        }
    }
}

private struct OnboardingStepLayout<Content: View>: View {
    var eyebrow: String
    var title: String
    var subtitle: String?
    var trailingEyebrow: String?
    @ViewBuilder var content: Content

    init(
        eyebrow: String,
        title: String,
        subtitle: String? = nil,
        trailingEyebrow: String? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.eyebrow = eyebrow
        self.title = title
        self.subtitle = subtitle
        self.trailingEyebrow = trailingEyebrow
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(eyebrow)
                        .foregroundStyle(Color.secondary)
                    Spacer()
                    if let trailingEyebrow {
                        Text(trailingEyebrow)
                            .foregroundStyle(Color.secondary)
                    }
                }
                .font(.caption.weight(.black))
                Text(title)
                    .font(.system(size: 35, weight: .bold))
                    .foregroundStyle(ReconTheme.warmWhite)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 17, weight: .regular))
                        .foregroundStyle(Color.white.opacity(0.72))
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            content
        }
    }
}

private struct OnboardingCurrentGoalPicker: View {
    @Binding var mix: Double

    var body: some View {
        HStack(spacing: 2) {
            stateButton("Current", value: 0)
            stateButton("Goal", value: 1)
        }
        .padding(3)
        .background(Color.white.opacity(0.07), in: Capsule())
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func stateButton(_ title: String, value: Double) -> some View {
        let isSelected = value == 0 ? mix < 0.5 : mix >= 0.5
        return Button {
            withAnimation(.snappy) { mix = value }
        } label: {
            Text(title)
                .font(.caption.weight(.bold))
                .foregroundStyle(isSelected ? ReconTheme.warmWhite : .secondary)
                .frame(maxWidth: .infinity, minHeight: 32)
                .background(isSelected ? ReconTheme.accent : Color.clear, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct OnboardingMorphSlider: View {
    var title: String
    @Binding var value: Double
    var range: ClosedRange<Double> = -1...1

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ReconTheme.warmWhite)
                Spacer()
                Text(valueLabel)
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(value == 0 ? Color.secondary : ReconTheme.accentBright)
            }
            Slider(value: $value, in: range, step: 0.05)
                .tint(ReconTheme.accentBright)
        }
        .padding(.vertical, 7)
        .overlay(alignment: .bottom) { Divider().overlay(Color.white.opacity(0.08)) }
    }

    private var valueLabel: String {
        if abs(value) < 0.025 { return "Neutral" }
        let amount = Int((abs(value) * 100).rounded())
        if range.lowerBound >= 0 { return String(amount) + "%" }
        return (value > 0 ? "+" : "-") + String(amount) + "%"
    }
}

private struct OnboardingCompactMorphSlider: View {
    var title: String
    @Binding var value: Double

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(ReconTheme.warmWhite)
                .frame(width: 88, alignment: .leading)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Slider(value: $value, in: 0...1, step: 0.05)
                .tint(ReconTheme.accentBright)

            Text(value < 0.025 ? "None" : "\(Int((value * 100).rounded()))%")
                .font(.caption2.monospacedDigit().weight(.bold))
                .foregroundStyle(value < 0.025 ? Color.secondary : ReconTheme.accentBright)
                .frame(width: 34, alignment: .trailing)
        }
        .frame(height: 32)
        .overlay(alignment: .bottom) {
            Divider().overlay(Color.white.opacity(0.08))
        }
    }
}

private struct OnboardingPhotoMappingStep: View {
    @Binding var photos: [BodyPhotoPose: Data]
    @Binding var mappedMeasurements: [BodyScanMeasurementValue]
    @Binding var mappingConfidence: Double?
    @Binding var mappingSource: BodyPhotoMappingSource?
    var heightInches: Double
    var weightPounds: Double
    var sex: BiologicalSex
    var mappingService: any BodyPhotoMappingService
    var usesRemoteAI: Bool

    @State private var isMapping = false
    @State private var mappingMessage: String?

    private let validationService = VisionBodyCaptureValidationService()
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            OnboardingPhotoPickerRow(photos: $photos, tileHeight: 150)

            if isMapping || mappingConfidence != nil {
                HStack(spacing: 8) {
                    if isMapping {
                        ProgressView()
                            .tint(ReconTheme.accentBright)
                    } else {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundStyle(ReconTheme.accentBright)
                    }
                    Text(isMapping ? "Preparing your baseline…" : "Baseline ready")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
            }

            if let mappingMessage {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .foregroundStyle(ReconTheme.accentBright)
                    Text(mappingMessage)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "lock.shield.fill")
                    .foregroundStyle(ReconTheme.accentBright)
                Text(privacyMessage)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .task(id: photoInputSignature) {
            await automaticallyMapPhotos()
        }
    }

    private var canMap: Bool {
        photos[.front] != nil && photos[.side] != nil
    }

    private var privacyMessage: String {
        usesRemoteAI
            ? "Saved only on this device for comparisons. A temporary copy may be analyzed by OpenAI."
            : "Saved only on this device for future check-in comparisons."
    }

    private var photoInputSignature: Int {
        var hasher = Hasher()
        for pose in BodyPhotoPose.allCases {
            hasher.combine(pose.rawValue)
            guard let data = photos[pose] else { continue }
            hasher.combine(data.count)
            hasher.combine(data.prefix(32))
            hasher.combine(data.suffix(32))
        }
        return hasher.finalize()
    }

    @MainActor
    private func automaticallyMapPhotos() async {
        mappedMeasurements = []
        mappingConfidence = nil
        mappingSource = nil
        mappingMessage = nil
        guard let front = photos[.front], let side = photos[.side] else {
            isMapping = false
            return
        }

        isMapping = true
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }

        async let frontValidation = validationService.validate(imageData: front)
        async let sideValidation = validationService.validate(imageData: side)
        let validations = await (frontValidation, sideValidation)
        guard !Task.isCancelled else { return }
        if !(validations.0.isValid && validations.1.isValid) {
            useProfileEstimate()
            return
        }

        do {
            let result = try await mappingService.map(
                frontImageData: front,
                sideImageData: side,
                backImageData: photos[.back],
                heightInches: heightInches
            )
            guard !Task.isCancelled else { return }
            mappedMeasurements = result.measurements
            mappingConfidence = result.confidence
            mappingSource = result.source
            mappingMessage = nil
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            isMapping = false
        } catch {
            guard !Task.isCancelled else { return }
            useProfileEstimate()
        }
    }

    @MainActor
    private func useProfileEstimate() {
        mappedMeasurements = AnatomyMorphEngine.profileEstimatedMeasurements(
            heightInches: heightInches,
            weightPounds: weightPounds,
            sex: sex
        )
        mappingConfidence = 0.25
        mappingSource = .profileEstimate
        mappingMessage = nil
        isMapping = false
    }
}

private struct OnboardingBodyGoalEditor: View {
    @Binding var priorities: [MuscleRegion: AnatomyPriority]

    private let bodyRows: [[MuscleRegion?]] = [
        [nil, .shoulders, nil],
        [.chest, .back, .arms],
        [nil, .core, nil],
        [.glutes, .quads, .hamstrings],
        [nil, .calves, nil]
    ]

    private var selectedRegions: Set<MuscleRegion> {
        Set(priorities.compactMap { $0.value == .maintain ? nil : $0.key })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("\(selectedRegions.count) / 3")
                .font(.caption.monospacedDigit().weight(.bold))
                .foregroundStyle(selectedRegions.isEmpty ? Color.secondary : ReconTheme.accentBright)
                .frame(maxWidth: .infinity, alignment: .trailing)

            HStack(spacing: 8) {
                ForEach(0..<3, id: \.self) { index in
                    Capsule()
                        .fill(index < selectedRegions.count ? ReconTheme.accentBright : Color.white.opacity(0.12))
                        .frame(maxWidth: .infinity)
                        .frame(height: 8)
                }
            }

            VStack(spacing: 8) {
                ForEach(bodyRows.indices, id: \.self) { rowIndex in
                    HStack(spacing: 8) {
                        ForEach(bodyRows[rowIndex].indices, id: \.self) { columnIndex in
                            if let region = bodyRows[rowIndex][columnIndex] {
                                OnboardingFocusTile(
                                    region: region,
                                    isSelected: selectedRegions.contains(region),
                                    height: 58
                                ) {
                                    toggle(region)
                                }
                            } else {
                                Color.clear
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 58)
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                }
            }
        }
    }

    private func toggle(_ region: MuscleRegion) {
        if selectedRegions.contains(region) {
            priorities.removeValue(forKey: region)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        } else if selectedRegions.count < 3 {
            priorities[region] = .prioritize
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        } else {
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        }
    }
}

private struct OnboardingFocusTile: View {
    var region: MuscleRegion
    var isSelected: Bool
    var height: CGFloat = 84
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: isSelected ? "checkmark" : "plus")
                    .font(.caption.weight(.black))
                    .foregroundStyle(isSelected ? ReconTheme.accent : .secondary)
                    .frame(width: 21, height: 21)
                    .background(isSelected ? ReconTheme.warmWhite : Color.white.opacity(0.08), in: Circle())

                Text(region.title)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(isSelected ? Color.white : ReconTheme.warmWhite)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? ReconTheme.accent : ReconTheme.canvas)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(isSelected ? ReconTheme.accentBright : Color.white.opacity(0.2), lineWidth: 1.5)
            }
            .background {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? ReconTheme.accentSoft : Color.white.opacity(0.1))
                    .offset(y: 4)
            }
        }
        .buttonStyle(OnboardingFocusButtonStyle())
        .accessibilityLabel("\(region.title), \(isSelected ? "selected" : "not selected")")
        .accessibilityHint(isSelected ? "Double tap to remove" : "Double tap to add as a training focus")
    }
}

private struct OnboardingFocusButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .offset(y: configuration.isPressed ? 3 : 0)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

private struct OnboardingIntensityPicker: View {
    var selection: GoalPaceDifficulty?
    var weeksForIntensity: (GoalPaceDifficulty) -> Int
    var onSelect: (GoalPaceDifficulty) -> Void

    private let orderedIntensities = GoalPaceDifficulty.allCases

    var body: some View {
        VStack(spacing: 12) {
            ForEach(orderedIntensities) { intensity in
                intensityRow(intensity)
            }
        }
        .animation(.snappy(duration: 0.2), value: selection)
    }

    private func intensityRow(_ intensity: GoalPaceDifficulty) -> some View {
        let isSelected = selection == intensity
        let weeks = weeksForIntensity(intensity)
        return Button {
            onSelect(intensity)
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(intensity.title)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(ReconTheme.warmWhite)

                    if intensity == .medium {
                        Text("RECON PICK")
                            .font(.caption2.weight(.black))
                            .foregroundStyle(ReconTheme.accentBright)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(ReconTheme.accentSoft, in: Capsule())
                    }

                    Spacer(minLength: 8)

                    Text("\(weeks) weeks")
                        .font(.headline.monospacedDigit().weight(.bold))
                        .foregroundStyle(isSelected ? ReconTheme.accentBright : .secondary)
                        .lineLimit(1)
                }

                Text(intensity.intensityDescription)
                    .font(.subheadline)
                    .foregroundStyle(Color.white.opacity(0.65))
                    .lineLimit(2)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: 82, alignment: .leading)
            .background(ReconTheme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(isSelected ? ReconTheme.accentBright : ReconTheme.stroke, lineWidth: isSelected ? 2 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(intensity.title), about \(weeks) weeks")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct OnboardingIntensityTrack: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var selection: GoalPaceDifficulty?
    var onSelect: (GoalPaceDifficulty) -> Void

    private let orderedIntensities = Array(GoalPaceDifficulty.allCases.reversed())

    var body: some View {
        GeometryReader { proxy in
            let rowHeight = proxy.size.height / CGFloat(orderedIntensities.count)
            let bottom = proxy.size.height - 8
            let selectedY = selection.flatMap { intensity in
                orderedIntensities.firstIndex(of: intensity).map { rowHeight * (CGFloat($0) + 0.5) }
            }

            ZStack {
                Capsule()
                    .fill(Color.white.opacity(0.14))
                    .frame(width: 6, height: proxy.size.height - rowHeight)

                if let selection, let selectedY {
                    Capsule()
                        .fill(selection.color)
                        .frame(width: 8, height: max(bottom - selectedY, 12))
                        .position(x: proxy.size.width / 2, y: (selectedY + bottom) / 2)
                }

                ForEach(Array(orderedIntensities.enumerated()), id: \.element.id) { index, intensity in
                    let isSelected = selection == intensity
                    ZStack {
                        if isSelected {
                            Circle()
                                .fill(intensity.color.opacity(0.2))
                                .frame(width: 36, height: 36)
                                .blur(radius: 3)
                        }

                        Circle()
                            .fill(isSelected ? ReconTheme.canvas : Color.white.opacity(0.22))
                            .frame(width: isSelected ? 24 : 11, height: isSelected ? 24 : 11)
                            .overlay {
                                Circle()
                                    .strokeBorder(isSelected ? intensity.color : Color.clear, lineWidth: 5)
                            }
                            .shadow(color: isSelected ? intensity.color.opacity(0.65) : .clear, radius: 8)
                    }
                    .position(
                        x: proxy.size.width / 2,
                        y: rowHeight * (CGFloat(index) + 0.5)
                    )
                    .animation(
                        reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.7),
                        value: selection
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let rawIndex = Int(value.location.y / rowHeight)
                        let index = min(max(rawIndex, 0), orderedIntensities.count - 1)
                        let intensity = orderedIntensities[index]
                        if selection != intensity {
                            onSelect(intensity)
                        }
                    }
            )
        }
        .accessibilityHidden(true)
    }
}

private struct OnboardingIntensityStars: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var intensity: GoalPaceDifficulty?

    private var level: Int {
        switch intensity {
        case .easy: 1
        case .medium: 2
        case .hard: 3
        case .elite: 4
        case nil: 1
        }
    }

    private var starColor: Color {
        intensity?.color ?? ReconTheme.warmWhite
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: reduceMotion)) { timeline in
            Canvas { context, size in
                let time = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
                let count = 5 + (level * 3)

                for index in 0..<count {
                    let seed = Double(index + 1)
                    let baseX = size.width * CGFloat(fraction(sin(seed * 41.73) * 9_731.0))
                    let baseY = size.height * CGFloat(fraction(sin(seed * 19.17) * 5_173.0))
                    let speed = 0.28 + (Double(level) * 0.09) + fraction(seed * 0.37) * 0.12
                    let driftX = sin((time * speed) + seed) * (3 + Double(level))
                    let driftY = cos((time * speed * 0.78) + seed * 1.9) * (5 + Double(level))
                    let pulse = reduceMotion ? 0.72 : 0.48 + 0.42 * ((sin(time * (1.4 + speed) + seed) + 1) / 2)
                    let radius = CGFloat(1.7 + fraction(seed * 2.31) * Double(level + 1))
                    let center = CGPoint(x: baseX + driftX, y: baseY + driftY)
                    let path = sparklePath(center: center, radius: radius)

                    context.opacity = pulse * (level == 4 ? 0.66 : 0.5)
                    context.fill(path, with: .color(starColor))
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func fraction(_ value: Double) -> Double {
        value - floor(value)
    }

    private func sparklePath(center: CGPoint, radius: CGFloat) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: center.x, y: center.y - radius * 1.8))
        path.addLine(to: CGPoint(x: center.x + radius * 0.34, y: center.y - radius * 0.34))
        path.addLine(to: CGPoint(x: center.x + radius * 1.8, y: center.y))
        path.addLine(to: CGPoint(x: center.x + radius * 0.34, y: center.y + radius * 0.34))
        path.addLine(to: CGPoint(x: center.x, y: center.y + radius * 1.8))
        path.addLine(to: CGPoint(x: center.x - radius * 0.34, y: center.y + radius * 0.34))
        path.addLine(to: CGPoint(x: center.x - radius * 1.8, y: center.y))
        path.addLine(to: CGPoint(x: center.x - radius * 0.34, y: center.y - radius * 0.34))
        path.closeSubpath()
        return path
    }
}

private struct OnboardingIntensityPreview: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var intensity: GoalPaceDifficulty?
    var strengthDays: Int?

    var body: some View {
        Group {
            if let intensity, let strengthDays {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(strengthDays) DAYS / WEEK")
                            .font(.title3.monospacedDigit().weight(.black))
                            .foregroundStyle(ReconTheme.warmWhite)

                        Spacer()

                        Text(intensity.title.uppercased())
                            .font(.caption.weight(.black))
                            .foregroundStyle(intensity.color)
                    }

                    Text(intensity.intensityDescription)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "slider.vertical.3")
                        .foregroundStyle(ReconTheme.accentBright)
                    Text("Slide or tap to set your intensity.")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, minHeight: 80, alignment: .leading)
        .overlay(alignment: .top) {
            Divider().overlay(Color.white.opacity(0.12))
        }
        .overlay(alignment: .bottom) {
            Divider().overlay(Color.white.opacity(0.12))
        }
        .animation(
            reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.82),
            value: intensity
        )
    }
}

private struct OnboardingBodyAdjustmentSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var settings: AnatomyMorphSettings

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Adjust your goal")
                            .font(.title2.weight(.bold))
                        Text("These controls change the illustration, not your calorie target.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Reset") { settings = .neutral }
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(ReconTheme.accentBright)
                }
                .padding(.horizontal, 24)
                .padding(.top, 24)
                .padding(.bottom, 14)

                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        adjustmentSection("TORSO")
                        OnboardingMorphSlider(title: "Leaner torso", value: $settings.leanerTorso, range: 0...1)
                        OnboardingMorphSlider(title: "Whole upper body", value: $settings.upperBodyDevelopment)
                        OnboardingMorphSlider(title: "Shoulders", value: $settings.shoulderDevelopment)
                        OnboardingMorphSlider(title: "Chest", value: $settings.chestDevelopment)
                        OnboardingMorphSlider(title: "Back", value: $settings.backDevelopment)
                        OnboardingMorphSlider(title: "Arms", value: $settings.armDevelopment)

                        adjustmentSection("LOWER BODY")
                            .padding(.top, 8)
                        OnboardingMorphSlider(title: "Whole lower body", value: $settings.lowerBodyDevelopment)
                        OnboardingMorphSlider(title: "Glutes and hips", value: $settings.gluteDevelopment)
                        OnboardingMorphSlider(title: "Thighs", value: $settings.thighDevelopment)
                        OnboardingMorphSlider(title: "Calves", value: $settings.calfDevelopment)
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 18)
                }
                .scrollIndicators(.hidden)

                ReconPrimaryButton(title: "Done", systemImage: "checkmark") { dismiss() }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .background(ReconTheme.canvas)
            }
            .reconScreenBackground()
            .toolbar(.hidden, for: .navigationBar)
        }
        .preferredColorScheme(.dark)
    }

    private func adjustmentSection(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.bold))
            .foregroundStyle(ReconTheme.accentBright)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct OnboardingMusclePrioritySheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var priorities: [MuscleRegion: AnatomyPriority]

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Choose your focus")
                        .font(.title2.weight(.bold))
                    Text("Tap each area to cycle from maintain to priority. Recon keeps the plan balanced.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(MuscleRegion.allCases) { region in
                        OnboardingMusclePriorityTile(
                            region: region,
                            priority: priorities[region] ?? .maintain
                        ) {
                            cycle(region)
                        }
                    }
                }

                HStack(spacing: 16) {
                    priorityKey("Maintain", color: .secondary)
                    priorityKey("Priority", color: ReconTheme.accentBright.opacity(0.65))
                    priorityKey("High", color: ReconTheme.accentBright)
                }

                Spacer(minLength: 0)

                ReconPrimaryButton(title: "Done", systemImage: "checkmark") {
                    dismiss()
                }
            }
            .padding(24)
            .reconScreenBackground()
            .toolbar(.hidden, for: .navigationBar)
        }
        .preferredColorScheme(.dark)
    }

    private func cycle(_ region: MuscleRegion) {
        switch priorities[region] ?? .maintain {
        case .maintain:
            priorities[region] = .prioritize
        case .prioritize:
            priorities[region] = .highPriority
        case .highPriority:
            priorities[region] = .maintain
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func priorityKey(_ title: String, color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(title)
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
        }
    }
}

private struct OnboardingMusclePriorityTile: View {
    var region: MuscleRegion
    var priority: AnatomyPriority
    var action: () -> Void

    private var tint: Color {
        switch priority {
        case .maintain: .secondary
        case .prioritize: ReconTheme.accentBright.opacity(0.7)
        case .highPriority: ReconTheme.accentBright
        }
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 7) {
                Circle()
                    .fill(tint)
                    .frame(width: priority == .highPriority ? 11 : 8, height: priority == .highPriority ? 11 : 8)
                Text(region.title)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(ReconTheme.warmWhite)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                Text(priority == .highPriority ? "High" : priority.title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
            .frame(maxWidth: .infinity, minHeight: 72)
            .overlay(alignment: .bottom) {
                Rectangle().fill(tint.opacity(0.75)).frame(height: priority == .maintain ? 1 : 2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(region.title), \(priority.title)")
        .accessibilityHint("Tap to change priority")
    }
}

private struct OnboardingChoiceRow: View {
    var title: String
    var detail: String
    var systemImage: String
    var isSelected: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: systemImage)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(isSelected ? ReconTheme.accentBright : .secondary)
                    .frame(width: 34, height: 38)

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(ReconTheme.warmWhite)
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }

                Spacer(minLength: 8)

                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected ? ReconTheme.accentBright : Color.white.opacity(0.08))
                    .frame(width: 32, height: 32)
                    .overlay {
                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(.caption.weight(.black))
                                .foregroundStyle(ReconTheme.canvas)
                        }
                    }
            }
            .padding(.vertical, 16)
            .padding(.horizontal, 18)
            .frame(minHeight: 76)
            .background(ReconTheme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(isSelected ? ReconTheme.accentBright : Color.white.opacity(0.12), lineWidth: isSelected ? 2 : 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

private struct OnboardingWeekdayList: View {
    @Binding var selection: Set<Int>
    var requiredCount: Int
    var onSelection: () -> Void

    private let weekdays: [(Int, String)] = [
        (2, "Monday"),
        (3, "Tuesday"),
        (4, "Wednesday"),
        (5, "Thursday"),
        (6, "Friday"),
        (7, "Saturday"),
        (1, "Sunday")
    ]

    var body: some View {
        VStack(spacing: 10) {
            ForEach(weekdays, id: \.0) { weekday, title in
                let isSelected = selection.contains(weekday)
                Button {
                    if isSelected {
                        selection.remove(weekday)
                    } else if selection.count < requiredCount {
                        selection.insert(weekday)
                    }
                    onSelection()
                } label: {
                    HStack(spacing: 14) {
                        Text(title)
                            .font(.headline.weight(.bold))
                            .foregroundStyle(isSelected ? ReconTheme.warmWhite : Color.secondary)
                        Spacer()
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(isSelected ? ReconTheme.accentBright : Color.white.opacity(0.08))
                            .frame(width: 34, height: 34)
                            .overlay {
                                if isSelected {
                                    Image(systemName: "checkmark")
                                        .font(.subheadline.weight(.black))
                                        .foregroundStyle(ReconTheme.canvas)
                                }
                            }
                    }
                    .padding(.horizontal, 18)
                    .frame(minHeight: 62)
                    .background(ReconTheme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(isSelected ? ReconTheme.accentBright : ReconTheme.stroke, lineWidth: isSelected ? 2 : 1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(title)
                .accessibilityValue(isSelected ? "Selected" : "Not selected")
            }
        }
    }
}

private struct OnboardingToggleRow: View {
    var title: String
    var detail: String?
    var systemImage: String
    @Binding var isOn: Bool

    init(title: String, detail: String? = nil, systemImage: String, isOn: Binding<Bool>) {
        self.title = title
        self.detail = detail
        self.systemImage = systemImage
        _isOn = isOn
    }

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: 14) {
                Image(systemName: systemImage)
                    .font(.body.weight(.bold))
                    .foregroundStyle(isOn ? ReconTheme.accentBright : .secondary)
                    .frame(width: 34)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(ReconTheme.warmWhite)
                    if let detail {
                        Text(detail)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .tint(ReconTheme.accentBright)
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) { Divider().overlay(Color.white.opacity(0.1)) }
    }
}

private struct OnboardingSelectionTile: View {
    var title: String
    var systemImage: String
    var isSelected: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 9) {
                Image(systemName: systemImage)
                    .font(.system(size: 25, weight: .bold))
                    .symbolRenderingMode(.hierarchical)
                    .frame(width: 46, height: 42)
                    .background(
                        isSelected ? ReconTheme.accent : Color.white.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )

                Text(title)
                    .font(.subheadline.weight(.bold))
                    .lineLimit(1)
            }
            .foregroundStyle(isSelected ? ReconTheme.warmWhite : Color.secondary)
            .frame(maxWidth: .infinity, minHeight: 88)
            .background(
                isSelected ? ReconTheme.accent.opacity(0.17) : Color.clear,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(
                        isSelected ? ReconTheme.accentBright.opacity(0.9) : Color.white.opacity(0.10),
                        lineWidth: isSelected ? 1.5 : 1
                    )
            }
            .overlay(alignment: .topTrailing) {
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.body.weight(.bold))
                        .foregroundStyle(ReconTheme.accentBright)
                        .padding(10)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .animation(.snappy(duration: 0.2), value: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct PreferredSportPicker: View {
    @Environment(\.dismiss) private var dismiss

    @State private var draftSelection: Set<PreferredSport>
    private var onApply: (Set<PreferredSport>) -> Void

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    init(selection: Set<PreferredSport>, onApply: @escaping (Set<PreferredSport>) -> Void) {
        _draftSelection = State(initialValue: selection)
        self.onApply = onApply
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                Text("Pick your sports")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(ReconTheme.warmWhite)

                Spacer(minLength: 0)

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 36, height: 36)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            .padding(.horizontal, 22)
            .padding(.top, 34)
            .padding(.bottom, 24)

                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(PreferredSport.allCases) { sport in
                        Button {
                            toggle(sport)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: sport.systemImage)
                                    .font(.body.weight(.bold))
                                    .frame(width: 24)

                                Text(sport.title)
                                    .font(.subheadline.weight(.bold))
                                    .lineLimit(1)

                                Spacer(minLength: 0)

                                if draftSelection.contains(sport) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(ReconTheme.accentBright)
                                }
                            }
                            .foregroundStyle(draftSelection.contains(sport) ? ReconTheme.warmWhite : Color.secondary)
                            .padding(.horizontal, 12)
                            .frame(maxWidth: .infinity, minHeight: 56)
                            .background(
                                draftSelection.contains(sport) ? ReconTheme.accent.opacity(0.17) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(
                                        draftSelection.contains(sport) ? ReconTheme.accentBright : Color.white.opacity(0.12),
                                        lineWidth: draftSelection.contains(sport) ? 1.5 : 1
                                    )
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(draftSelection.contains(sport) ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 22)

                Spacer(minLength: 28)

                VStack(spacing: 0) {
                    Button {
                        onApply(draftSelection)
                        dismiss()
                    } label: {
                        Text("Done")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 54)
                            .background(ReconTheme.accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 22)
                .padding(.top, 20)
                .padding(.bottom, 20)
                .background(ReconTheme.canvas)
                .overlay(alignment: .top) {
                    Divider().overlay(Color.white.opacity(0.08))
                }
        }
        .reconScreenBackground()
        .presentationDetents([.fraction(0.76)])
        .presentationDragIndicator(.visible)
        .presentationBackground(ReconTheme.canvas)
    }

    private func toggle(_ sport: PreferredSport) {
        if draftSelection.contains(sport) {
            draftSelection.remove(sport)
        } else {
            draftSelection.insert(sport)
        }
    }
}

private struct OnboardingNumberField: View {
    var label: String
    @Binding var value: Double
    var suffix: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.headline.weight(.semibold))
            Spacer()
            TextField(label, value: $value, format: .number.precision(.fractionLength(1)))
                .keyboardType(.decimalPad)
                .font(.title3.weight(.bold))
                .multilineTextAlignment(.trailing)
                .frame(width: 96)
            Text(suffix)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Divider().overlay(Color.white.opacity(0.14)) }
    }
}

private struct AgeWheelPicker: View {
    @Binding var age: Int

    var body: some View {
        VStack(alignment: .center, spacing: 8) {
            HStack {
                Text("Age")
                    .font(.headline.weight(.semibold))
                Spacer()
                Text("\(age) years")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(ReconTheme.accentBright)
            }

            Picker("Age", selection: $age) {
                ForEach(18...90, id: \.self) { value in
                    Text("\(value)")
                        .font(.title2.weight(.bold))
                        .tag(value)
                }
            }
            .pickerStyle(.wheel)
            .frame(maxWidth: .infinity)
            .frame(height: 156)
            .clipped()
            .accessibilityValue("\(age) years old")
        }
        .padding(.vertical, 4)
        .overlay(alignment: .bottom) { Divider().overlay(Color.white.opacity(0.1)) }
    }
}

private struct OnboardingMeasurementSystemPicker: View {
    @Binding var selection: OnboardingMeasurementSystem

    var body: some View {
        GeometryReader { proxy in
            let segmentWidth = proxy.size.width / 2

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.08))

                Capsule()
                    .fill(ReconTheme.accent)
                    .frame(width: segmentWidth - 4, height: 32)
                    .offset(x: selection == .us ? 2 : segmentWidth + 2)
                    .animation(.snappy, value: selection)

                HStack(spacing: 0) {
                    ForEach(OnboardingMeasurementSystem.allCases) { system in
                        Button {
                            selection = system
                        } label: {
                            Text(system.title)
                                .font(.footnote.weight(.bold))
                                .foregroundStyle(selection == system ? ReconTheme.warmWhite : .secondary)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selection == system ? .isSelected : [])
                    }
                }
            }
        }
        .frame(width: 176, height: 36)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Measurement system")
    }
}

private struct OnboardingMeasurementSection<Content: View>: View {
    var title: String
    var value: String
    @ViewBuilder var content: Content

    init(title: String, value: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.value = value
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.headline.weight(.semibold))
                Spacer()
                Text(value)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(ReconTheme.accentBright)
            }

            content
                .frame(maxWidth: .infinity)
                .frame(height: 118)
                .clipped()
        }
        .overlay(alignment: .bottom) { Divider().overlay(Color.white.opacity(0.1)) }
    }
}

private struct TargetWeightControl: View {
    @Binding var value: Double
    var bounds: TargetWeightBounds
    var goal: GoalType
    var measurementSystem: OnboardingMeasurementSystem
    var onEditingChanged: (Bool) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Target weight")
                    .font(.headline.weight(.semibold))
                Spacer()
                Text(measurementSystem.displayedWeight(pounds: value).formatted(.number.precision(.fractionLength(0...1))))
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(ReconTheme.warmWhite)
                Text(measurementSystem.weightUnit)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.secondary)
            }

            if bounds.isFeasible {
                Slider(
                    value: $value,
                    in: bounds.range,
                    step: measurementSystem.sliderStepPounds,
                    onEditingChanged: onEditingChanged
                )
                    .tint(ReconTheme.accentBright)

                HStack {
                    Text(measurementSystem.displayedWeight(pounds: bounds.minimumPounds).formatted(.number.precision(.fractionLength(0...1))))
                    Spacer()
                    Text(measurementSystem.displayedWeight(pounds: bounds.maximumPounds).formatted(.number.precision(.fractionLength(0...1))))
                }
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)

                Text(rangeExplanation)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Label("Recon can’t create a safe \(goal.title.lowercased()) target from these body details.", systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.orange)
            }
        }
        .onAppear {
            value = bounds.clamped(value)
        }
        .onChange(of: bounds) { _, newBounds in
            value = newBounds.clamped(value)
        }
    }

    private var rangeExplanation: String {
        switch goal {
        case .cut:
            "Available range: \(healthyRange). Recon keeps extreme targets out of the slider."
        case .bulk:
            if bounds.requiresBodyCompositionReview {
                "This target needs a closer progress review as your plan develops."
            } else {
                "Available up to \(measurementSystem.formattedWeight(pounds: bounds.maximumPounds)); your plan intensity sets the pace."
            }
        }
    }

    private var healthyRange: String {
        let minimum = measurementSystem.displayedWeight(pounds: bounds.healthyMinimumPounds)
            .formatted(.number.precision(.fractionLength(0...1)))
        let maximum = measurementSystem.displayedWeight(pounds: bounds.healthyMaximumPounds)
            .formatted(.number.precision(.fractionLength(0...1)))
        return "\(minimum)–\(maximum) \(measurementSystem.weightUnit)"
    }
}

private struct OnboardingStepperRow<Controls: View>: View {
    var label: String
    var value: String
    @ViewBuilder var controls: Controls

    init(label: String, value: String, @ViewBuilder controls: () -> Controls) {
        self.label = label
        self.value = value
        self.controls = controls()
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(ReconTheme.warmWhite)
            }
            Spacer()
            controls
                .tint(ReconTheme.accentBright)
        }
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) { Divider().overlay(Color.white.opacity(0.1)) }
    }
}

private struct OnboardingSegmentedControl<Option: Hashable>: View {
    var options: [Option]
    @Binding var selection: Option?
    var title: (Option) -> String

    var body: some View {
        HStack(spacing: 8) {
            ForEach(options, id: \.self) { option in
                Button {
                    selection = option
                } label: {
                    Text(title(option))
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(selection == option ? ReconTheme.warmWhite : .secondary)
                        .frame(maxWidth: .infinity, minHeight: 58)
                        .background(selection == option ? ReconTheme.accent : Color.clear)
                        .overlay {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(selection == option ? ReconTheme.accentBright : Color.white.opacity(0.14), lineWidth: 1)
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct BaselineSummaryRow: View {
    var label: String
    var value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label.uppercased())
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(ReconTheme.warmWhite)
        }
    }
}

private struct PlanRevealMetric: View {
    var label: String
    var value: String

    var body: some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.headline.monospacedDigit().weight(.bold))
                .foregroundStyle(ReconTheme.warmWhite)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(label)
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

private struct PlanRevealRow: View {
    var label: String
    var value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(value)
                .fontWeight(.semibold)
                .foregroundStyle(ReconTheme.warmWhite)
                .multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) {
            Divider().overlay(Color.white.opacity(0.1))
        }
    }
}

private struct OnboardingPlanActionLabel: View {
    var title: String
    var detail: String
    var systemImage: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.body.weight(.bold))
                .foregroundStyle(ReconTheme.accentBright)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(ReconTheme.warmWhite)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
            }

            Spacer(minLength: 8)

            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) {
            Divider().overlay(Color.white.opacity(0.1))
        }
    }
}

private struct ReconPrimaryButton: View {
    var title: String
    var systemImage: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(title)
                Image(systemName: systemImage)
            }
            .font(.headline.weight(.bold))
            .foregroundStyle(ReconTheme.canvas)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(ReconTheme.warmWhite, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

private struct ReconCompanionArtwork: View {
    var body: some View {
        Group {
            if let url = Bundle.main.url(forResource: "recon-companion", withExtension: "png"),
               let image = UIImage(contentsOfFile: url.path) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: "scope")
                    .font(.system(size: 100, weight: .bold))
                    .foregroundStyle(ReconTheme.accentBright)
            }
        }
        .accessibilityLabel("Recon training companion")
    }
}

struct WeekdayPicker: View {
    @Binding var selection: Set<Int>

    private let days = [
        (1, "S", "Sunday"),
        (2, "M", "Monday"),
        (3, "T", "Tuesday"),
        (4, "W", "Wednesday"),
        (5, "T", "Thursday"),
        (6, "F", "Friday"),
        (7, "S", "Saturday")
    ]

    var body: some View {
        HStack(spacing: 7) {
            ForEach(days, id: \.0) { day in
                Button {
                    if selection.contains(day.0) {
                        selection.remove(day.0)
                    } else {
                        selection.insert(day.0)
                    }
                } label: {
                    Text(day.1)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(selection.contains(day.0) ? .white : .secondary)
                        .frame(maxWidth: .infinity)
                        .aspectRatio(1, contentMode: .fit)
                        .background(selection.contains(day.0) ? ReconTheme.accent : Color.clear, in: Circle())
                        .overlay {
                            Circle()
                                .stroke(selection.contains(day.0) ? ReconTheme.accentBright : Color.white.opacity(0.16), lineWidth: 1)
                        }
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(day.2)
                .accessibilityValue(selection.contains(day.0) ? "Selected" : "Not selected")
            }
        }
    }
}

private enum LiftingOnboardingStyle {
    static let canvas = ReconTheme.canvas
    static let surface = Color(red: 0.15, green: 0.175, blue: 0.215)
    static let pill = Color(red: 0.22, green: 0.25, blue: 0.30)
    static let progressTrack = Color(red: 0.25, green: 0.29, blue: 0.35)
    static let accent = ReconTheme.accentBright
    static let primaryText = Color(red: 0.91, green: 0.93, blue: 0.97)
    static let secondaryText = Color(red: 0.80, green: 0.82, blue: 0.86)
    static let tertiaryText = Color(red: 0.49, green: 0.56, blue: 0.66)
    static let cardStroke = Color(red: 0.31, green: 0.35, blue: 0.42)
    static let titleFont = Font.system(size: 24, weight: .bold)
}

private enum LiftingOnboardingStep: Int, CaseIterable, Codable {
    case dateOfBirth
    case goal
    case recommendation
    case lastLifted
    case gender
    case trainingHistory
    case units
    case height
    case weight
    case target
    case frequency
    case availability
    case muscleFocus
    case health
    case startDate
    case length
    case summary
    // Appended to preserve raw values stored by existing onboarding drafts.
    case equipment
    case sessionLength
    case activityLevel

    static let journey: [Self] = [
        .dateOfBirth,
        .goal,
        .units,
        .height,
        .weight,
        .target,
        .lastLifted,
        .gender,
        .trainingHistory,
        .equipment,
        .frequency,
        .availability,
        .recommendation,
        .summary
    ]

    var progress: Double {
        guard Self.journey.count > 1,
              let index = Self.journey.firstIndex(of: self) else { return 0 }
        return Double(index) / Double(Self.journey.count - 1)
    }
}

enum LiftingRecency: String, CaseIterable, Identifiable, Codable {
    case currentlyLifting
    case lessThanOneMonth
    case oneToThreeMonths
    case threeMonthsOrLonger
    case neverLifted

    var id: String { rawValue }

    var title: String {
        switch self {
        case .neverLifted: "I've never lifted consistently"
        case .currentlyLifting: "I'm currently lifting"
        case .lessThanOneMonth: "Less than 1 month ago"
        case .oneToThreeMonths: "1–3 months ago"
        case .threeMonthsOrLonger: "3 months or longer"
        }
    }
}

private enum ConsistentLiftingHistory: String, Codable {
    case notConsistent
    case lessThanOneYear
    case oneToThreeYears
    case threePlusYears

    var exerciseHabitFallback: ExerciseHabit {
        switch self {
        case .notConsistent: .rarely
        case .lessThanOneYear: .monthly
        case .oneToThreeYears, .threePlusYears: .weekly
        }
    }
}

enum OnboardingPlanRecommendationRules {
    static let cardCount = 3

    static func inferredActivityLevel(trainingDays: Int, sessionMinutes: Int, recentAverageSteps: Int?) -> ActivityLevel {
        // Unknown occupation is never treated as a highly active job. Refine the
        // initial estimate from observed movement when Health data is available.
        let weeklyMinutes = max(trainingDays, 0) * max(sessionMinutes, 0)
        if let steps = recentAverageSteps {
            if steps >= 10_000 { return .active }
            if steps >= 7_000 || weeklyMinutes >= 180 { return .moderate }
            return steps >= 3_000 || weeklyMinutes > 0 ? .light : .sedentary
        }
        return weeklyMinutes >= 180 ? .moderate : .light
    }

    /// Suggested training time is independent of a weight-change deadline.
    static func suggestedSessionMinutes(
        experience: TrainingExperience,
        equipment: Set<EquipmentAccess>,
        trainingDays: Int?,
        preset: TrainingProgramID? = nil
    ) -> Int {
        if preset == .express30 { return 30 }
        if experience == .beginner { return 45 }
        if preset == .highVolumeHypertrophy { return 75 }
        if let preset, [.powerbuilding, .benchBuilder, .squatBuilder, .deadliftBuilder].contains(preset) { return 60 }
        if !equipment.contains(.fullGym) || (trainingDays ?? 3) >= 4 { return 45 }
        return 60
    }

    static func startingExperience(lastLifted: LiftingRecency?, liftingHabit: ExerciseHabit?) -> TrainingExperience {
        if lastLifted == .neverLifted { return .beginner }
        switch liftingHabit {
        case .weekly, .monthly: return .intermediate
        case .rarely, .restarting, nil: return .beginner
        }
    }

    static func recommendations(
        intent: LiftingGoalIntent?,
        lastLifted: LiftingRecency?,
        experience: TrainingExperience,
        liftingHabit: ExerciseHabit?,
        weight: Double = 0,
        targetWeight: Double = 0,
        equipment: Set<EquipmentAccess> = [.fullGym],
        sessionMinutes: Int = 60,
        trainingDays: Int? = nil
    ) -> [TrainingProgramID] {
        let eligible = TrainingProgramID.allCases.filter { preset in
            if !equipment.contains(.fullGym), [.machineConfidence, .squatBuilder, .benchBuilder, .deadliftBuilder, .powerbuilding].contains(preset) { return false }
            if !equipment.contains(.fullGym), !equipment.contains(.dumbbells), preset == .dumbbellOnly { return false }
            if experience == .beginner || sessionMinutes < 60 || (trainingDays ?? 4) < 4 {
                if preset == .highVolumeHypertrophy { return false }
            }
            return true
        }
        let candidates: [(preset: TrainingProgramID, score: Int)] = eligible.map { preset in
            let fit = score(
                preset: preset,
                goalFitScore: goalFitScore(for: preset, intent: intent),
                baselineFitScore: baselineFitScore(for: preset),
                bodyGoalAdjustment: bodyGoalAdjustment(for: preset, intent: intent, weight: weight, targetWeight: targetWeight),
                lastLifted: lastLifted, experience: experience, liftingHabit: liftingHabit
            )
            var constraintFit = 0
            if sessionMinutes <= 30, preset == .express30 { constraintFit += 24 }
            if equipment == [.dumbbells], preset == .dumbbellOnly { constraintFit += 24 }
            if !equipment.contains(.fullGym), preset == .homeStrength { constraintFit += 18 }
            if trainingDays == 2, preset == .weekendStrength { constraintFit += 12 }
            return (preset: preset, score: fit + constraintFit)
        }
        let ranked = candidates.sorted { lhs, rhs in
            lhs.score == rhs.score ? lhs.preset.rawValue < rhs.preset.rawValue : lhs.score > rhs.score
        }
        return Array(ranked.prefix(cardCount).map(\.preset))
    }

    static func goalFitScore(for preset: TrainingProgramID, intent: LiftingGoalIntent?) -> Int {
        switch intent {
        case .cut:
            return switch preset {
            case .leanStrength: 100
            case .bodyRecomp: 90
            case .strengthBase: 72
            case .consistency: 70
            case .express30: 62
            default: 0
            }
        case .bulk:
            return switch preset {
            case .controlledBuild: 100
            case .hypertrophyBuilder: 92
            case .highVolumeHypertrophy: 86
            case .powerbuilding: 80
            case .bodyRecomp: 74
            default: 0
            }
        case .buildMuscle:
            return switch preset {
            case .hypertrophyBuilder: 100
            case .highVolumeHypertrophy: 88
            case .controlledBuild: 84
            case .powerbuilding: 75
            case .bodyRecomp: 78
            case .lowerBodyGlutes, .upperBodyBuilder, .backWidth, .chestShouldersArms: 70
            default: 0
            }
        case .liftHeavier:
            return switch preset {
            case .strengthBase: 100
            case .powerbuilding: 92
            case .squatBuilder, .benchBuilder, .deadliftBuilder: 84
            case .pullUpProject: 76
            case .athleticStrengthPower: 74
            default: 0
            }
        case .returnToGym:
            return switch preset {
            case .returnToLifting: 100
            case .consistency: 90
            case .foundations: 80
            case .express30: 75
            case .machineConfidence: 70
            default: 0
            }
        case .generalStrength:
            return switch preset {
            case .strengthBase: 100
            case .consistency: 90
            case .bodyRecomp: 85
            case .strongForLife: 80
            case .weekendStrength: 75
            default: 0
            }
        case nil:
            return switch preset {
            case .strengthBase: 80
            case .hypertrophyBuilder: 75
            case .consistency: 70
            default: 0
            }
        }
    }

    static func baselineFitScore(for preset: TrainingProgramID) -> Int {
        switch preset {
        case .consistency: 58
        case .express30: 45
        case .foundations: 42
        case .machineConfidence: 40
        case .returnToLifting: 38
        case .strongForLife: 35
        default: 0
        }
    }

    static func bodyGoalAdjustment(for preset: TrainingProgramID, intent: LiftingGoalIntent?, weight: Double, targetWeight: Double) -> Int {
        guard weight > 0, intent?.usesExplicitWeightTarget == true else { return 0 }
        let changeFraction = abs(targetWeight - weight) / weight

        switch intent {
        case .cut:
            if changeFraction < 0.04, preset == .bodyRecomp { return 8 }
            if changeFraction >= 0.08, preset == .leanStrength { return 6 }
        case .bulk:
            if changeFraction < 0.04, preset == .bodyRecomp { return 6 }
            if changeFraction >= 0.08, preset == .controlledBuild { return 6 }
        case .buildMuscle, .liftHeavier, .returnToGym, .generalStrength, nil:
            break
        }
        return 0
    }

    private static let goalWeight = 0.55
    private static let experienceWeight = 0.04
    private static let reentryWeight = 0.14
    private static let noviceSupportWeight = 0.06
    private static let habitWeight = 0.21

    static func score(
        preset: TrainingProgramID,
        goalFitScore: Int,
        baselineFitScore: Int,
        bodyGoalAdjustment: Int,
        lastLifted: LiftingRecency?,
        experience: TrainingExperience,
        liftingHabit: ExerciseHabit?
    ) -> Int {
        let user = OnboardingRecommendationVector(
            experience: experience.recommendationValue,
            reentryNeed: reentryNeed(lastLifted: lastLifted, liftingHabit: liftingHabit),
            noviceSupportNeed: noviceSupportNeed(lastLifted: lastLifted, liftingHabit: liftingHabit),
            habitStability: liftingHabit.stability
        )
        let plan = preset.recommendationProfile
        let explicitGoalAffinity = min(max(Double(goalFitScore) / 100.0, 0.0), 1.0)
        let goalAffinity = max(explicitGoalAffinity, plan.crossGoalAffinity)
        let similarity = goalAffinity * goalWeight
            + closeness(user.experience, plan.idealExperience) * experienceWeight
            + closeness(user.reentryNeed, plan.reentryOrientation) * reentryWeight
            + closeness(user.noviceSupportNeed, plan.noviceSupport) * noviceSupportWeight
            + closeness(user.habitStability, plan.idealHabitStability) * habitWeight
        let prior = Double(baselineFitScore) * 0.08

        return Int((similarity * 100.0 + prior + Double(bodyGoalAdjustment)).rounded())
    }

    private static func closeness(_ userValue: Double, _ planValue: Double) -> Double {
        1.0 - min(abs(userValue - planValue), 1.0)
    }

    private static func reentryNeed(lastLifted: LiftingRecency?, liftingHabit: ExerciseHabit?) -> Double {
        // Recent attendance does not imply a stable routine. Someone can have
        // lifted last week while still rebuilding their training habit.
        guard lastLifted != .neverLifted else { return 0 }
        let habitNeed: Double = switch liftingHabit {
        case .restarting: 0.85
        case .rarely: 0.45
        default: 0
        }
        return max(lastLifted.reentryNeed, habitNeed)
    }

    private static func noviceSupportNeed(
        lastLifted: LiftingRecency?,
        liftingHabit: ExerciseHabit?
    ) -> Double {
        if lastLifted == .neverLifted { return 1.0 }
        return switch liftingHabit {
        case .weekly: 0.10
        case .monthly: 0.35
        case .rarely: 0.65
        case .restarting: 0.35
        case nil: 0.40
        }
    }
}

struct OnboardingRecommendationVector {
    var experience: Double
    var reentryNeed: Double
    var noviceSupportNeed: Double
    var habitStability: Double
}

struct PlanRecommendationProfile {
    var idealExperience: Double
    var reentryOrientation: Double
    var noviceSupport: Double
    var idealHabitStability: Double
    var crossGoalAffinity: Double
}

private extension TrainingExperience {
    var recommendationValue: Double {
        switch self {
        case .beginner: 0.0
        case .intermediate: 0.5
        case .advanced: 1.0
        }
    }
}

private extension Optional where Wrapped == LiftingRecency {
    var reentryNeed: Double {
        switch self {
        case .currentlyLifting, nil: 0.0
        case .lessThanOneMonth: 0.20
        case .oneToThreeMonths: 0.65
        case .threeMonthsOrLonger: 1.0
        case .neverLifted: 0.0
        }
    }
}

private extension Optional where Wrapped == ExerciseHabit {
    var stability: Double {
        switch self {
        case .weekly: 1.0
        case .monthly: 0.65
        case .rarely: 0.25
        case .restarting: 0.0
        case nil: 0.50
        }
    }
}

extension TrainingProgramID {
    var recommendationProfile: PlanRecommendationProfile {
        switch self {
        case .foundations, .machineConfidence:
            PlanRecommendationProfile(
                idealExperience: 0.0,
                reentryOrientation: 0.25,
                noviceSupport: 1.0,
                idealHabitStability: 0.15,
                crossGoalAffinity: 0.65
            )
        case .returnToLifting:
            PlanRecommendationProfile(
                idealExperience: 0.5,
                reentryOrientation: 1.0,
                noviceSupport: 0.2,
                idealHabitStability: 0.2,
                crossGoalAffinity: 0.75
            )
        case .consistency:
            PlanRecommendationProfile(
                idealExperience: 0.5,
                reentryOrientation: 0.45,
                noviceSupport: 0.5,
                idealHabitStability: 0.4,
                crossGoalAffinity: 0.75
            )
        case .express30, .weekendStrength, .dumbbellOnly,
             .homeStrength, .travelStrength, .strongForLife:
            PlanRecommendationProfile(
                idealExperience: 0.5,
                reentryOrientation: 0.45,
                noviceSupport: 0.5,
                idealHabitStability: 0.25,
                crossGoalAffinity: 0.40
            )
        case .powerbuilding, .highVolumeHypertrophy, .squatBuilder, .benchBuilder,
             .deadliftBuilder, .pullUpProject, .athleticStrengthPower:
            PlanRecommendationProfile(
                idealExperience: 1.0,
                reentryOrientation: 0.10,
                noviceSupport: 0.0,
                idealHabitStability: 1.0,
                crossGoalAffinity: 0.05
            )
        case .leanStrength, .controlledBuild, .hypertrophyBuilder, .strengthBase,
             .bodyRecomp, .lowerBodyGlutes, .upperBodyBuilder, .backWidth,
             .chestShouldersArms:
            PlanRecommendationProfile(
                idealExperience: 0.5,
                reentryOrientation: 0.10,
                noviceSupport: 0.15,
                idealHabitStability: recommendationHabitDemand,
                crossGoalAffinity: 0.10
            )
        }
    }

    private var recommendationHabitDemand: Double {
        switch self {
        case .bodyRecomp: 0.35
        case .leanStrength: 0.50
        case .hypertrophyBuilder: 0.60
        case .controlledBuild: 0.75
        case .strengthBase: 0.70
        case .lowerBodyGlutes, .upperBodyBuilder, .backWidth, .chestShouldersArms: 0.85
        default: 0.50
        }
    }
}

enum OnboardingPlanLengthRules {
    /// A product review cadence, not a prediction of how fast muscle grows.
    static func trainingOptions(preset: TrainingProgramID, trainingDays: Int) -> [Int] {
        let base: [Int]
        switch preset {
        case .foundations: base = [6, 8, 10]
        case .returnToLifting, .express30: base = [4, 6, 8]
        case .squatBuilder, .benchBuilder, .deadliftBuilder, .pullUpProject,
             .consistency, .weekendStrength, .dumbbellOnly, .homeStrength,
             .machineConfidence, .travelStrength, .strongForLife: base = [6, 8, 12]
        default: base = [8, 12, 16]
        }
        var options = Set(base.map { adjustedWeeks($0, trainingDays: trainingDays) })
        if options.count < 3 {
            let earlier = max(recommendedTrainingWeeks(preset: preset, trainingDays: trainingDays) - 2, 4)
            options.insert(earlier)
        }
        if options.count < 3 { options.insert((options.max() ?? 6) + 2) }
        return options.sorted()
    }

    static func recommendedTrainingWeeks(preset: TrainingProgramID, trainingDays: Int) -> Int {
        let base: Int
        switch preset {
        case .foundations: base = 8
        case .returnToLifting, .express30: base = 6
        case .squatBuilder, .benchBuilder, .deadliftBuilder, .pullUpProject,
             .consistency, .weekendStrength, .dumbbellOnly, .homeStrength,
             .machineConfidence, .travelStrength, .strongForLife: base = 8
        default: base = 12
        }
        return adjustedWeeks(base, trainingDays: trainingDays)
    }

    private static func adjustedWeeks(_ base: Int, trainingDays: Int) -> Int {
        let days = Double(min(max(trainingDays, 2), 5))
        let scale = min(max(sqrt(3 / days), 0.8), 1.25)
        return min(max(Int((Double(base) * scale / 2).rounded()) * 2, 4), 52)
    }

    static func customRange(options: [Int], recommendedLength: Int) -> ClosedRange<Int> {
        let lower = options.min() ?? recommendedLength
        let upper = options.max() ?? recommendedLength
        return min(lower, upper)...max(lower, upper)
    }
}

enum ExerciseHabit: String, CaseIterable, Identifiable, Codable {
    case weekly
    case monthly
    case rarely
    case restarting

    var id: String { rawValue }

    var title: String {
        switch self {
        case .weekly: "3 or more times a week"
        case .monthly: "1–2 times a week"
        case .rarely: "A few times a month or less"
        case .restarting: "I'm not currently lifting"
        }
    }

}

private typealias LiftingPlanPreset = TrainingProgramID

private extension LiftingPlanPreset {

    var trainingArchetype: TrainingProgramArchetype {
        switch self {
        case .foundations: .liftingFoundations
        case .leanStrength: .leanStrength
        case .controlledBuild: .controlledBulk
        case .hypertrophyBuilder: .muscleBuilder
        case .strengthBase: .strengthBuilder
        case .returnToLifting: .returnToLifting
        case .bodyRecomp: .bodyRecomposition
        case .consistency: .consistency
        case .powerbuilding, .squatBuilder, .benchBuilder, .deadliftBuilder,
             .pullUpProject, .athleticStrengthPower:
            .strengthBuilder
        case .highVolumeHypertrophy, .lowerBodyGlutes, .upperBodyBuilder,
             .backWidth, .chestShouldersArms:
            .muscleBuilder
        case .express30, .weekendStrength, .dumbbellOnly, .homeStrength,
             .machineConfidence, .travelStrength, .strongForLife:
            .consistency
        }
    }

    var title: String {
        switch self {
        case .foundations: "Lifting Foundations Plan"
        case .leanStrength: "Lean Strength Plan"
        case .controlledBuild: "Controlled Bulk Plan"
        case .hypertrophyBuilder: "Balanced Muscle Plan"
        case .strengthBase: "Strength Builder Plan"
        case .returnToLifting: "Return To Lifting Plan"
        case .bodyRecomp: "Body Recomposition Plan"
        case .consistency: "Consistency Plan"
        case .powerbuilding: "Powerbuilding Plan"
        case .highVolumeHypertrophy: "High-Volume Hypertrophy Plan"
        case .squatBuilder: "Squat Builder Plan"
        case .benchBuilder: "Bench Builder Plan"
        case .deadliftBuilder: "Deadlift Builder Plan"
        case .pullUpProject: "Pull-Up Project"
        case .express30: "Express 30 Plan"
        case .weekendStrength: "Weekend Strength Plan"
        case .dumbbellOnly: "Dumbbell Only Plan"
        case .homeStrength: "Home Strength Plan"
        case .machineConfidence: "Machine Confidence Plan"
        case .travelStrength: "Travel Strength Plan"
        case .lowerBodyGlutes: "Lower Body & Glutes Plan"
        case .upperBodyBuilder: "Upper Body Builder Plan"
        case .backWidth: "Back & Width Plan"
        case .chestShouldersArms: "Chest, Shoulders & Arms Plan"
        case .athleticStrengthPower: "Athletic Strength & Power Plan"
        case .strongForLife: "Strong for Life Plan"
        }
    }

    var shortDescription: String {
        switch self {
        case .foundations: "Learn the major movement patterns with a conservative starting dose."
        case .leanStrength: "Keep performance high while body weight trends down."
        case .controlledBuild: "Add muscle and scale weight at a measured pace."
        case .hypertrophyBuilder: "Build balanced volume around your priority muscles."
        case .strengthBase: "Progress the main movement patterns with repeatable sessions."
        case .returnToLifting: "Rebuild technique, work capacity, and confidence after time away."
        case .bodyRecomp: "Build strength and muscle while tightening daily habits."
        case .consistency: "A flexible weekly structure designed to make training stick."
        case .powerbuilding: "Build the big lifts without giving up the muscle-building work."
        case .highVolumeHypertrophy: "Use higher weekly volume for experienced, recovery-ready lifters."
        case .squatBuilder: "Practice and progress your squat while keeping the rest of your body moving."
        case .benchBuilder: "Build pressing strength with repeatable bench practice and balanced support work."
        case .deadliftBuilder: "Improve pulling strength with managed fatigue and stronger supporting muscles."
        case .pullUpProject: "Build the back, grip, and control needed for stronger pull-ups."
        case .express30: "Focused sessions for weeks when thirty minutes is what you can protect."
        case .weekendStrength: "Make two longer weekend sessions cover the major movement patterns."
        case .dumbbellOnly: "Train every major pattern with a practical dumbbell-first setup."
        case .homeStrength: "Progress with the equipment and space you reliably have at home."
        case .machineConfidence: "Learn effective machine training with clear, approachable progression."
        case .travelStrength: "Keep strength moving with compact sessions and flexible equipment."
        case .lowerBodyGlutes: "Prioritize glutes and legs while maintaining balanced upper-body work."
        case .upperBodyBuilder: "Add upper-body size and strength with enough lower-body maintenance."
        case .backWidth: "Prioritize lats, upper back, and rear delts for a stronger frame."
        case .chestShouldersArms: "Give pressing and arm work more room without abandoning balance."
        case .athleticStrengthPower: "Pair foundational strength with faster, more explosive intent."
        case .strongForLife: "Build durable full-body strength, capacity, and confidence for the long run."
        }
    }

    var timelineText: String {
        switch self {
        case .foundations: "6–8 weeks"
        case .leanStrength: "8–12 weeks"
        case .controlledBuild: "10–16 weeks"
        case .hypertrophyBuilder: "8–12 weeks"
        case .strengthBase: "8–12 weeks"
        case .returnToLifting: "4–6 weeks"
        case .bodyRecomp: "12+ weeks"
        case .consistency, .express30: "8-week blocks"
        case .powerbuilding: "10–12 weeks"
        case .highVolumeHypertrophy, .pullUpProject, .machineConfidence: "6–10 weeks"
        case .squatBuilder, .benchBuilder, .deadliftBuilder, .homeStrength,
             .backWidth, .chestShouldersArms, .athleticStrengthPower: "8–10 weeks"
        case .weekendStrength, .dumbbellOnly, .lowerBodyGlutes, .upperBodyBuilder: "8–12 weeks"
        case .travelStrength: "2–6 weeks"
        case .strongForLife: "12-week blocks"
        }
    }

    var badgeColor: Color {
        switch self {
        case .foundations: LiftingOnboardingStyle.accent
        case .leanStrength: Color(red: 0.20, green: 0.76, blue: 0.49)
        case .controlledBuild: Color(red: 0.22, green: 0.53, blue: 0.95)
        case .hypertrophyBuilder: Color(red: 0.82, green: 0.26, blue: 0.38)
        case .strengthBase: Color(red: 0.96, green: 0.48, blue: 0.13)
        case .returnToLifting: Color(red: 0.28, green: 0.70, blue: 0.39)
        case .bodyRecomp: Color(red: 0.58, green: 0.34, blue: 0.93)
        case .consistency: LiftingOnboardingStyle.accent
        case .powerbuilding, .squatBuilder, .benchBuilder, .deadliftBuilder, .pullUpProject:
            Color(red: 0.93, green: 0.34, blue: 0.22)
        case .highVolumeHypertrophy, .lowerBodyGlutes, .upperBodyBuilder, .backWidth, .chestShouldersArms:
            Color(red: 0.72, green: 0.30, blue: 0.84)
        case .express30, .weekendStrength, .dumbbellOnly, .homeStrength, .machineConfidence, .travelStrength:
            Color(red: 0.20, green: 0.66, blue: 0.72)
        case .athleticStrengthPower:
            Color(red: 0.96, green: 0.56, blue: 0.13)
        case .strongForLife:
            Color(red: 0.30, green: 0.72, blue: 0.42)
        }
    }
}

private enum LiftingPlanPhotoTheme {
    case foundation
    case lean
    case mass
    case strength
    case lowerBody
    case pull
    case equipment
    case upperBody
    case athletic
}

private enum LiftingPlanPhotoCatalog {
    private static let malePhotos = [
        "plan_foundations", "plan_leanStrength", "plan_hypertrophyBuilder",
        "plan_strengthBase", "plan_returnToLifting", "plan_benchBuilder",
        "plan_deadliftBuilder", "plan_pullUpProject", "plan_express30",
        "plan_weekendStrength", "plan_dumbbellOnly", "plan_homeStrength",
        "plan_machineConfidence", "plan_travelStrength", "plan_lowerBodyGlutes",
        "plan_upperBodyBuilder", "plan_backWidth"
    ]

    private static let femalePhotos = [
        "plan_bodyRecomp", "plan_consistency",
        "plan_powerbuilding", "plan_highVolumeHypertrophy", "plan_squatBuilder",
        "plan_chestShouldersArms", "plan_athleticStrengthPower", "plan_strongForLife"
    ]

    static func photoStems(
        for presets: [LiftingPlanPreset],
        sex: BiologicalSex?,
        seed: Int
    ) -> [String] {
        var used: Set<String> = []

        return presets.enumerated().map { index, preset in
            let candidates = candidates(for: preset, sex: sex, seed: seed + index)
            let start = (seed + index) % max(candidates.count, 1)
            let ordered = candidates.indices.map { candidates[(start + $0) % candidates.count] }
            let fallback = genderPool(for: sex, seed: seed + index)
            let choice = ordered.first(where: { !used.contains($0) })
                ?? fallback.first(where: { !used.contains($0) })
                ?? candidates.first
                ?? "plan_foundations"
            used.insert(choice)
            return choice
        }
    }

    static func photoStem(
        for preset: LiftingPlanPreset,
        sex: BiologicalSex?,
        seed: Int
    ) -> String {
        let options = candidates(for: preset, sex: sex, seed: seed)
        return options[seed % max(options.count, 1)]
    }

    private static func candidates(
        for preset: LiftingPlanPreset,
        sex: BiologicalSex?,
        seed: Int
    ) -> [String] {
        let male = maleCandidates(for: preset.photoTheme)
        let female = femaleCandidates(for: preset.photoTheme)

        switch sex {
        case .male:
            return male
        case .female:
            return female
        case .nonBinary, .preferNotToSay, nil:
            return seed.isMultiple(of: 2) ? female + male : male + female
        }
    }

    private static func genderPool(for sex: BiologicalSex?, seed: Int) -> [String] {
        switch sex {
        case .male:
            malePhotos
        case .female:
            femalePhotos
        case .nonBinary, .preferNotToSay, nil:
            seed.isMultiple(of: 2) ? femalePhotos + malePhotos : malePhotos + femalePhotos
        }
    }

    private static func maleCandidates(for theme: LiftingPlanPhotoTheme) -> [String] {
        switch theme {
        case .foundation:
            ["plan_foundations", "plan_returnToLifting", "plan_strengthBase"]
        case .lean:
            ["plan_machineConfidence", "plan_upperBodyBuilder", "plan_foundations"]
        case .mass:
            ["plan_leanStrength", "plan_hypertrophyBuilder", "plan_weekendStrength", "plan_dumbbellOnly", "plan_travelStrength"]
        case .strength:
            ["plan_foundations", "plan_returnToLifting", "plan_strengthBase", "plan_express30", "plan_hypertrophyBuilder"]
        case .lowerBody:
            ["plan_benchBuilder", "plan_foundations", "plan_returnToLifting"]
        case .pull:
            ["plan_homeStrength", "plan_lowerBodyGlutes", "plan_backWidth"]
        case .equipment:
            ["plan_deadliftBuilder", "plan_pullUpProject", "plan_weekendStrength", "plan_dumbbellOnly", "plan_travelStrength"]
        case .upperBody:
            ["plan_leanStrength", "plan_hypertrophyBuilder", "plan_express30", "plan_weekendStrength", "plan_dumbbellOnly"]
        case .athletic:
            ["plan_strengthBase", "plan_machineConfidence", "plan_foundations"]
        }
    }

    private static func femaleCandidates(for theme: LiftingPlanPhotoTheme) -> [String] {
        switch theme {
        case .foundation:
            ["plan_athleticStrengthPower", "plan_strongForLife", "plan_chestShouldersArms"]
        case .lean:
            ["plan_squatBuilder", "plan_bodyRecomp", "plan_highVolumeHypertrophy"]
        case .mass:
            ["plan_bodyRecomp", "plan_highVolumeHypertrophy", "plan_squatBuilder", "plan_athleticStrengthPower"]
        case .strength:
            ["plan_highVolumeHypertrophy", "plan_chestShouldersArms", "plan_athleticStrengthPower", "plan_bodyRecomp"]
        case .lowerBody:
            ["plan_bodyRecomp", "plan_highVolumeHypertrophy", "plan_squatBuilder", "plan_chestShouldersArms", "plan_athleticStrengthPower"]
        case .pull:
            ["plan_consistency", "plan_powerbuilding", "plan_strongForLife"]
        case .equipment:
            ["plan_athleticStrengthPower", "plan_strongForLife", "plan_consistency"]
        case .upperBody:
            ["plan_consistency", "plan_powerbuilding", "plan_strongForLife"]
        case .athletic:
            ["plan_chestShouldersArms", "plan_athleticStrengthPower", "plan_highVolumeHypertrophy"]
        }
    }
}

private extension LiftingPlanPreset {
    var isAdvancedSpecialty: Bool {
        switch self {
        case .powerbuilding, .highVolumeHypertrophy, .squatBuilder, .benchBuilder,
             .deadliftBuilder, .pullUpProject, .athleticStrengthPower:
            true
        default:
            false
        }
    }

    var photoTheme: LiftingPlanPhotoTheme {
        switch self {
        case .foundations, .returnToLifting, .consistency, .strongForLife:
            .foundation
        case .leanStrength, .bodyRecomp:
            .lean
        case .controlledBuild, .hypertrophyBuilder, .highVolumeHypertrophy:
            .mass
        case .strengthBase, .powerbuilding, .squatBuilder, .benchBuilder, .deadliftBuilder:
            .strength
        case .lowerBodyGlutes:
            .lowerBody
        case .pullUpProject, .backWidth:
            .pull
        case .express30, .weekendStrength, .dumbbellOnly, .homeStrength,
             .machineConfidence, .travelStrength:
            .equipment
        case .upperBodyBuilder, .chestShouldersArms:
            .upperBody
        case .athleticStrengthPower:
            .athletic
        }
    }
}

private enum QuickStartDate: String, CaseIterable, Identifiable {
    case today
    case tomorrow
    case monday

    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: "Today"
        case .tomorrow: "Tomorrow"
        case .monday: "Monday"
        }
    }

    var date: Date {
        let calendar = Calendar.current
        switch self {
        case .today:
            return calendar.startOfDay(for: .now)
        case .tomorrow:
            return calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: .now)) ?? .now
        case .monday:
            let today = calendar.startOfDay(for: .now)
            let weekday = calendar.component(.weekday, from: today)
            let daysUntilMonday = (9 - weekday) % 7
            return calendar.date(byAdding: .day, value: daysUntilMonday == 0 ? 7 : daysUntilMonday, to: today) ?? today
        }
    }
}

private enum LiftingPlanBuildState: Equatable {
    case idle
    case building
    case ready
    case failed(PlanGenerationFailure)

    var isBuilding: Bool {
        if case .building = self { return true }
        return false
    }
}

private struct LiftingOnboardingDraft: Codable, Equatable {
    static let schemaVersion = 3

    var version = schemaVersion
    var stepRaw: Int
    var intent: LiftingGoalIntent?
    var selectedPreset: LiftingPlanPreset?
    var lastLifted: LiftingRecency?
    var sex: BiologicalSex?
    var birthDate: Date
    var hasSelectedBirthDate: Bool
    var liftingHistory: ConsistentLiftingHistory?
    // Legacy key retained so existing unfinished drafts continue to decode.
    var exerciseHabit: ExerciseHabit?
    // Optional for backward-compatible decoding of existing v3 drafts.
    var equipment: Set<EquipmentAccess>?
    var gymSessionMinutes: Int?
    var baselineActivityLevel: ActivityLevel?
    var measurementSystemRaw: String
    var feet: Int
    var inches: Int
    var weight: Double
    var targetWeight: Double
    var hasCustomizedTargetWeight: Bool
    var requestedTrainingDayCount: Int?
    var availableDays: Set<Int>
    var anatomyPriorities: [MuscleRegion: AnatomyPriority]
    var startDate: Date
    var usesCustomStartDate: Bool
    var planLengthWeeks: Int?
    var profileID: UUID?
    var planGenerationRequestID: UUID?
    var planGenerationInputHash: String?
    var generatedProgramData: Data?
    var sessionLengthIsExplicit: Bool?
}

private enum LiftingOnboardingDraftStore {
    static let storageKey = "recon.liftingOnboardingDraft.v3"
    static let legacyStorageKeys = ["recon.liftingOnboardingDraft.v1", "recon.liftingOnboardingDraft.v2"]

    static func load(defaults: UserDefaults = .standard) -> LiftingOnboardingDraft? {
        legacyStorageKeys.forEach { defaults.removeObject(forKey: $0) }
        guard let data = defaults.data(forKey: storageKey),
              let draft = try? JSONDecoder().decode(LiftingOnboardingDraft.self, from: data),
              draft.version == LiftingOnboardingDraft.schemaVersion else { return nil }
        return draft
    }

    static func save(_ draft: LiftingOnboardingDraft, defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(draft) else { return }
        defaults.set(data, forKey: storageKey)
    }

    static func clear(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: storageKey)
        legacyStorageKeys.forEach { defaults.removeObject(forKey: $0) }
    }
}

private struct LiftingStepLayout<Content: View>: View {
    var title: String
    var subtitle: String?
    @ViewBuilder var content: Content

    init(title: String, subtitle: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 14) {
                Text(title)
                    .font(LiftingOnboardingStyle.titleFont)
                    .foregroundStyle(LiftingOnboardingStyle.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 15))
                        .lineSpacing(3)
                        .foregroundStyle(LiftingOnboardingStyle.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            content
        }
    }
}

private struct LiftingOnboardingButton: View {
    var title: String
    var isEnabled: Bool
    var showsProgress = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if showsProgress {
                    ProgressView()
                        .tint(LiftingOnboardingStyle.canvas)
                }
                Text(title)
                    .font(.system(size: 18, weight: .semibold))
            }
            .foregroundStyle(isEnabled ? LiftingOnboardingStyle.canvas : LiftingOnboardingStyle.tertiaryText)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(
                isEnabled ? Color.white : LiftingOnboardingStyle.surface,
                in: Capsule()
            )
        }
        .buttonStyle(.plain)
        .allowsHitTesting(isEnabled)
        .accessibilityAddTraits(isEnabled ? [] : .isStaticText)
    }
}

private struct LiftingGoalRow: View {
    var intent: LiftingGoalIntent
    var isSelected: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Text(intent.emoji)
                    .font(.system(size: 25))
                    .frame(width: 36)

                VStack(alignment: .leading, spacing: 5) {
                    Text(intent.title)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(LiftingOnboardingStyle.primaryText)
                    if let detail = intent.detail {
                        Text(detail)
                            .font(.system(size: 15))
                            .foregroundStyle(LiftingOnboardingStyle.tertiaryText)
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 4)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, intent.detail == nil ? 10 : 16)
            .frame(maxWidth: .infinity, minHeight: intent.detail == nil ? 54 : 82, alignment: .leading)
            .background(LiftingOnboardingStyle.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(isSelected ? LiftingOnboardingStyle.accent : Color.clear, lineWidth: 3)
            }
        }
        .buttonStyle(.plain)
    }
}

private struct LiftingChoiceRow: View {
    var title: String
    var detail: String?
    var isSelected: Bool
    var action: () -> Void

    init(title: String, detail: String? = nil, isSelected: Bool, action: @escaping () -> Void) {
        self.title = title
        self.detail = detail
        self.isSelected = isSelected
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 18, weight: detail == nil ? .regular : .bold))
                    .foregroundStyle(LiftingOnboardingStyle.primaryText)
                if let detail {
                    Text(detail)
                        .font(.system(size: 16))
                        .foregroundStyle(LiftingOnboardingStyle.secondaryText)
                }
            }
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, minHeight: detail == nil ? 54 : 82, alignment: .leading)
            .background(LiftingOnboardingStyle.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(isSelected ? LiftingOnboardingStyle.accent : Color.clear, lineWidth: 3)
            }
        }
        .buttonStyle(.plain)
    }
}

private struct LiftingPlanCard: View {
    var preset: LiftingPlanPreset
    var photoStem: String
    var onLearnMore: () -> Void

    var body: some View {
        ZStack {
            LiftingPlanPhoto(photoStem: photoStem)
                .saturation(0.86)
                .contrast(0.90)
                .brightness(-0.05)
            Color.black.opacity(0.22)
            LinearGradient(
                colors: [.black.opacity(0.30), .black.opacity(0.46), .black.opacity(0.95)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .frame(maxWidth: .infinity, minHeight: 400, maxHeight: 400)
        .overlay(alignment: .top) {
            LiftingPlanBadge(preset: preset, size: 92)
                .padding(.top, 32)
        }
        .overlay(alignment: .bottomLeading) {
            VStack(alignment: .leading, spacing: 8) {
                Text(preset.title)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
                Text(preset.timelineText)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.white.opacity(0.92))
                Text(preset.shortDescription)
                    .font(.system(size: 16))
                    .lineSpacing(4)
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Learn more", action: onLearnMore)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20)
                    .frame(height: 40)
                    .overlay {
                        Capsule().stroke(.white.opacity(0.88), lineWidth: 1.5)
                    }
                    .padding(.top, 4)
            }
            .padding(20)
        }
        .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .stroke(.white.opacity(0.09), lineWidth: 1)
        }
    }
}

private struct LiftingSummaryHero: View {
    var preset: LiftingPlanPreset
    var photoStem: String

    var body: some View {
        ZStack {
            LiftingPlanPhoto(photoStem: photoStem)
            LinearGradient(
                colors: [.black.opacity(0.05), .black.opacity(0.30)],
                startPoint: .top,
                endPoint: .bottom
            )
            LiftingPlanBadge(preset: preset, size: 110)
        }
        .frame(maxWidth: .infinity, minHeight: 310, maxHeight: 310)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct LiftingPlanPhoto: View {
    var photoStem: String

    var body: some View {
        Group {
            if let path = Bundle.main.path(
                forResource: photoStem,
                ofType: "jpg",
                inDirectory: "PlanPhotos"
            ),
               let image = UIImage(contentsOfFile: path) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                LinearGradient(
                    colors: [LiftingOnboardingStyle.surface, .black],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .accessibilityHidden(true)
    }
}

private struct ReconPlanGenerationLoader: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var preset: LiftingPlanPreset

    @State private var isSpinning = false
    @State private var isPulsing = false
    @State private var messageIndex = 0

    private let messages = [
        "Choosing the right exercises",
        "Balancing volume and recovery",
        "Setting your progression"
    ]

    var body: some View {
        ZStack {
            LiftingOnboardingStyle.canvas
                .ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer(minLength: 0)

                ZStack {
                    Circle()
                        .stroke(LiftingOnboardingStyle.surface, lineWidth: 2)

                    Circle()
                        .trim(from: 0.03, to: 0.31)
                        .stroke(
                            LiftingOnboardingStyle.accent,
                            style: StrokeStyle(lineWidth: 4, lineCap: .round)
                        )
                        .rotationEffect(.degrees(isSpinning ? 360 : 0))

                    Circle()
                        .trim(from: 0.55, to: 0.77)
                        .stroke(
                            LiftingOnboardingStyle.primaryText.opacity(0.72),
                            style: StrokeStyle(lineWidth: 2, lineCap: .round)
                        )
                        .rotationEffect(.degrees(isSpinning ? -360 : 0))

                    LiftingPlanBadge(preset: preset, size: 116)
                        .scaleEffect(isPulsing ? 1.035 : 0.97)
                }
                .frame(width: 206, height: 206)
                .accessibilityHidden(true)

                Text("Getting Your Plan Ready.")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(LiftingOnboardingStyle.primaryText)
                    .multilineTextAlignment(.center)
                    .tracking(0.15)
                    .padding(.top, 22)

                Text(messages[messageIndex])
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(LiftingOnboardingStyle.secondaryText)
                    .contentTransition(.opacity)
                    .id(messageIndex)
                    .transition(.opacity)
                    .padding(.top, 10)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 40)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Getting your plan ready. \(messages[messageIndex]).")
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 1.6).repeatForever(autoreverses: false)) {
                isSpinning = true
            }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                isPulsing = true
            }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.4))
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.2)) {
                    messageIndex = (messageIndex + 1) % messages.count
                }
            }
        }
    }
}

private struct LiftingPlanBadge: View {
    var preset: LiftingPlanPreset
    var size: CGFloat

    var body: some View {
        ZStack {
            LiftingShieldShape()
                .fill(
                    LinearGradient(
                        colors: [preset.badgeColor.opacity(0.95), .black],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay {
                    LiftingShieldShape()
                        .stroke(preset.badgeColor, lineWidth: max(size * 0.045, 3))
                }
            Text(preset.badgeCode)
                .font(.system(size: size * (preset.badgeCode.count > 2 ? 0.29 : 0.36), weight: .black))
                .foregroundStyle(.white)
                .minimumScaleFactor(0.65)
                .padding(.bottom, size * 0.05)
        }
        .frame(width: size, height: size * 1.08)
        .shadow(color: .black.opacity(0.42), radius: 10, y: 5)
        .accessibilityLabel(preset.title)
    }
}

private struct LiftingPlanLearnMoreSheet: View {
    @Environment(\.dismiss) private var dismiss
    var preset: LiftingPlanPreset

    var body: some View {
        ZStack {
            LiftingOnboardingStyle.canvas.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .top) {
                    LiftingPlanBadge(preset: preset, size: 68)
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 18, weight: .semibold))
                            .frame(width: 40, height: 40)
                    }
                    .foregroundStyle(LiftingOnboardingStyle.primaryText)
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close plan details")
                }

                Text(preset.title)
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(LiftingOnboardingStyle.primaryText)

                Label(preset.timelineText, systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(LiftingOnboardingStyle.accent)

                Text(preset.shortDescription)
                    .font(.system(size: 17))
                    .lineSpacing(5)
                    .foregroundStyle(LiftingOnboardingStyle.secondaryText)

                Spacer(minLength: 0)
            }
            .padding(24)
        }
        .preferredColorScheme(.dark)
    }
}

private struct LiftingShieldShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX * 0.92, y: rect.height * 0.18))
        path.addLine(to: CGPoint(x: rect.maxX * 0.86, y: rect.height * 0.68))
        path.addCurve(
            to: CGPoint(x: rect.midX, y: rect.maxY),
            control1: CGPoint(x: rect.maxX * 0.82, y: rect.height * 0.88),
            control2: CGPoint(x: rect.maxX * 0.66, y: rect.height * 0.97)
        )
        path.addCurve(
            to: CGPoint(x: rect.minX + rect.width * 0.14, y: rect.height * 0.68),
            control1: CGPoint(x: rect.width * 0.34, y: rect.height * 0.97),
            control2: CGPoint(x: rect.width * 0.18, y: rect.height * 0.88)
        )
        path.addLine(to: CGPoint(x: rect.width * 0.08, y: rect.height * 0.18))
        path.closeSubpath()
        return path
    }
}

private struct LiftingMeasurementPrompt<Content: View>: View {
    var title: String
    var value: String
    @ViewBuilder var content: Content

    init(title: String, value: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.value = value
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 12) {
            VStack(spacing: 3) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(LiftingOnboardingStyle.secondaryText)
                Text(value)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(LiftingOnboardingStyle.accent)
            }

            content
                .frame(maxWidth: .infinity)
                .frame(height: 160)
                .clipped()
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 28)
    }
}

private struct LiftingWeekdayList: View {
    @Binding var selection: Set<Int>
    var onSelection: () -> Void

    private let weekdays: [(Int, String)] = [
        (2, "Monday"), (3, "Tuesday"), (4, "Wednesday"), (5, "Thursday"),
        (6, "Friday"), (7, "Saturday"), (1, "Sunday")
    ]

    var body: some View {
        VStack(spacing: 8) {
            ForEach(weekdays, id: \.0) { day, title in
                let isSelected = selection.contains(day)
                Button {
                    if isSelected { selection.remove(day) } else { selection.insert(day) }
                    onSelection()
                } label: {
                    HStack {
                        Text(title)
                            .font(.system(size: 18))
                            .foregroundStyle(LiftingOnboardingStyle.primaryText)
                        Spacer()
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isSelected ? .white : Color.clear)
                            .frame(width: 30, height: 30)
                            .overlay {
                                if isSelected {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 15, weight: .bold))
                                        .foregroundStyle(LiftingOnboardingStyle.canvas)
                                } else {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .stroke(LiftingOnboardingStyle.cardStroke, lineWidth: 1)
                                }
                            }
                    }
                    .padding(.horizontal, 18)
                    .frame(height: 52)
                    .background(LiftingOnboardingStyle.surface, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct LiftingMuscleFocusGrid: View {
    @Binding var priorities: [MuscleRegion: AnatomyPriority]

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    private var selected: Set<MuscleRegion> {
        Set(priorities.compactMap { $0.value == .maintain ? nil : $0.key })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("MUSCLE FOCUS")
                    .font(.caption.weight(.black))
                    .foregroundStyle(LiftingOnboardingStyle.tertiaryText)
                Spacer()
                Text("\(selected.count) / 3")
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(selected.isEmpty ? LiftingOnboardingStyle.tertiaryText : LiftingOnboardingStyle.accent)
            }

            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(MuscleRegion.allCases) { region in
                    let isSelected = selected.contains(region)
                    Button {
                        toggle(region)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "plus.circle")
                                .font(.system(size: 19, weight: .semibold))
                                .foregroundStyle(isSelected ? LiftingOnboardingStyle.accent : LiftingOnboardingStyle.tertiaryText)
                            Text(region.title)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(LiftingOnboardingStyle.primaryText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 13)
                        .frame(maxWidth: .infinity, minHeight: 58)
                        .background(LiftingOnboardingStyle.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(isSelected ? LiftingOnboardingStyle.accent : Color.clear, lineWidth: 3)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func toggle(_ region: MuscleRegion) {
        if selected.contains(region) {
            priorities.removeValue(forKey: region)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        } else if selected.count < 3 {
            priorities[region] = .prioritize
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        } else {
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        }
    }
}

private struct LiftingSummaryBullet: View {
    var text: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("•")
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 17))
        .foregroundStyle(LiftingOnboardingStyle.secondaryText)
    }
}

private struct LiftingProgramRoadmap: View {
    let program: GeneratedWorkoutProgram

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("YOUR PROGRAM ROADMAP")
                .font(.system(size: 11, weight: .black))
                .foregroundStyle(LiftingOnboardingStyle.tertiaryText)

            ForEach(program.blocks) { block in
                HStack(alignment: .top, spacing: 12) {
                    Circle()
                        .fill(block.isRecovery ? Color.green : LiftingOnboardingStyle.accent)
                        .frame(width: 9, height: 9)
                        .padding(.top, 5)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(block.title)
                                .font(.system(size: 15, weight: .bold))
                            Spacer()
                            Text(weekRange(block))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(LiftingOnboardingStyle.tertiaryText)
                        }
                        Text(block.focus)
                            .font(.system(size: 13))
                            .foregroundStyle(LiftingOnboardingStyle.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(16)
        .background(LiftingOnboardingStyle.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func weekRange(_ block: GeneratedProgramBlock) -> String {
        block.weekStart == block.weekEnd
            ? "Week \(block.weekStart)"
            : "Weeks \(block.weekStart)–\(block.weekEnd)"
    }
}
