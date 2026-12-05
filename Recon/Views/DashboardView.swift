import SwiftData
import SwiftUI
import UIKit

struct DashboardView: View {
    @Bindable var profile: UserProfile
    var openFood: () -> Void

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \FoodEntry.date, order: .reverse) private var foodEntries: [FoodEntry]
    @Query(sort: \WorkoutCompletion.completedAt, order: .reverse) private var completions: [WorkoutCompletion]
    @Query(sort: \WeightLog.date, order: .reverse) private var weightLogs: [WeightLog]
    @Query(sort: \BodyProgressPhoto.date, order: .reverse) private var progressPhotos: [BodyProgressPhoto]
    @Query(sort: \BodyProgressCheckIn.date, order: .reverse) private var bodyCheckIns: [BodyProgressCheckIn]
    @Query(sort: \NutritionDayLog.date, order: .reverse) private var nutritionDays: [NutritionDayLog]
    @Query(sort: \DailyActivitySummary.date, order: .reverse) private var activity: [DailyActivitySummary]
    @Query(sort: \PlanRevision.effectiveDate, order: .reverse) private var revisions: [PlanRevision]
    @Query(sort: \WorkoutSessionLog.date, order: .reverse) private var workoutSessions: [WorkoutSessionLog]
    @Query private var exerciseLogs: [ExercisePerformanceLog]
    @Query private var setLogs: [WorkoutSetLog]
    @Query(sort: \TrainingPlanAdjustment.createdAt, order: .reverse) private var trainingAdjustments: [TrainingPlanAdjustment]
    @Query(sort: \HealthWorkoutRecord.startDate, order: .reverse) private var healthWorkouts: [HealthWorkoutRecord]
    @Query private var achievements: [ProgressAchievement]
    @Query(sort: \WorkoutProgramRecord.effectiveDate, order: .reverse) private var workoutPrograms: [WorkoutProgramRecord]

    @State private var weightInput = ""
    @State private var showsWorkout = ProcessInfo.processInfo.arguments.contains("-reconWorkout")
    @State private var selectedWorkoutDate: Date?
    @State private var showsSettings = false
    @State private var showsHealthConnection = ProcessInfo.processInfo.arguments.contains("-reconHealth")
    @State private var interactionFeedback = 0
    @State private var showsProgress = ProcessInfo.processInfo.arguments.contains { argument in
        ["-reconProgress", "-reconProgressWeight", "-reconProgressTraining", "-reconBodyProgress"].contains(argument)
    }
    @State private var progressInitialTab: ProgressHubTab = {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-reconProgressWeight") { return .weight }
        if arguments.contains("-reconProgressTraining") { return .training }
        if arguments.contains("-reconBodyProgress") { return .body }
        return .overview
    }()

    private var plan: CutBulkPlan {
        NutritionCalculator.plan(for: profile.snapshot)
    }

    private var effectiveTrainingProfile: ProfileSnapshot {
        TrainingAdaptationEngine.effectiveProfile(
            base: profile.snapshot,
            adjustments: trainingAdjustments,
            on: .now
        )
    }

    private var prescription: WorkoutPrescription {
        WorkoutPlanner.prescription(
            profile: effectiveTrainingProfile,
            context: trainingContext,
            program: activeWorkoutProgram
        )
    }

    private var activeWorkoutProgram: GeneratedWorkoutProgram? {
        workoutPrograms.first { $0.profileID == profile.id && $0.isActive }?.program
    }

    private var trainingContext: TrainingAdaptationContext {
        WorkoutPlanner.adaptationContext(from: activity)
    }

    private var featuredWorkout: HomeWorkoutPreview {
        let today = Calendar.current.startOfDay(for: .now)
        if prescription.items.contains(where: \.supportsSetLogging) {
            return HomeWorkoutPreview(date: today, prescription: prescription, isToday: true)
        }

        for offset in 1...7 {
            guard let date = Calendar.current.date(byAdding: .day, value: offset, to: today) else { continue }
            let candidate = WorkoutPlanner.prescription(
                for: date,
                profile: trainingProfile(on: date),
                context: trainingContext,
                program: activeWorkoutProgram
            )
            if candidate.items.contains(where: \.supportsSetLogging) {
                return HomeWorkoutPreview(date: date, prescription: candidate, isToday: false)
            }
        }

        return HomeWorkoutPreview(date: today, prescription: prescription, isToday: true)
    }

    private var workoutPreviewDate: Date {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-reconWorkoutPreviousGym") {
            return (0...1).lazy.compactMap { offset in
                Calendar.current.date(byAdding: .day, value: -offset, to: Date.now)
            }.first { date in
                WorkoutPlanner.prescription(
                    for: date,
                    profile: trainingProfile(on: date),
                    context: trainingContext,
                    program: activeWorkoutProgram
                ).items.contains(where: \.supportsSetLogging)
            } ?? .now
        }
        guard arguments.contains("-reconSetLogger") || arguments.contains("-reconWorkoutNextGym") else { return .now }
        return (0...7).lazy.compactMap { offset in
            Calendar.current.date(byAdding: .day, value: offset, to: Date.now)
        }.first { date in
            WorkoutPlanner.prescription(
                for: date,
                profile: trainingProfile(on: date),
                context: trainingContext,
                program: activeWorkoutProgram
            ).items.contains(where: \.supportsSetLogging)
        } ?? .now
    }

    private var resumableSession: WorkoutSessionLog? {
        workoutSessions.first {
            $0.completedAt == nil && WorkoutLoggingWindow.contains($0.date)
        }
    }

    private var todayResumableSession: WorkoutSessionLog? {
        resumableSession.flatMap { Calendar.current.isDateInToday($0.date) ? $0 : nil }
    }

    private var catchUpWorkout: HomeWorkoutPreview? {
        let calendar = Calendar.current
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: .now)) else { return nil }
        let candidate = workoutPreview(on: yesterday)
        let strengthItems = candidate.prescription.items.filter(\.supportsSetLogging)
        guard !strengthItems.isEmpty, !workoutIsComplete(candidate) else { return nil }
        return candidate
    }

    private var trainingProposal: TrainingAdaptationProposal? {
        TrainingAdaptationEngine.proposal(
            profile: effectiveTrainingProfile,
            sessions: workoutSessions,
            completions: completions,
            existingAdjustments: trainingAdjustments
        )
    }

    private var unifiedProgress: Double {
        progressSnapshot.combinedProgress
    }

    private var progressSnapshot: ProgressSnapshot {
        ProgressEngine.snapshot(
            profile: profile.snapshot,
            weightLogs: weightLogs,
            foodEntries: foodEntries,
            nutritionDays: nutritionDays,
            completions: completions,
            activity: activity,
            revisions: revisions,
            sessions: workoutSessions,
            exerciseLogs: exerciseLogs,
            setLogs: setLogs,
            healthWorkouts: healthWorkouts,
            workoutProgram: activeWorkoutProgram
        )
    }

    private var engagement: EngagementSnapshot {
        EngagementPlanner.snapshot(
            foodEntries: foodEntries,
            completions: completions,
            weightLogs: weightLogs,
            prescription: prescription,
            profile: profile.snapshot,
            achievements: achievements
        )
    }

    private var poundsRemaining: Double {
        unifiedProgress >= 1 ? 0 : abs(plan.timeline.targetWeightPounds - (progressSnapshot.trendWeightPounds ?? profile.currentWeightPounds))
    }

    private var goalStatus: String {
        unifiedProgress >= 1 ? "Goal reached" : progressSnapshot.scoreHeadline
    }

    private var bodyAnalysis: BodyProgressAnalysis {
        BodyProgressAnalyzer.analyze(
            checkIns: bodyCheckIns,
            photos: progressPhotos,
            completions: completions
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    homeHeader
                    goalCard
                    todayPlanSection
                    nextActionSection
                    if let trainingProposal {
                        trainingAdaptationSection(trainingProposal)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 6)
            }
            .reconScreenBackground()
            .scrollIndicators(.hidden)
            .safeAreaPadding(.bottom, 88)
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showsSettings) {
                MoreView(profile: profile)
            }
            .sheet(isPresented: $showsProgress) {
                ProgressScreen(profile: profile, initialTab: progressInitialTab)
            }
            .sheet(isPresented: $showsHealthConnection) {
                NavigationStack {
                    AppleHealthConnectionScreen()
                }
            }
            .fullScreenCover(isPresented: $showsWorkout) {
                WorkoutView(profile: profile, date: selectedWorkoutDate ?? workoutPreviewDate, showsCloseButton: true)
            }
            .sensoryFeedback(.impact(weight: .medium), trigger: interactionFeedback)
            .task {
                persistProgressScore(progressSnapshot)
            }
            .onChange(of: progressSnapshot) { _, updated in
                persistProgressScore(updated)
            }
        }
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

    private var homeHeader: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("WEEK \(planWeekNumber)")
                    .font(.caption.weight(.black))
                    .foregroundStyle(ReconTheme.accentBright)
                Text(Date.now, format: .dateTime.weekday(.wide).month(.abbreviated).day())
                    .font(.title2.weight(.bold))
                    .foregroundStyle(ReconTheme.warmWhite)
            }

            Spacer(minLength: 12)

            Label("\(engagement.streakDays)", systemImage: "flame.fill")
                .font(.subheadline.monospacedDigit().weight(.bold))
                .foregroundStyle(engagement.streakDays > 0 ? ReconTheme.accentBright : .secondary)

            Button {
                showsSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(ReconTheme.warmWhite)
                    .frame(width: 40, height: 40)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
        }
        .frame(minHeight: 44)
    }

    private var planWeekNumber: Int {
        max((elapsedPlanDays / 7) + 1, 1)
    }

    private var goalCard: some View {
        HStack(spacing: 18) {
            Button {
                progressInitialTab = .overview
                showsProgress = true
                interactionFeedback += 1
            } label: {
                GoalProgressRing(
                    progress: unifiedProgress,
                    label: progressSnapshot.scoreIsProvisional ? "PROVISIONAL" : "TO GOAL",
                    diameter: 104
                )
            }
            .buttonStyle(.plain)
            .accessibilityHint("Open progress details")

            VStack(alignment: .leading, spacing: 7) {
                Text("YOUR \(profile.snapshot.goal.title.uppercased())")
                    .font(.caption2.weight(.black))
                    .foregroundStyle(.secondary)

                Text(goalStatus)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(ReconTheme.warmWhite)
                    .lineLimit(2)

                Text(!plan.timeline.hasWeightChangeProjection ? "Maintain weight and progress your training" : (unifiedProgress >= 1 ? "Target reached" : "\(poundsRemaining.formatted(.number.precision(.fractionLength(0...1)))) lb left · estimated \(plan.timeline.estimatedCompletionDate.formatted(.dateTime.month(.abbreviated).day()))"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(unifiedProgress >= 1 ? ReconTheme.success : Color.secondary)

                Text("Started \(profile.snapshot.planStartDate.formatted(.dateTime.month(.abbreviated).day()))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }

    private var elapsedPlanDays: Int {
        max(Calendar.current.dateComponents([.day], from: profile.snapshot.planStartDate, to: .now).day ?? 0, 0)
    }

    private var bodyProgressSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Body progress")
                        .font(.system(size: 24, weight: .bold))
                    Text("Photos, measurements, and training coverage")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    interactionFeedback += 1
                    progressInitialTab = .body
                    showsProgress = true
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(ReconTheme.warmWhite)
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open body progress")
            }

            HStack(spacing: 18) {
                BodyProgressMap(coverage: bodyAnalysis.muscleCoverage, caption: "28-day training")
                    .frame(width: 178)

                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(bodyAnalysis.checkInCount)")
                            .font(.system(size: 30, weight: .bold))
                            .contentTransition(.numericText())
                        Text(bodyAnalysis.checkInCount == 1 ? "CHECK-IN" : "CHECK-INS")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.secondary)
                    }

                    Label(
                        bodyAnalysis.isCheckInDue ? "Baseline due" : nextCheckInLabel,
                        systemImage: bodyAnalysis.isCheckInDue ? "camera.fill" : "calendar.badge.checkmark"
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(bodyAnalysis.isCheckInDue ? ReconTheme.accentBright : .secondary)

                    if let weightChange = bodyAnalysis.weightChangePounds {
                        Text("\(weightChange >= 0 ? "+" : "")\(weightChange.formatted(.number.precision(.fractionLength(0...1)))) lb since baseline")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture {
            interactionFeedback += 1
            progressInitialTab = .body
            showsProgress = true
        }
    }

    private var weeklyExecutionSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("This week")
                        .font(.system(size: 24, weight: .bold))
                    Text("Execution contributes 45% of your progress-to-goal score.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    progressInitialTab = .overview
                    showsProgress = true
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.bold))
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open weekly progress")
            }

            HomeExecutionRow(title: "Nutrition", value: progressSnapshot.executionBreakdown.nutrition, icon: "fork.knife")
            HomeExecutionRow(title: "Training", value: progressSnapshot.executionBreakdown.training, icon: "figure.strengthtraining.traditional")
            HomeExecutionRow(title: "Activity", value: progressSnapshot.executionBreakdown.activity, icon: "figure.walk")
            HomeExecutionRow(title: "Weigh-ins", value: progressSnapshot.executionBreakdown.weighIns, icon: "scalemass")
        }
        .padding(.vertical, 4)
    }

    private var todayNutritionTarget: MacroTarget {
        NutritionCalculator.target(for: profile.snapshot).macros
    }

    private var todayFoodTotals: DailyMacroTotals {
        foodEntries
            .filter { Calendar.current.isDateInToday($0.date) }
            .reduce(.zero) { totals, entry in
                DailyMacroTotals(
                    calories: totals.calories + entry.calories,
                    proteinGrams: totals.proteinGrams + entry.proteinGrams,
                    carbsGrams: totals.carbsGrams + entry.carbsGrams,
                    fatGrams: totals.fatGrams + entry.fatGrams
                )
            }
    }

    private var todayPlanSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Today's plan")
                    .font(ReconTypography.sectionTitle)
                Spacer()
                Text(Date.now, format: .dateTime.weekday(.wide).month(.abbreviated).day())
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            trainingObjectiveRow
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(ReconTheme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            HStack(spacing: 10) {
                nutritionTargetTile
                activityTargetTile
            }
        }
    }

    private var nutritionTargetTile: some View {
        let target = todayNutritionTarget
        let totals = todayFoodTotals
        let caloriesLeft = target.calories - totals.calories
        let proteinLeft = max(target.proteinGrams - Int(totals.proteinGrams.rounded()), 0)
        return HomeTargetTile(
            icon: "fork.knife",
            title: "Food",
            value: "\(abs(caloriesLeft).formatted()) cal",
            detail: caloriesLeft >= 0 ? "left · \(proteinLeft)g protein" : "over target"
        ) {
            openFood()
        }
    }

    private var activityTargetTile: some View {
        let target = max(prescription.dailyStepTarget, 1)
        let summary = activity.first { Calendar.current.isDateInToday($0.date) && $0.hasStepData }
        return HomeTargetTile(
            icon: "figure.walk",
            title: "Steps",
            value: summary.map { $0.steps.formatted() } ?? "—",
            detail: summary == nil ? "Connect Health" : "of \(target.formatted())"
        ) {
            interactionFeedback += 1
            if summary == nil {
                showsHealthConnection = true
            }
        }
    }

    private var nutritionBudgetSection: some View {
        let target = todayNutritionTarget
        let totals = todayFoodTotals
        let caloriesLeft = target.calories - totals.calories
        let proteinLeft = max(target.proteinGrams - Int(totals.proteinGrams.rounded()), 0)
        let isFinished = nutritionDays.first(where: { Calendar.current.isDateInToday($0.date) })?.status == .finished
        let status: HomeObjectiveStatus = isFinished ? .complete : (totals.calories > 0 ? .active : .pending)
        return Button {
            openFood()
        } label: {
            HomeObjectiveRow(
                icon: "fork.knife",
                title: "Nutrition",
                detail: "\(abs(caloriesLeft).formatted()) cal \(caloriesLeft >= 0 ? "left" : "over") · \(proteinLeft)g protein left",
                status: status
            )
        }
        .buttonStyle(.plain)
        .accessibilityHint("Open food log")
    }

    @ViewBuilder
    private var nextActionSection: some View {
        let uniqueWeighInDays = Set(weightLogs.map { Calendar.current.startOfDay(for: $0.date) }).count
        let strengthItems = prescription.items.filter(\.supportsSetLogging)
        let completedStrengthIDs = Set(
            completions
                .filter { $0.status == .done && Calendar.current.isDateInToday($0.date) }
                .map(\.itemID)
        )
        let workoutIsComplete = !strengthItems.isEmpty && strengthItems.allSatisfy { completedStrengthIDs.contains($0.id) }
        let targetSteps = max(prescription.dailyStepTarget, 1)
        let activitySummary = activity.first { Calendar.current.isDateInToday($0.date) && $0.hasStepData }
        let stepsAreComplete = (activitySummary?.steps ?? 0) >= targetSteps || completions.contains {
            $0.status == .done && $0.itemID == "steps" && Calendar.current.isDateInToday($0.date)
        }

        if let resumableSession {
            let workout = workoutPreview(on: resumableSession.date)
            NextActionButton(
                title: "Resume workout",
                detail: "\(workout.prescription.title) · session is still running",
                icon: "play.fill"
            ) {
                openWorkout(workout)
            }
        } else if !strengthItems.isEmpty && !workoutIsComplete {
            NextActionButton(title: "Start today's workout", detail: "\(prescription.title) · \(prescription.plannedSessionMinutes) minutes", icon: "dumbbell.fill") {
                openWorkout(HomeWorkoutPreview(date: .now, prescription: prescription, isToday: true))
            }
        } else if let catchUpWorkout {
            NextActionButton(
                title: "Log yesterday's workout",
                detail: "\(catchUpWorkout.prescription.title) · logging closes tonight",
                icon: "clock.arrow.circlepath"
            ) {
                openWorkout(catchUpWorkout)
            }
        } else if uniqueWeighInDays < 3 {
            VStack(alignment: .leading, spacing: 8) {
                Text("Next action")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                weightCheckIn
            }
        } else if todayFoodTotals.calories == 0 {
            NextActionButton(title: "Log your first food", detail: "Start today's calorie and protein record.", icon: "fork.knife") {
                openFood()
            }
        } else if nutritionDays.first(where: { Calendar.current.isDateInToday($0.date) })?.status != .finished {
            NextActionButton(title: "Finish today's food log", detail: "Confirm the day when your entries are complete.", icon: "checkmark.circle") {
                openFood()
            }
        } else if !stepsAreComplete {
            NextActionButton(title: "Complete today's activity", detail: "Move toward your \(targetSteps.formatted())-step target.", icon: "figure.walk") {
                interactionFeedback += 1
                if activitySummary == nil {
                    showsHealthConnection = true
                }
            }
        } else {
            NextActionButton(title: "Review your pace", detail: "See what is moving your goal forward this week.", icon: "chart.line.uptrend.xyaxis") {
                progressInitialTab = .overview
                showsProgress = true
            }
        }
    }

    private var nextCheckInLabel: String {
        guard let nextDate = bodyAnalysis.nextRecommendedCheckInDate else { return "Add baseline" }
        return "Next \(nextDate.formatted(.dateTime.month(.abbreviated).day()))"
    }

    private var trainingObjectiveRow: some View {
        let today = Calendar.current.startOfDay(for: .now)
        let workout = HomeWorkoutPreview(date: today, prescription: prescription, isToday: true)
        let strengthItems = prescription.items.filter(\.supportsSetLogging)
        let completedIDs = Set(
            completions
                .filter { $0.status == .done && DateHelpers.isSameDay($0.date, today) }
                .map(\.itemID)
        )
        let completedCount = strengthItems.filter { completedIDs.contains($0.id) }.count
        let isComplete = !strengthItems.isEmpty && completedCount == strengthItems.count
        let totalMinutes = prescription.plannedSessionMinutes > 0
            ? prescription.plannedSessionMinutes
            : prescription.items.reduce(0) { $0 + $1.estimatedMinutes }

        return Button {
            openWorkout(workout)
        } label: {
            if strengthItems.isEmpty {
                HomeObjectiveRow(
                    icon: "moon.fill",
                    title: "Rest day",
                    detail: nextStrengthDetail,
                    status: .rest
                )
            } else {
                HomeObjectiveRow(
                    icon: "dumbbell.fill",
                    title: prescription.title,
                    detail: todayResumableSession.map { _ in "Resume · \(completedCount) of \(strengthItems.count) exercises" }
                        ?? "\(totalMinutes) min · \(completedCount) of \(strengthItems.count) exercises",
                    status: isComplete ? .complete : .active,
                    timerStart: todayResumableSession?.startedAt
                )
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Open today's training plan")
    }

    private var nextStrengthDetail: String {
        let next = featuredWorkout
        guard !next.isToday else { return "Recover and keep movement easy" }
        return "Next lift \(next.date.formatted(.dateTime.weekday(.wide)))"
    }

    private var activityObjectiveRow: some View {
        let target = max(prescription.dailyStepTarget, 1)
        let summary = activity.first { Calendar.current.isDateInToday($0.date) && $0.hasStepData }
        let manualCompletion = completions.contains {
            $0.status == .done && $0.itemID == "steps" && Calendar.current.isDateInToday($0.date)
        }
        let currentSteps = summary?.steps ?? 0
        let isComplete = manualCompletion || currentSteps >= target
        let status: HomeObjectiveStatus = isComplete ? .complete : (summary == nil ? .missing : .active)
        let detail = summary == nil
            ? "\(target.formatted()) steps · Connect Apple Health"
            : "\(currentSteps.formatted()) of \(target.formatted()) steps"

        return Button {
            interactionFeedback += 1
            if summary == nil {
                showsHealthConnection = true
            }
        } label: {
            HomeObjectiveRow(
                icon: "figure.walk",
                title: "Activity",
                detail: detail,
                status: status
            )
        }
        .buttonStyle(.plain)
        .accessibilityHint(summary == nil ? "Connect Apple Health" : "Open today's activity plan")
    }

    private func openWorkout(_ workout: HomeWorkoutPreview) {
        interactionFeedback += 1
        selectedWorkoutDate = workout.date
        showsWorkout = true
    }

    private func trainingProfile(on date: Date) -> ProfileSnapshot {
        TrainingAdaptationEngine.effectiveProfile(
            base: profile.snapshot,
            adjustments: trainingAdjustments,
            on: date
        )
    }

    private func workoutPreview(on date: Date) -> HomeWorkoutPreview {
        HomeWorkoutPreview(
            date: date,
            prescription: WorkoutPlanner.prescription(
                for: date,
                profile: trainingProfile(on: date),
                context: WorkoutPlanner.adaptationContext(from: activity, on: date),
                program: activeWorkoutProgram
            ),
            isToday: Calendar.current.isDateInToday(date)
        )
    }

    private func workoutIsComplete(_ workout: HomeWorkoutPreview) -> Bool {
        let strengthIDs = Set(workout.prescription.items.filter(\.supportsSetLogging).map(\.id))
        guard !strengthIDs.isEmpty else { return false }
        let doneIDs = Set(completions.filter {
            $0.status == .done && DateHelpers.isSameDay($0.date, workout.date)
        }.map(\.itemID))
        return strengthIDs.isSubset(of: doneIDs)
    }

    private func trainingAdaptationSection(_ proposal: TrainingAdaptationProposal) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Coach review", systemImage: "slider.horizontal.3")
                .font(.caption.weight(.bold))
                .foregroundStyle(ReconTheme.accentBright)
                .textCase(.uppercase)
            Text(proposal.title)
                .font(ReconTypography.sectionTitle)
            Text(proposal.evidence)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(proposal.proposedChange)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ReconTheme.warmWhite)

            HStack(spacing: 10) {
                Button("Not now") {
                    decide(proposal, as: .dismissed)
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, minHeight: 44)
                .overlay { RoundedRectangle(cornerRadius: 8).stroke(ReconTheme.stroke) }

                Button("Use this plan") {
                    decide(proposal, as: .accepted)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(ReconTheme.accent, in: RoundedRectangle(cornerRadius: 8))
            }
            .font(.subheadline.weight(.bold))
        }
        .padding(.vertical, 4)
    }

    private func decide(_ proposal: TrainingAdaptationProposal, as decision: TrainingAdjustmentDecision) {
        let effectiveDate = Calendar.current.date(
            byAdding: .day,
            value: 1,
            to: Calendar.current.startOfDay(for: .now)
        ) ?? .now
        modelContext.insert(
            TrainingPlanAdjustment(
                signature: proposal.signature,
                effectiveDate: effectiveDate,
                kind: proposal.kind,
                decision: decision,
                title: proposal.title,
                evidence: proposal.evidence,
                proposedChange: proposal.proposedChange,
                currentSessionMinutes: proposal.currentSessionMinutes,
                proposedSessionMinutes: proposal.proposedSessionMinutes,
                fromWeekday: proposal.fromWeekday,
                toWeekday: proposal.toWeekday
            )
        )
        if decision == .accepted {
            let futureProfile = TrainingAdaptationEngine.applying(proposal, to: profile.snapshot)
            let revision = ProgressEngine.makeInitialRevision(profile: futureProfile, on: effectiveDate)
            revision.effectiveDate = effectiveDate
            revision.sourceRaw = PlanRevisionSource.weeklyReview.rawValue
            revision.rationale = proposal.title
            modelContext.insert(revision)
        }
        try? modelContext.save()
        interactionFeedback += 1
    }

    private var weightCheckIn: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Weight check-in")
                        .font(.headline)
                    if let latest = weightLogs.first {
                        Text("Last logged \(latest.date, style: .relative)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Log consistently to measure real progress.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: "scalemass")
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                TextField("Weight in lb", text: $weightInput)
                    .keyboardType(.decimalPad)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 12)
                    .frame(height: 44)
                    .background(ReconTheme.canvas, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(ReconTheme.stroke, lineWidth: 1)
                    }

                Button {
                    saveWeight()
                } label: {
                    Image(systemName: "plus")
                        .font(.body.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(ReconTheme.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Save weight")
            }
        }
        .padding(.vertical, 4)
    }

    private func saveWeight() {
        guard let value = Double(weightInput), value > 0 else { return }
        interactionFeedback += 1
        profile.currentWeightPounds = value
        modelContext.insert(WeightLog(weightPounds: value))
        weightInput = ""
    }

}

