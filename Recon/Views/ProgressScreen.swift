import Charts
import SwiftData
import SwiftUI
import UIKit

enum ProgressHubTab: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case weight = "Weight"
    case training = "Training"
    case body = "Body"

    var id: String { rawValue }
}

struct ProgressScreen: View {
    @Bindable var profile: UserProfile

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \FoodEntry.date, order: .reverse) private var foodEntries: [FoodEntry]
    @Query(sort: \WorkoutCompletion.completedAt, order: .reverse) private var completions: [WorkoutCompletion]
    @Query(sort: \WeightLog.date, order: .reverse) private var weightLogs: [WeightLog]
    @Query(sort: \NutritionDayLog.date, order: .reverse) private var nutritionDays: [NutritionDayLog]
    @Query(sort: \DailyActivitySummary.date, order: .reverse) private var activity: [DailyActivitySummary]
    @Query(sort: \PlanRevision.effectiveDate, order: .reverse) private var revisions: [PlanRevision]
    @Query(sort: \WeeklyProgressReview.periodEnd, order: .reverse) private var reviews: [WeeklyProgressReview]
    @Query(sort: \WorkoutSessionLog.date, order: .reverse) private var sessions: [WorkoutSessionLog]
    @Query private var exerciseLogs: [ExercisePerformanceLog]
    @Query private var setLogs: [WorkoutSetLog]
    @Query private var exerciseSwaps: [WorkoutExerciseSwap]
    @Query private var substitutionPreferences: [ExerciseSubstitutionPreference]
    @Query private var trainingAdjustments: [TrainingPlanAdjustment]
    @Query(sort: \BodyProgressCheckIn.date, order: .reverse) private var bodyCheckIns: [BodyProgressCheckIn]
    @Query(sort: \BodyProgressPhoto.date, order: .reverse) private var bodyPhotos: [BodyProgressPhoto]
    @Query(sort: \HealthWorkoutRecord.startDate, order: .reverse) private var healthWorkouts: [HealthWorkoutRecord]
    @Query private var achievements: [ProgressAchievement]
    @Query(sort: \WorkoutProgramRecord.effectiveDate, order: .reverse) private var workoutPrograms: [WorkoutProgramRecord]

    @State private var selectedTab: ProgressHubTab
    @State private var weightRange: WeightChartRange = .fourWeeks
    @State private var weightInput = ""
    @State private var showsWorkout = false
    @State private var showsBodyDetail = false
    @State private var showsAnatomyStudio = ReconFeatureFlags.anatomyStudioEnabled && ProcessInfo.processInfo.arguments.contains("-reconAnatomyStudio")
    @State private var feedbackTrigger = 0

    init(profile: UserProfile, initialTab: ProgressHubTab = .overview) {
        self.profile = profile
        _selectedTab = State(initialValue: initialTab)
    }

    private var snapshot: ProgressSnapshot {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let days = (0...6).compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
        let strengthDays = Dictionary(uniqueKeysWithValues: days.map { day in
            let program = WorkoutProgramRecord.program(on: day, profileID: profile.id, records: workoutPrograms)
            let workout = WorkoutPlanner.resolvedWorkout(on: day, profile: profile.snapshot, profileID: profile.id,
                program: program, activity: activity, adjustments: trainingAdjustments,
                substitutions: substitutionPreferences, swaps: exerciseSwaps,
                sessions: sessions, exerciseLogs: exerciseLogs, setLogs: setLogs)
            return (day, workout.prescription.items.filter(\.supportsSetLogging))
        })
        return ProgressEngine.snapshot(
            profile: profile.snapshot,
            weightLogs: weightLogs,
            foodEntries: foodEntries,
            nutritionDays: nutritionDays,
            completions: completions,
            activity: activity,
            revisions: revisions,
            sessions: sessions,
            exerciseLogs: exerciseLogs,
            setLogs: setLogs,
            healthWorkouts: healthWorkouts,
            workoutProgram: activeWorkoutProgram,
            resolvedStrengthDays: strengthDays
        )
    }

    private var prescription: WorkoutPrescription {
        WorkoutPlanner.prescription(profile: profile.snapshot, program: activeWorkoutProgram)
    }

    private var activeWorkoutProgram: GeneratedWorkoutProgram? {
        workoutPrograms.first { $0.profileID == profile.id && $0.isActive }?.program
    }

    private var trainingSummary: TrainingPerformanceSummary {
        TrainingProgressionEngine.summary(
            items: prescription.items,
            sessions: sessions,
            exercises: exerciseLogs,
            sets: setLogs
        )
    }

    private var bodyAnalysis: BodyProgressAnalysis {
        BodyProgressAnalyzer.analyze(
            checkIns: bodyCheckIns,
            photos: bodyPhotos,
            completions: completions
        )
    }

    private var pendingReview: WeeklyProgressReview? {
        reviews.first { $0.decision == .pending }
    }

    var body: some View {
        let currentSnapshot = snapshot
        NavigationStack {
            VStack(spacing: 0) {
                header

                Picker("Progress view", selection: $selectedTab) {
                    ForEach(ProgressHubTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.bottom, 10)

                ScrollView {
                    Group {
                        switch selectedTab {
                        case .overview: overview(currentSnapshot)
                        case .weight: weightView(currentSnapshot)
                        case .training: trainingView
                        case .body: bodyView
                        }
                    }
                    .containerRelativeFrame(.horizontal) { width, _ in
                        max(width - 32, 0)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 16)
                    .padding(.bottom, 30)
                }
                .scrollIndicators(.hidden)
            }
            .reconScreenBackground()
            .toolbar(.hidden, for: .navigationBar)
            .fullScreenCover(isPresented: $showsWorkout) {
                WorkoutView(profile: profile, showsCloseButton: true)
            }
            .sheet(isPresented: $showsBodyDetail) {
                BodyProgressDetailView(profile: profile)
            }
            .fullScreenCover(isPresented: $showsAnatomyStudio) {
                AnatomyGoalStudioView(profile: profile)
            }
            .sensoryFeedback(.impact(weight: .medium), trigger: feedbackTrigger)
            .task {
                bootstrapProgressLoop(currentSnapshot)
            }
            .onChange(of: currentSnapshot) { _, updated in
                persistProgressScore(updated)
            }
        }
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack {
            Text("Progress")
                .font(ReconTypography.featureTitle)
            Spacer()
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.headline.weight(.bold))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close progress")
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private func overview(_ snapshot: ProgressSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 26) {
            VStack(spacing: 14) {
                ProgressOutcomeRing(snapshot: snapshot)

                Text(snapshot.scoreHeadline)
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(snapshot.executionBreakdown.hasCalorieSafetyViolation ? ReconTheme.accentBright : ReconTheme.warmWhite)
                Text(snapshot.nextAction)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                HStack {
                    OutcomeMetric(
                        title: snapshot.trendWeightPounds == nil ? "LATEST" : "7-DAY TREND",
                        value: (snapshot.trendWeightPounds ?? profile.currentWeightPounds)
                            .formatted(.number.precision(.fractionLength(0...1))) + " lb"
                    )
                    Spacer()
                    OutcomeMetric(
                        title: "EXPECTED NOW",
                        value: snapshot.expectedWeightPounds.formatted(.number.precision(.fractionLength(0...1))) + " lb",
                        alignment: .trailing
                    )
                }
            }

            if let pendingReview {
                reviewCard(pendingReview)
            }

            VStack(alignment: .leading, spacing: 14) {
                sectionHeader("Score breakdown", detail: "One goal score: 45% weight outcome, 45% execution, 10% performance.")
                ScoreContributionRow(
                    title: "Weight outcome",
                    value: snapshot.physicalOutcomeProgress,
                    weight: ProgressScoringPolicy.current.outcomeWeight,
                    icon: "scalemass"
                )
                ScoreContributionRow(
                    title: "Plan execution",
                    value: snapshot.executionProgress,
                    weight: ProgressScoringPolicy.current.executionWeight,
                    icon: "checklist"
                )
                ScoreContributionRow(
                    title: snapshot.performanceIsProvisional ? "Performance · provisional" : "Performance",
                    value: snapshot.performanceProgress,
                    weight: ProgressScoringPolicy.current.performanceWeight,
                    icon: "chart.line.uptrend.xyaxis"
                )
                if snapshot.combinedProgress + 0.001 < snapshot.rawCombinedProgress {
                    Label("Outcome guardrail is limiting the score to 20 points ahead of weight progress.", systemImage: "lock.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 14) {
                sectionHeader("Execution evidence", detail: "Rolling seven days. Future work never lowers the score.")
                AdherenceRow(title: "Nutrition", value: snapshot.executionBreakdown.nutrition, icon: "fork.knife")
                AdherenceRow(title: "Training", value: snapshot.executionBreakdown.training, icon: "figure.strengthtraining.traditional")
                AdherenceRow(title: "Activity", value: snapshot.executionBreakdown.activity, icon: "figure.walk")
                AdherenceRow(title: "Weigh-ins", value: snapshot.executionBreakdown.weighIns, icon: "scalemass")
                if snapshot.executionBreakdown.hasCalorieSafetyViolation {
                    Label("A finished day fell below Recon's calorie safety floor.", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ReconTheme.accentBright)
                }
            }

            healthSection

            VStack(alignment: .leading, spacing: 12) {
                sectionHeader("Pace", detail: "Scale trend compared with the target rate.")
                HStack {
                    OutcomeMetric(title: "OBSERVED", value: weeklyRateText(snapshot.observedWeeklyChangePounds))
                    Spacer()
                    OutcomeMetric(title: "TARGET", value: weeklyRateText(snapshot.targetWeeklyChangePounds), alignment: .trailing)
                }
                if let date = snapshot.projectedCompletionDate {
                    Label("Projected \(date.formatted(.dateTime.month(.abbreviated).day().year()))", systemImage: "flag.checkered")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                } else {
                    Label("Projection unlocks after a reliable 14-day trend", systemImage: "clock.badge.questionmark")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func weightView(_ snapshot: ProgressSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            sectionHeader("Weight trend", detail: "Dots are daily medians. The red line is the rolling seven-day median.")

            Picker("Weight chart range", selection: $weightRange) {
                ForEach(WeightChartRange.allCases) { range in
                    Text(range.title).tag(range)
                }
            }
            .pickerStyle(.segmented)

            let points = filteredWeightPoints
            if points.isEmpty {
                ProgressEmptyState(
                    icon: "scalemass",
                    title: "No weigh-ins in this range",
                    detail: "Add a weigh-in below to start the trend."
                )
            } else {
                Chart {
                    ForEach(points) { point in
                        PointMark(
                            x: .value("Date", point.date),
                            y: .value("Weight", point.rawWeightPounds)
                        )
                        .foregroundStyle(Color.white.opacity(0.32))
                        .symbolSize(24)

                        if let median = point.rollingMedianPounds {
                            LineMark(
                                x: .value("Date", point.date),
                                y: .value("Trend", median)
                            )
                            .foregroundStyle(ReconTheme.accentBright)
                            .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                        }
                    }

                    RuleMark(y: .value("Target", NutritionCalculator.goalTimeline(for: profile.snapshot).targetWeightPounds))
                        .foregroundStyle(Color.white.opacity(0.45))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 5]))
                        .annotation(position: .top, alignment: .trailing) {
                            Text("TARGET")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.secondary)
                        }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                        AxisGridLine().foregroundStyle(Color.white.opacity(0.06))
                        AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading) { value in
                        AxisGridLine().foregroundStyle(Color.white.opacity(0.06))
                        AxisValueLabel {
                            if let weight = value.as(Double.self) {
                                Text(weight.formatted(.number.precision(.fractionLength(0))))
                            }
                        }
                    }
                }
                .frame(height: 280)
            }

            HStack(spacing: 8) {
                TextField("Weight in lb", text: $weightInput)
                    .keyboardType(.decimalPad)
                    .padding(.horizontal, 12)
                    .frame(height: 46)
                    .overlay { RoundedRectangle(cornerRadius: 8).stroke(ReconTheme.stroke) }
                Button {
                    saveWeight()
                } label: {
                    Image(systemName: "plus")
                        .font(.headline.weight(.bold))
                        .frame(width: 46, height: 46)
                        .foregroundStyle(.white)
                        .background(ReconTheme.accent, in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Save weight")
            }

            HStack {
                OutcomeMetric(title: "CONFIDENCE", value: snapshot.confidence.title)
                Spacer()
                OutcomeMetric(
                    title: "RECENT DAYS",
                    value: "\(snapshot.uniqueRecentWeighInDays) / 7",
                    alignment: .trailing
                )
            }
        }
    }

    private var trainingView: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Training performance")
                        .font(.system(size: 24, weight: .bold))
                    Text("Working sets drive progression. Checklist history still drives adherence.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    showsWorkout = true
                } label: {
                    Image(systemName: "arrow.up.right")
                        .font(.headline.weight(.bold))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open today's workout")
            }

            HStack(spacing: 12) {
                OutcomeMetric(title: "SESSIONS", value: "\(trainingSummary.completedSessions)")
                    .frame(maxWidth: .infinity, alignment: .leading)
                OutcomeMetric(title: "VOLUME", value: compactVolume(trainingSummary.totalVolumePounds))
                    .frame(maxWidth: .infinity, alignment: .leading)
                OutcomeMetric(title: "PR EVENTS", value: "\(trainingSummary.personalRecordCount)", alignment: .trailing)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }

            VStack(alignment: .leading, spacing: 14) {
                sectionHeader("Next progression", detail: "Suggestions are never applied without you logging the next session.")
                let suggestions = trainingSummary.suggestions
                if suggestions.isEmpty {
                    ProgressEmptyState(
                        icon: "list.number",
                        title: "No set-based work today",
                        detail: "Open a strength workout to establish performance baselines."
                    )
                } else {
                    ForEach(suggestions, id: \.itemID) { suggestion in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: progressionIcon(suggestion.kind))
                                .foregroundStyle(ReconTheme.accentBright)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(prescription.items.first(where: { $0.id == suggestion.itemID })?.title ?? suggestion.itemID)
                                    .font(.subheadline.weight(.bold))
                                Text(suggestion.title)
                                    .font(.caption.weight(.semibold))
                                Text(suggestion.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 8)
                        .overlay(alignment: .bottom) { Divider() }
                    }
                }
            }

            if !healthWorkouts.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    sectionHeader("Workout history", detail: "Recorded by Apple Watch or another Apple Health source. Sets and reps are not inferred.")
                    ForEach(Array(healthWorkouts.prefix(5))) { workout in
                        HStack(spacing: 12) {
                            Image(systemName: "figure.strengthtraining.traditional")
                                .foregroundStyle(ReconTheme.accentBright)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(workout.title)
                                    .font(.subheadline.weight(.bold))
                                Text("\(workout.startDate.formatted(.dateTime.month(.abbreviated).day())) · \(Int(workout.durationMinutes.rounded())) min · \(workout.sourceName)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let heartRate = workout.averageHeartRate {
                                Text("\(Int(heartRate.rounded())) bpm")
                                    .font(.caption.monospacedDigit().weight(.bold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 6)
                        .overlay(alignment: .bottom) { Divider() }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 14) {
                sectionHeader("28-day coverage", detail: "Training exposure, not estimated muscle growth.")
                BodyProgressMap(coverage: bodyAnalysis.muscleCoverage, caption: "completed work")
                    .frame(maxWidth: .infinity)
                    .frame(height: 330)
            }
        }
    }

    private var bodyView: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Body evidence")
                        .font(.system(size: 24, weight: .bold))
                    Text("Photos and measurements stay descriptive, never scored.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    showsBodyDetail = true
                } label: {
                    Image(systemName: "arrow.up.right")
                        .font(.headline.weight(.bold))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open body comparison and history")
            }

            if ReconFeatureFlags.anatomyStudioEnabled {
                Button {
                    showsAnatomyStudio = true
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "figure.strengthtraining.traditional")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 46, height: 46)
                            .background(ReconTheme.accent, in: Circle())
                        VStack(alignment: .leading, spacing: 3) {
                            Text("ANATOMY GOAL")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(ReconTheme.accentBright)
                            Text("Build current and goal models")
                                .font(.headline.weight(.bold))
                                .foregroundStyle(ReconTheme.warmWhite)
                            Text("Turn target weight and muscle priorities into your plan.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "arrow.right")
                            .foregroundStyle(ReconTheme.warmWhite)
                    }
                    .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open anatomy goal studio")
            }

            HStack(spacing: 20) {
                BodyProgressMap(coverage: bodyAnalysis.muscleCoverage, caption: "28-day training")
                    .frame(width: 190)
                VStack(alignment: .leading, spacing: 16) {
                    OutcomeMetric(title: "CHECK-INS", value: "\(bodyAnalysis.checkInCount)")
                    OutcomeMetric(title: "LATEST ANGLES", value: bodyAnalysis.latestPoseCount == 0 ? "—" : "\(bodyAnalysis.latestPoseCount) / 3")
                    if let change = bodyAnalysis.weightChangePounds {
                        OutcomeMetric(
                            title: "FROM BASELINE",
                            value: signed(change) + " lb"
                        )
                    }
                }
            }

            if let front = bodyPhotos.first(where: { $0.pose == .front }), let image = UIImage(data: front.imageData) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("LATEST FRONT")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity)
                        .frame(height: 320)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            } else {
                ProgressEmptyState(
                    icon: "camera.fill",
                    title: "Create a visual baseline",
                    detail: "Use the same lighting, distance, and pose each time."
                )
            }

            Button {
                showsBodyDetail = true
            } label: {
                HStack {
                    Text(bodyAnalysis.isCheckInDue ? "ADD BODY CHECK-IN" : "COMPARE & VIEW HISTORY")
                        .font(.subheadline.weight(.bold))
                    Spacer()
                    Image(systemName: "arrow.right")
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .frame(height: 50)
                .background(ReconTheme.accent, in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
        }
    }

    private func reviewCard(_ review: WeeklyProgressReview) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("WEEKLY REVIEW", systemImage: "sparkles")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(ReconTheme.accentBright)
                Spacer()
                Text(review.confidence.title.uppercased())
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
            }
            Text(review.title)
                .font(.title3.weight(.bold))
            Text(review.detail)
                .font(.subheadline)
                .foregroundStyle(.secondary)

            if review.proposedCalorieDelta != 0 || review.proposedStepDelta != 0 {
                HStack(spacing: 18) {
                    if review.proposedCalorieDelta != 0 {
                        OutcomeMetric(title: "CALORIES", value: signed(review.proposedCalorieDelta) + " / day")
                    }
                    if review.proposedStepDelta != 0 {
                        OutcomeMetric(title: "STEPS", value: signed(review.proposedStepDelta) + " / day")
                    }
                }
            }

            HStack(spacing: 10) {
                Button("DISMISS") {
                    review.decide(.dismissed)
                    feedbackTrigger += 1
                }
                .buttonStyle(.plain)
                .font(.caption.weight(.bold))
                .frame(maxWidth: .infinity, minHeight: 44)
                .overlay { RoundedRectangle(cornerRadius: 8).stroke(ReconTheme.stroke) }

                if review.proposedCalorieDelta != 0 || review.proposedStepDelta != 0 {
                    Button("APPLY") {
                        apply(review)
                    }
                    .buttonStyle(.plain)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(ReconTheme.accent, in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
        .padding(.vertical, 14)
        .overlay(alignment: .top) { Divider() }
        .overlay(alignment: .bottom) { Divider() }
    }

    private var healthSection: some View {
        AppleHealthConnectionSection()
    }

    private var filteredWeightPoints: [WeightTrendPoint] {
        guard let cutoff = weightRange.cutoffDate else { return snapshot.trendPoints }
        return snapshot.trendPoints.filter { $0.date >= cutoff }
    }

    private func bootstrapProgressLoop(_ snapshot: ProgressSnapshot) {
        if revisions.isEmpty {
            modelContext.insert(ProgressEngine.makeInitialRevision(profile: profile.snapshot))
        }
        if let review = WeeklyReviewEngine.reviewIfDue(
            snapshot: snapshot,
            profile: profile.snapshot,
            reviews: reviews
        ) {
            modelContext.insert(review)
        }
        awardGoalMilestones()
        persistProgressScore(snapshot)
    }

    private func persistProgressScore(_ snapshot: ProgressSnapshot) {
        do {
            try ProgressScoreRecorder.upsert(
                snapshot: snapshot,
                profile: profile.snapshot,
                revisions: revisions,
                modelContext: modelContext
            )
        } catch {
            assertionFailure("Unable to persist progress score: \(error)")
        }
    }

    private func awardGoalMilestones() {
        let milestones = [(0.25, 25), (0.5, 35), (0.75, 50), (1.0, 100)]
        for (threshold, points) in milestones where snapshot.combinedProgress >= threshold {
            let legacyKey = "goal-\(Int(threshold * 100))"
            let key = "goal-score-v2-\(Int(threshold * 100))"
            if !achievements.contains(where: { $0.key == key || $0.key == legacyKey }) {
                modelContext.insert(ProgressAchievement(key: key, points: points))
            }
        }
    }

    private func apply(_ review: WeeklyProgressReview) {
        let active = ProgressEngine.activeRevision(on: .now, revisions: revisions)
            ?? ProgressEngine.makeInitialRevision(profile: profile.snapshot)
        if !revisions.contains(where: { $0.id == active.id }) {
            modelContext.insert(active)
        }
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: .now)) ?? .now
        let revision = WeeklyReviewEngine.appliedRevision(
            from: review,
            activeRevision: active,
            profile: profile.snapshot,
            effectiveDate: tomorrow
        )
        modelContext.insert(revision)
        review.decide(.applied, revisionID: revision.id)
        feedbackTrigger += 1
    }

    private func saveWeight() {
        guard let value = Double(weightInput), value > 0 else { return }
        modelContext.insert(WeightLog(weightPounds: value))
        profile.currentWeightPounds = value
        weightInput = ""
        feedbackTrigger += 1
    }

    private func weeklyRateText(_ value: Double?) -> String {
        guard let value else { return "—" }
        return signed(value) + " lb/wk"
    }

    private func signed(_ value: Double) -> String {
        (value >= 0 ? "+" : "") + value.formatted(.number.precision(.fractionLength(0...1)))
    }

    private func signed(_ value: Int) -> String {
        (value >= 0 ? "+" : "") + value.formatted()
    }

    private func compactVolume(_ value: Double) -> String {
        if value >= 1_000 {
            return (value / 1_000).formatted(.number.precision(.fractionLength(0...1))) + "K lb"
        }
        return value.formatted(.number.precision(.fractionLength(0))) + " lb"
    }

    private func progressionIcon(_ kind: ProgressionSuggestion.Kind) -> String {
        switch kind {
        case .establishBaseline: "scope"
        case .addLoad: "arrow.up.circle.fill"
        case .addReps: "plus.circle.fill"
        case .repeatLoad: "equal.circle.fill"
        case .deload: "arrow.down.circle.fill"
        }
    }

    private func sectionHeader(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.title3.weight(.bold))
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

struct AppleHealthConnectionScreen: View {
    var body: some View {
        ScrollView {
            AppleHealthConnectionSection()
                .padding(16)
        }
        .reconScreenBackground()
        .navigationTitle("Apple Health")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct AppleHealthConnectionSection: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL
    @Query private var connections: [AppleHealthConnection]
    @Query(sort: \DailyActivitySummary.date, order: .reverse) private var summaries: [DailyActivitySummary]
    @Query private var healthWorkouts: [HealthWorkoutRecord]

    @State private var isWorking = false
    @State private var message: String?
    @State private var showsDisconnectConfirmation = false

    let isOnboarding: Bool

    init(isOnboarding: Bool = false) {
        self.isOnboarding = isOnboarding
    }

    private var connection: AppleHealthConnection? { connections.first }
    private var appleSummaries: [DailyActivitySummary] {
        summaries.filter { $0.source == .appleHealth }
    }
    private var isConnected: Bool { connection?.isEnabled == true }

    var body: some View {
        Group {
            if isOnboarding {
                onboardingContent
            } else {
                detailContent
            }
        }
        .task {
            await refreshIfNeeded()
        }
        .confirmationDialog("Stop syncing with Apple Health?", isPresented: $showsDisconnectConfirmation, titleVisibility: .visible) {
            Button("Stop Syncing and Delete Local Summaries", role: .destructive) {
                disconnect()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Recon will stop refreshing and remove its local daily summaries. You can separately change Recon’s access in the Apple Health app or Settings.")
        }
    }

    private var onboardingContent: some View {
        VStack(spacing: 18) {
            AppleHealthBrandIcon(size: 72)

            Text("Steps and workouts.")
                .font(.headline)

            if isConnected {
                Label("Connected", systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .foregroundStyle(.green)

                Button("Manage access") {
                    openAppSettings()
                }
                .font(.footnote.weight(.bold))
                .buttonStyle(.plain)
            } else {
                if let message {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }

                connectButton
            }

            Text("Optional · Read-only")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 14)
    }

    private var detailContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                AppleHealthBrandIcon(size: 52)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Apple Health")
                        .font(.title3.weight(.bold))
                    HStack(spacing: 6) {
                        Circle()
                            .fill(isConnected ? Color.green : Color.secondary)
                            .frame(width: 7, height: 7)
                        Text(statusTitle)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                if isConnected {
                    Button {
                        Task { await refresh() }
                    } label: {
                        if isWorking {
                            ProgressView()
                                .controlSize(.small)
                                .frame(width: 40, height: 40)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .frame(width: 40, height: 40)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(isWorking)
                    .accessibilityLabel("Refresh Apple Health")
                }
            }

            Text("Import steps and recognize completed workouts.")
                .font(.caption)
                .foregroundStyle(.secondary)

            if isConnected {
                healthMetrics

                if let lastSync = connection?.lastSuccessfulSyncAt {
                    Text("Last refreshed \(lastSync.formatted(.relative(presentation: .named)))")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                if let message {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 18) {
                    Button {
                        openAppSettings()
                    } label: {
                        Label("Manage Access", systemImage: "gearshape")
                    }
                    Button(role: .destructive) {
                        showsDisconnectConfirmation = true
                    } label: {
                        Text("Stop Syncing")
                    }
                }
                .font(.caption.weight(.bold))
                .buttonStyle(.plain)
            } else {
                if let message {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                connectButton
            }
        }
        .padding(.vertical, 14)
        .overlay(alignment: .top) { Divider() }
        .overlay(alignment: .bottom) { Divider() }
    }

    private var connectButton: some View {
        Button {
            Task { await connect() }
        } label: {
            HStack(spacing: 10) {
                if isWorking {
                    ProgressView()
                        .tint(ReconTheme.canvas)
                }
                Text(isWorking ? "Connecting..." : "Connect to Apple Health")
                    .font(.headline)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.roundedRectangle(radius: 8))
        .controlSize(.large)
        .tint(ReconTheme.warmWhite)
        .foregroundStyle(ReconTheme.canvas)
        .disabled(isWorking)
    }

    private var healthMetrics: some View {
        HStack(spacing: 12) {
            HealthMetricValue(title: "TODAY STEPS", value: todaySteps)
            HealthMetricValue(title: "7D WORKOUTS", value: sevenDayWorkoutCount)
        }
    }

    private var statusTitle: String {
        guard isConnected else { return "Not connected" }
        if connection?.lastSuccessfulSyncAt == nil { return "Connected, waiting to sync" }
        if appleSummaries.isEmpty
            && healthWorkouts.isEmpty {
            return "Connected, no recent data"
        }
        if connection?.failedMetrics.isEmpty == false { return "Connected with limited data" }
        return "Connected"
    }

    private var todaySteps: String {
        guard let today = appleSummaries.first(where: { Calendar.current.isDateInToday($0.date) && $0.hasStepData }) else { return "—" }
        return today.steps.formatted()
    }

    private var sevenDayWorkoutCount: String {
        let start = Calendar.current.date(byAdding: .day, value: -6, to: Calendar.current.startOfDay(for: .now)) ?? .now
        return healthWorkouts.filter { $0.startDate >= start }.count.formatted()
    }

    @MainActor
    private func connect() async {
        isWorking = true
        defer { isWorking = false }
        let service = AppleHealthDataService()
        guard service.isAvailable else {
            message = "Apple Health is unavailable on this device. Recon activity can still be tracked from completed workouts."
            return
        }

        let record = connection ?? AppleHealthConnection()
        if connection == nil { modelContext.insert(record) }
        do {
            let result = try await AppleHealthSyncCoordinator.connect(
                connection: record,
                existingSummaries: summaries,
                modelContext: modelContext,
                service: service
            )
            message = syncMessage(result)
        } catch {
            if record.isEnabled {
                message = "Connected. Apple Health didn’t return readable records yet. You can manage access in Settings and refresh later."
            } else {
                message = "Apple Health couldn’t start the connection. Try again, or check Recon’s Health access in Settings."
            }
        }
    }

    @MainActor
    private func refresh() async {
        guard let connection, connection.isEnabled else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            let result = try await AppleHealthSyncCoordinator.sync(
                connection: connection,
                existingSummaries: summaries,
                modelContext: modelContext,
                service: AppleHealthDataService()
            )
            message = syncMessage(result)
        } catch {
            message = "Apple Health didn’t return new activity. Existing on-device totals are unchanged."
        }
    }

    @MainActor
    private func refreshIfNeeded() async {
        guard let connection, AppleHealthSyncCoordinator.shouldAutoRefresh(connection) else { return }
        await refresh()
    }

    private func disconnect() {
        guard let connection else { return }
        do {
            try AppleHealthSyncCoordinator.disconnect(
                connection: connection,
                summaries: summaries,
                modelContext: modelContext
            )
            message = "Syncing stopped. Recon workout activity remains available."
        } catch {
            message = "Recon couldn’t remove its local daily summaries. Try again."
        }
    }

    private func syncMessage(_ result: HealthSyncResult) -> String {
        let importedCount = result.values.count + result.workouts.count + result.recovery.count
        if importedCount == 0 {
            return "Connected. No readable records were returned. There may be no recent data, or access may be limited."
        }
        if result.isPartial {
            return "Synced \(importedCount) records. \(result.failedMetrics.count) categories were unavailable; readable categories are current."
        }
        return "Synced \(importedCount) Apple Health records."
    }

    private func openAppSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }
}

private struct HealthMetricValue: View {
    var title: String
    var value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(value)
                .font(.subheadline.monospacedDigit().weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private enum WeightChartRange: String, CaseIterable, Identifiable {
    case fourWeeks
    case twelveWeeks
    case all

    var id: String { rawValue }
    var title: String {
        switch self {
        case .fourWeeks: "4W"
        case .twelveWeeks: "12W"
        case .all: "ALL"
        }
    }

    var cutoffDate: Date? {
        switch self {
        case .fourWeeks: Calendar.current.date(byAdding: .day, value: -27, to: .now)
        case .twelveWeeks: Calendar.current.date(byAdding: .day, value: -83, to: .now)
        case .all: nil
        }
    }
}

private struct ProgressOutcomeRing: View {
    var snapshot: ProgressSnapshot

    private var ringColor: Color {
        ReconTheme.progressColor(snapshot.combinedProgress)
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.1), lineWidth: 18)
            Circle()
                .trim(from: 0, to: min(max(snapshot.combinedProgress, 0), 1))
                .stroke(
                    ringColor,
                    style: StrokeStyle(lineWidth: 18, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .shadow(color: ringColor.opacity(0.32), radius: 8)
                .animation(.spring(response: 0.7, dampingFraction: 0.82), value: snapshot.combinedProgress)
            VStack(spacing: 2) {
                Text(snapshot.combinedProgress, format: .percent.precision(.fractionLength(0)))
                    .font(ReconTypography.heroNumber)
                    .monospacedDigit()
                Text(snapshot.scoreIsProvisional ? "PROVISIONAL" : "TO GOAL")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 176, height: 176)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(snapshot.scoreIsProvisional ? "Provisional progress to goal" : "Progress to goal")
        .accessibilityValue(snapshot.combinedProgress.formatted(.percent.precision(.fractionLength(0))))
    }
}

private struct ScoreContributionRow: View {
    var title: String
    var value: Double
    var weight: Double
    var icon: String

    private var contribution: Double {
        min(max(value, 0), 1) * weight
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(ReconTheme.accentBright)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text("\(Int((contribution * 100).rounded())) of \(Int((weight * 100).rounded())) points")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Spacer()
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.08))
                    Capsule()
                        .fill(ReconTheme.accentBright)
                        .frame(width: proxy.size.width * min(max(value, 0), 1))
                }
            }
            .frame(width: 82, height: 8)
        }
        .frame(minHeight: 40)
        .accessibilityElement(children: .combine)
    }
}

private struct OutcomeMetric: View {
    var title: String
    var value: String
    var alignment: HorizontalAlignment = .leading

    var body: some View {
        VStack(alignment: alignment, spacing: 3) {
            Text(title)
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.monospacedDigit().weight(.bold))
                .foregroundStyle(ReconTheme.warmWhite)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        }
    }
}

private struct AdherenceRow: View {
    var title: String
    var value: Double?
    var icon: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(value == nil ? Color.secondary : ReconTheme.accentBright)
                .frame(width: 24)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .frame(width: 98, alignment: .leading)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.08))
                    Capsule()
                        .fill(ReconTheme.accentBright)
                        .frame(width: proxy.size.width * min(max(value ?? 0, 0), 1))
                }
            }
            .frame(height: 8)
            Text(value?.formatted(.percent.precision(.fractionLength(0))) ?? "—")
                .font(.caption.monospacedDigit().weight(.bold))
                .foregroundStyle(.secondary)
                .frame(width: 38, alignment: .trailing)
        }
        .frame(minHeight: 32)
    }
}

private struct ProgressEmptyState: View {
    var icon: String
    var title: String
    var detail: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(ReconTheme.accentBright)
                .frame(width: 42)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.bold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 18)
    }
}