private enum HomeObjectiveStatus: Equatable {
    case pending
    case active
    case complete
    case rest
    case missing

    var label: String {
        switch self {
        case .pending: "Not started"
        case .active: "In progress"
        case .complete: "Done"
        case .rest: "Rest"
        case .missing: "No data"
        }
    }

    var icon: String {
        switch self {
        case .pending: "circle"
        case .active: "circle.fill"
        case .complete: "checkmark.circle.fill"
        case .rest: "moon.fill"
        case .missing: "exclamationmark.circle"
        }
    }

    var tint: Color {
        switch self {
        case .active: ReconTheme.accentBright
        case .complete: .green
        case .rest: ReconTheme.warmWhite
        case .pending, .missing: .secondary
        }
    }
}

private struct HomeObjectiveRow: View {
    var icon: String
    var title: String
    var detail: String
    var status: HomeObjectiveStatus
    var timerStart: Date? = nil

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.title3.weight(.semibold))
                .foregroundStyle(status == .rest ? ReconTheme.warmWhite : ReconTheme.accentBright)
                .frame(width: 36, height: 44)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(ReconTheme.warmWhite)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(detail)
                    if let timerStart {
                        Text(timerStart, style: .timer)
                            .monospacedDigit()
                    }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .trailing, spacing: 3) {
                if status != .rest {
                    Image(systemName: status.icon)
                        .font(.subheadline.weight(.semibold))
                }
                Text(status.label)
                    .font(.caption2.weight(.semibold))
            }
            .foregroundStyle(status.tint)
            .frame(minWidth: 58, alignment: .trailing)
        }
        .frame(minHeight: 48)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(detail), \(status.label)")
    }
}

private struct NextActionButton: View {
    var title: String
    var detail: String
    var icon: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(ReconTheme.accent, in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text("Next action")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(ReconTheme.canvas.opacity(0.58))
                        .textCase(.uppercase)
                    Text(title)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(ReconTheme.canvas)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(ReconTheme.canvas.opacity(0.68))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "arrow.right")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(ReconTheme.canvas)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(ReconTheme.warmWhite, in: Capsule())
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct HomeTargetTile: View {
    var icon: String
    var title: String
    var value: String
    var detail: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label(title, systemImage: icon)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.tertiary)
                }
                Text(value)
                    .font(.title3.monospacedDigit().weight(.bold))
                    .foregroundStyle(ReconTheme.warmWhite)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(detail)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, minHeight: 84, alignment: .leading)
            .padding(12)
            .background(ReconTheme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

private enum BodyProgressTab: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case compare = "Compare"
    case history = "History"

    var id: String { rawValue }
}

struct BodyProgressDetailView: View {
    @Bindable var profile: UserProfile

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \BodyProgressCheckIn.date, order: .reverse) private var checkIns: [BodyProgressCheckIn]
    @Query(sort: \BodyProgressPhoto.date, order: .reverse) private var photos: [BodyProgressPhoto]
    @Query(sort: \WorkoutCompletion.completedAt, order: .reverse) private var completions: [WorkoutCompletion]
    @Query(sort: \WeightLog.date, order: .reverse) private var weightLogs: [WeightLog]
    @State private var selectedTab: BodyProgressTab = .overview
    @State private var selectedPose: BodyPhotoPose = .front
    @State private var showsCheckIn = ProcessInfo.processInfo.arguments.contains("-reconBodyCheckIn")

    private var analysis: BodyProgressAnalysis {
        BodyProgressAnalyzer.analyze(checkIns: checkIns, photos: photos, completions: completions)
    }

    private var orderedCoverage: [(MuscleRegion, Double)] {
        MuscleRegion.allCases
            .map { ($0, analysis.muscleCoverage[$0] ?? 0) }
            .sorted { lhs, rhs in
                if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
                return lhs.0.title < rhs.0.title
            }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack {
                        Text("Body progress")
                            .font(.system(size: 28, weight: .bold))
                        Spacer()
                        Button {
                            showsCheckIn = true
                        } label: {
                            Image(systemName: "plus")
                                .font(.headline.weight(.bold))
                                .foregroundStyle(ReconTheme.accentBright)
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("New body check-in")
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.headline.weight(.bold))
                                .foregroundStyle(ReconTheme.warmWhite)
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Close body progress")
                    }

                    Picker("Body progress view", selection: $selectedTab) {
                        ForEach(BodyProgressTab.allCases) { tab in
                            Text(tab.rawValue).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)

                    switch selectedTab {
                    case .overview:
                        overview
                    case .compare:
                        comparison
                    case .history:
                        history
                    }
                }
                .padding(16)
            }
            .reconScreenBackground()
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showsCheckIn) {
                BodyCheckInView(profile: profile)
            }
        }
        .preferredColorScheme(.dark)
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(spacing: 22) {
                BodyProgressMap(coverage: analysis.muscleCoverage, caption: "28-day coverage")
                    .frame(width: 190)

                VStack(alignment: .leading, spacing: 16) {
                    ProgressMetric(value: "\(analysis.checkInCount)", label: "CHECK-INS")
                    ProgressMetric(
                        value: analysis.latestPoseCount == 0 ? "—" : "\(analysis.latestPoseCount)/3",
                        label: "LATEST ANGLES"
                    )
                    if let change = analysis.weightChangePounds {
                        ProgressMetric(
                            value: "\(change >= 0 ? "+" : "")\(change.formatted(.number.precision(.fractionLength(0...1)))) lb",
                            label: "FROM BASELINE"
                        )
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            checkInPrompt

            VStack(alignment: .leading, spacing: 14) {
                Text("Training coverage")
                    .font(.title3.weight(.bold))
                Text("Built from completed exercises over the last 28 days. It tracks training exposure, not muscle growth.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ForEach(orderedCoverage.map { $0.0 }) { region in
                    MuscleCoverageRow(region: region, value: analysis.muscleCoverage[region] ?? 0)
                }
            }

            if !analysis.measurementChanges.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Since baseline")
                        .font(.title3.weight(.bold))
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        ForEach(analysis.measurementChanges) { change in
                            MeasurementChangeView(change: change)
                        }
                    }
                }
            }
        }
    }

    private var checkInPrompt: some View {
        HStack(spacing: 14) {
            Image(systemName: analysis.isCheckInDue ? "camera.fill" : "calendar.badge.checkmark")
                .font(.title3.weight(.bold))
                .foregroundStyle(analysis.isCheckInDue ? ReconTheme.accentBright : ReconTheme.warmWhite)

            VStack(alignment: .leading, spacing: 3) {
                Text(analysis.isCheckInDue ? "Your check-in is due" : "Next check-in")
                    .font(.subheadline.weight(.bold))
                Text(checkInPromptDetail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("ADD") { showsCheckIn = true }
                .font(.caption.weight(.bold))
                .buttonStyle(.borderedProminent)
                .tint(ReconTheme.accent)
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Divider() }
    }

    private var checkInPromptDetail: String {
        guard let date = analysis.nextRecommendedCheckInDate, !analysis.isCheckInDue else {
            return analysis.checkInCount == 0 ? "Add a baseline photo or measurement." : "Two weeks have passed since your last entry."
        }
        return date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    private var comparison: some View {
        VStack(alignment: .leading, spacing: 18) {
            Picker("Photo angle", selection: $selectedPose) {
                ForEach(BodyPhotoPose.allCases) { pose in
                    Text(pose.title).tag(pose)
                }
            }
            .pickerStyle(.segmented)

            let posePhotos = photos.filter { $0.pose == selectedPose }.sorted { $0.date < $1.date }
            let baseline = posePhotos.first
            let latest = posePhotos.last.flatMap { $0.id == baseline?.id ? nil : $0 }

            if let baseline {
                HStack(alignment: .top, spacing: 10) {
                    ComparisonPhoto(title: "BASELINE", photo: baseline)
                    ComparisonPhoto(title: "LATEST", photo: latest)
                }

                if latest == nil {
                    Label("Add another \(selectedPose.title.lowercased()) photo to unlock comparison.", systemImage: "clock.arrow.circlepath")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } else {
                EmptyState(
                    systemImage: "person.crop.rectangle",
                    title: "No \(selectedPose.title.lowercased()) photos yet",
                    message: "Add this angle at your next check-in to create a consistent comparison."
                )
                Button("Add check-in") { showsCheckIn = true }
                    .buttonStyle(.borderedProminent)
                    .tint(ReconTheme.accent)
                    .frame(maxWidth: .infinity)
            }

            Text("Compare photos under similar lighting, distance, clothing, and posture. Recon does not alter or score your body images.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 18) {
            if checkIns.isEmpty {
                EmptyState(
                    systemImage: "calendar.badge.plus",
                    title: "No check-ins yet",
                    message: "Your photo and measurement timeline will appear here."
                )
                Button("Create baseline") { showsCheckIn = true }
                    .buttonStyle(.borderedProminent)
                    .tint(ReconTheme.accent)
            } else {
                ForEach(checkIns) { checkIn in
                    BodyCheckInHistoryRow(
                        checkIn: checkIn,
                        photos: photosForCheckIn(checkIn)
                    ) {
                        delete(checkIn)
                    }
                    Divider()
                }
            }
        }
    }

    private func photosForCheckIn(_ checkIn: BodyProgressCheckIn) -> [BodyProgressPhoto] {
        photos.filter {
            $0.checkInID == checkIn.id
                || ($0.checkInID == nil && Calendar.current.isDate($0.date, inSameDayAs: checkIn.date))
        }
    }

    private func delete(_ checkIn: BodyProgressCheckIn) {
        photosForCheckIn(checkIn).forEach(modelContext.delete)
        if let weightLogID = checkIn.weightLogID,
           let weightLog = weightLogs.first(where: { $0.id == weightLogID }) {
            modelContext.delete(weightLog)
        }
        modelContext.delete(checkIn)

        if abs(profile.currentWeightPounds - checkIn.weightPounds) < 0.001 {
            let remainingWeightLogs = weightLogs.filter { $0.id != checkIn.weightLogID }
            let remainingCheckIns = checkIns.filter { $0.id != checkIn.id }
            profile.currentWeightPounds = remainingWeightLogs.first?.weightPounds
                ?? remainingCheckIns.first?.weightPounds
                ?? profile.startingWeightPounds
        }
    }
}

private struct BodyCheckInView: View {
    @Bindable var profile: UserProfile

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var photos: [BodyPhotoPose: Data] = [:]
    @State private var weightInput: String
    @State private var measurements: [BodyMeasurementKind: String] = [:]
    @State private var notes = ""

    init(profile: UserProfile) {
        _profile = Bindable(wrappedValue: profile)
        _weightInput = State(initialValue: profile.currentWeightPounds.formatted(.number.precision(.fractionLength(0...1))))
    }

    private var canSave: Bool {
        !photos.isEmpty
            || measurements.values.contains(where: { parsedNumber($0) != nil })
            || !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("New check-in")
                                .font(.system(size: 30, weight: .bold))
                            Text("Use the same setup each time. One or more photos or measurements is enough.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        Button { dismiss() } label: {
                            Image(systemName: "xmark")
                                .font(.headline.weight(.bold))
                                .foregroundStyle(ReconTheme.warmWhite)
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Close")
                    }

                    ProgressPhotoPickerRow(photos: $photos)

                    consistencyGuide

                    VStack(alignment: .leading, spacing: 12) {
                        Text("Measurements")
                            .font(.headline)

                        LabeledNumberField(title: "Weight", unit: "lb", text: $weightInput)

                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                            ForEach(BodyMeasurementKind.allCases) { kind in
                                LabeledNumberField(
                                    title: kind.title,
                                    unit: "in",
                                    text: Binding(
                                        get: { measurements[kind, default: ""] },
                                        set: { measurements[kind] = $0 }
                                    )
                                )
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Notes")
                            .font(.headline)
                        TextField("Energy, fit, or anything worth remembering", text: $notes, axis: .vertical)
                            .lineLimit(3...5)
                            .padding(12)
                            .overlay {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(Color.white.opacity(0.14), lineWidth: 1)
                            }
                    }

                    Label("Images are resized, stripped of metadata, and stored in the app's local device data.", systemImage: "lock.shield.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Button {
                        saveCheckIn()
                    } label: {
                        Label("Save check-in", systemImage: "checkmark")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white)
                    .background(ReconTheme.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .disabled(!canSave)
                    .opacity(canSave ? 1 : 0.45)
                }
                .padding(20)
            }
            .reconScreenBackground()
            .toolbar(.hidden, for: .navigationBar)
        }
        .preferredColorScheme(.dark)
    }

    private var consistencyGuide: some View {
        HStack(spacing: 12) {
            CheckInGuideItem(icon: "sun.max.fill", label: "Same light")
            CheckInGuideItem(icon: "arrow.left.and.right", label: "Same distance")
            CheckInGuideItem(icon: "figure.stand", label: "Same pose")
        }
    }

    private func saveCheckIn() {
        let weight = parsedNumber(weightInput) ?? profile.currentWeightPounds
        let checkIn = BodyProgressCheckIn(
            weightPounds: weight,
            chestInches: measurement(.chest),
            waistInches: measurement(.waist),
            hipsInches: measurement(.hips),
            armInches: measurement(.arm),
            thighInches: measurement(.thigh),
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        modelContext.insert(checkIn)

        for (pose, imageData) in photos {
            modelContext.insert(
                BodyProgressPhoto(
                    checkInID: checkIn.id,
                    date: checkIn.date,
                    weightPounds: weight,
                    pose: pose,
                    imageData: imageData
                )
            )
        }

        if weight != profile.currentWeightPounds {
            profile.currentWeightPounds = weight
            let weightLog = WeightLog(date: checkIn.date, weightPounds: weight)
            checkIn.weightLogID = weightLog.id
            modelContext.insert(weightLog)
        }
        dismiss()
    }

    private func measurement(_ kind: BodyMeasurementKind) -> Double? {
        parsedNumber(measurements[kind, default: ""])
    }

    private func parsedNumber(_ text: String) -> Double? {
        guard let value = Double(text.trimmingCharacters(in: .whitespacesAndNewlines)), value > 0 else { return nil }
        return value
    }
}

private struct ProgressMetric: View {
    var value: String
    var label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(ReconTheme.warmWhite)
                .minimumScaleFactor(0.75)
            Text(label)
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
        }
    }
}

private struct MuscleCoverageRow: View {
    var region: MuscleRegion
    var value: Double

    var body: some View {
        HStack(spacing: 12) {
            Text(region.title)
                .font(.subheadline.weight(.semibold))
                .frame(width: 86, alignment: .leading)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.08))
                    Capsule()
                        .fill(ReconTheme.accentBright)
                        .frame(width: proxy.size.width * min(max(value, 0), 1))
                }
            }
            .frame(height: 8)
            Text(value, format: .percent.precision(.fractionLength(0)))
                .font(.caption.monospacedDigit().weight(.bold))
                .foregroundStyle(.secondary)
                .frame(width: 38, alignment: .trailing)
        }
    }
}

private struct MeasurementChangeView: View {
    var change: BodyMeasurementChange

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(change.kind.title)
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
            Text("\(change.changeInches >= 0 ? "+" : "")\(change.changeInches.formatted(.number.precision(.fractionLength(0...1)))) in")
                .font(.headline.monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) { Divider() }
    }
}

private struct ComparisonPhoto: View {
    var title: String
    var photo: BodyProgressPhoto?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
            Group {
                if let photo, let image = UIImage(data: photo.imageData) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "camera.fill")
                        Text("Add next photo")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 330)
            .clipped()
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Color.white.opacity(0.14), lineWidth: 1)
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            if let photo {
                Text(photo.date, format: .dateTime.month(.abbreviated).day().year())
                    .font(.caption.weight(.semibold))
                Text("\(photo.weightPounds.formatted(.number.precision(.fractionLength(0...1)))) lb")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct BodyCheckInHistoryRow: View {
    var checkIn: BodyProgressCheckIn
    var photos: [BodyProgressPhoto]
    var delete: () -> Void
    @State private var showsDeleteConfirmation = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(checkIn.date, format: .dateTime.month(.wide).day().year())
                        .font(.headline)
                    Text("\(checkIn.weightPounds.formatted(.number.precision(.fractionLength(0...1)))) lb")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(role: .destructive) {
                    showsDeleteConfirmation = true
                } label: {
                    Image(systemName: "trash")
                        .frame(width: 36, height: 36)
                }
                .accessibilityLabel("Delete check-in")
            }

            if !photos.isEmpty {
                HStack(spacing: 8) {
                    ForEach(photos) { photo in
                        HistoryPhotoThumbnail(photo: photo)
                    }
                }
            }

            let measurements = BodyMeasurementKind.allCases.compactMap { kind in
                checkIn.measurement(for: kind).map { "\(kind.title) \($0.formatted(.number.precision(.fractionLength(0...1)))) in" }
            }
            if !measurements.isEmpty {
                Text(measurements.joined(separator: "  •  "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !checkIn.notes.isEmpty {
                Text(checkIn.notes)
                    .font(.subheadline)
            }
        }
        .confirmationDialog("Delete this check-in?", isPresented: $showsDeleteConfirmation, titleVisibility: .visible) {
            Button("Delete check-in", role: .destructive, action: delete)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Its photos, measurements, and linked weight entry will be removed.")
        }
    }
}

private struct HistoryPhotoThumbnail: View {
    var photo: BodyProgressPhoto

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if let image = UIImage(data: photo.imageData) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            }
            Text(photo.pose.title.uppercased())
                .font(.system(size: 9, weight: .bold))
                .padding(5)
                .background(Color.black.opacity(0.72))
        }
        .frame(maxWidth: .infinity)
        .frame(height: 104)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

private struct LabeledNumberField: View {
    var title: String
    var unit: String
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                TextField("0", text: $text)
                    .keyboardType(.decimalPad)
                    .textFieldStyle(.plain)
                Text(unit)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .frame(height: 42)
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Color.white.opacity(0.14), lineWidth: 1)
            }
        }
    }
}

private struct CheckInGuideItem: View {
    var icon: String
    var label: String

    var body: some View {
        VStack(spacing: 7) {
            Image(systemName: icon)
                .font(.headline)
                .foregroundStyle(ReconTheme.accentBright)
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct GoalProgressRing: View {
    var progress: Double
    var label: String = "COMPLETE"
    var diameter: CGFloat = 176

    private var clampedProgress: Double {
        min(max(progress, 0), 1)
    }

    private var ringColor: Color {
        ReconTheme.progressColor(clampedProgress)
    }

    private var lineWidth: CGFloat {
        diameter <= 150 ? 15 : 18
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.1), lineWidth: lineWidth)

            Circle()
                .trim(from: 0, to: clampedProgress)
                .stroke(
                    AngularGradient(
                        colors: [ringColor.opacity(0.72), ringColor, ringColor.opacity(0.86)],
                        center: .center,
                        startAngle: .degrees(-90),
                        endAngle: .degrees(270)
                    ),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .shadow(color: ringColor.opacity(0.34), radius: 8)
                .animation(.spring(response: 0.72, dampingFraction: 0.82), value: clampedProgress)

            Circle()
                .stroke(Color.white.opacity(0.07), lineWidth: 1)
                .padding(12)

            VStack(spacing: 2) {
                Text(clampedProgress, format: .percent.precision(.fractionLength(0)))
                    .font(ReconTypography.heroNumber)
                    .foregroundStyle(ReconTheme.warmWhite)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text(label)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: diameter, height: diameter)
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Overall goal progress")
        .accessibilityValue(clampedProgress.formatted(.percent.precision(.fractionLength(0))))
    }
}

private struct HomeExecutionRow: View {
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
                .frame(width: 76, alignment: .leading)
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

private struct HeaderMetric: View {
    var systemImage: String
    var value: String
    var label: String
    var tint: Color

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage)
                .font(.caption.weight(.bold))
                .foregroundStyle(tint)
            Text(value)
                .font(ReconTypography.rewardValue)
                .foregroundStyle(ReconTheme.warmWhite)
                .contentTransition(.numericText())
        }
        .frame(minWidth: 36, minHeight: 40)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(value) \(label)")
    }
}

private struct HomeWorkoutPreview {
    var date: Date
    var prescription: WorkoutPrescription
    var isToday: Bool
}

private struct HomeWorkoutThumbnail: View {
    var exercise: CatalogExercise?

    var body: some View {
        Group {
            if let exercise {
                ExerciseImageView(exercise: exercise)
            } else {
                ZStack {
                    Color.white.opacity(0.06)
                    Image(systemName: "figure.strengthtraining.traditional")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(ReconTheme.accentBright)
                }
            }
        }
        .frame(width: 62, height: 52)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .accessibilityHidden(true)
    }
}

private struct HomeWorkoutItemRow: View {
    var item: WorkoutItem
    var exercise: CatalogExercise?
    var isComplete: Bool

    var body: some View {
        HStack(spacing: 12) {
            media

            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(ReconTheme.warmWhite)
                    .lineLimit(2)
                Text(item.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: isComplete ? "checkmark.circle.fill" : "chevron.right")
                .foregroundStyle(isComplete ? Color.green : Color.secondary)
                .frame(width: 24)
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.title), \(item.detail)\(isComplete ? ", complete" : "")")
    }

    @ViewBuilder
    private var media: some View {
        if let exercise {
            ExerciseImageView(exercise: exercise)
                .frame(width: 82, height: 62)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.white.opacity(0.05))
                Image(systemName: fallbackIcon)
                    .font(.title2)
                    .foregroundStyle(ReconTheme.accentBright)
            }
            .frame(width: 82, height: 62)
        }
    }

    private var fallbackIcon: String {
        switch item.category {
        case "Cardio", "Activity": "figure.walk"
        case "Recovery": "figure.cooldown"
        default: "figure.strengthtraining.traditional"
        }
    }
}

private struct QuestPathRow: View {
    var quest: DailyQuest
    var isCurrent: Bool
    var isLast: Bool
    var actionLabel: String
    var action: () -> Void

    private var icon: String {
        switch quest.kind {
        case .showUp: "flame.fill"
        case .nutrition: "fork.knife"
        case .training: "figure.strengthtraining.traditional"
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 0) {
                    questNode

                    if !isLast {
                        Rectangle()
                            .fill(quest.isComplete ? ReconTheme.warmWhite.opacity(0.5) : ReconTheme.stroke)
                            .frame(width: 4, height: 70)
                    }
                }
                .frame(width: 58)

                questContent
                    .padding(.top, 1)
                    .padding(.bottom, isLast ? 0 : 14)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(quest.isComplete || isCurrent ? 1 : 0.68)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(quest.title), \(quest.progress) of \(quest.target)")
        .accessibilityHint(actionLabel.lowercased())
    }

    private var questNode: some View {
        ZStack {
            if isCurrent && !quest.isComplete {
                Circle()
                    .fill(ReconTheme.mutedRed)
                    .offset(y: 5)
            }

            Circle()
                .fill(nodeColor)
                .overlay {
                    Circle()
                        .stroke(nodeStrokeColor, lineWidth: 2)
                }

            Image(systemName: quest.isComplete ? "checkmark" : icon)
                .font(.title3.weight(.bold))
                .foregroundStyle(nodeIconColor)
        }
        .frame(width: 54, height: 54)
        .shadow(color: isCurrent ? ReconTheme.accent.opacity(0.36) : .clear, radius: 12)
    }

    private var questContent: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(quest.title)
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(ReconTheme.warmWhite)

                Spacer(minLength: 4)

                Text("+\(quest.rewardPoints) RP")
                    .font(.caption2.monospacedDigit().weight(.bold))
                    .foregroundStyle(quest.isComplete ? ReconTheme.warmWhite : .secondary)
            }

            Text(quest.detail)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.black.opacity(0.42))
                    Capsule()
                        .fill(quest.isComplete ? ReconTheme.warmWhite : ReconTheme.accentBright)
                        .frame(width: proxy.size.width * quest.progressFraction)
                }
            }
            .frame(height: 7)

            if quest.isComplete {
                Label("DONE", systemImage: "checkmark.circle.fill")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(ReconTheme.warmWhite)
            } else if isCurrent {
                HStack {
                    Text(actionLabel)
                        .font(.caption.weight(.bold))
                    Spacer()
                    Image(systemName: "arrow.right")
                        .font(.caption.weight(.bold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .frame(height: 38)
                .background(ReconTheme.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(ReconTheme.mutedRed)
                        .frame(height: 3)
                        .clipShape(.rect(bottomLeadingRadius: 8, bottomTrailingRadius: 8))
                }
            } else {
                Label(actionLabel, systemImage: "arrow.up.right")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, isCurrent ? 8 : 0)
    }

    private var nodeColor: Color {
        if quest.isComplete { return ReconTheme.warmWhite }
        if isCurrent { return ReconTheme.accentBright }
        return ReconTheme.raisedSurface
    }

    private var nodeStrokeColor: Color {
        if quest.isComplete { return ReconTheme.warmWhite.opacity(0.8) }
        if isCurrent { return Color.white.opacity(0.18) }
        return ReconTheme.stroke
    }

    private var nodeIconColor: Color {
        quest.isComplete ? ReconTheme.canvas : ReconTheme.warmWhite
    }
}
