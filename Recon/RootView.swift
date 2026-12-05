import SwiftData
import SwiftUI

struct OnboardingPresentationState {
    private(set) var continuesFromWelcome = false
    private(set) var isComplete = false

    func shouldPresent(forceRequested: Bool) -> Bool {
        !isComplete && (forceRequested || continuesFromWelcome)
    }

    mutating func begin() {
        continuesFromWelcome = true
        isComplete = false
    }

    mutating func finish() {
        continuesFromWelcome = false
        isComplete = true
    }
}

struct RootView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var authSession: AuthSessionStore
    @EnvironmentObject private var syncEngine: SyncEngine
    @Query(sort: \UserProfile.createdAt) private var profiles: [UserProfile]
    @Query(sort: \PlanRevision.effectiveDate) private var revisions: [PlanRevision]
    @Query private var healthConnections: [AppleHealthConnection]
    @Query(sort: \DailyActivitySummary.date, order: .reverse) private var activitySummaries: [DailyActivitySummary]
    @Query(sort: \TrainingPlanAdjustment.effectiveDate) private var trainingAdjustments: [TrainingPlanAdjustment]
    @Query(sort: \WorkoutProgramRecord.createdAt, order: .reverse) private var workoutPrograms: [WorkoutProgramRecord]
    @AppStorage("recon.hasCompletedWelcome") private var hasCompletedWelcome = false
    @State private var onboardingPresentation = OnboardingPresentationState()
    @State private var localDataError: String?
    @State private var isRebuildingProgram = false
    @State private var programUpgradeError: String?
#if DEBUG
    @State private var showsPlanSamples = ProcessInfo.processInfo.arguments.contains("-reconSamplePlans")
    @State private var isImportingDevicePlan = false
#endif

    private var forcesWelcome: Bool {
#if DEBUG
        ProcessInfo.processInfo.arguments.contains("-reconWelcome") && !onboardingPresentation.isComplete
#else
        false
#endif
    }

    private var forcesOnboarding: Bool {
#if DEBUG
        ProcessInfo.processInfo.arguments.contains("-reconOnboarding") && !onboardingPresentation.isComplete
#else
        false
#endif
    }

    private var forcesMainApp: Bool {
#if DEBUG
        ProcessInfo.processInfo.arguments.contains("-reconMain")
#else
        false
#endif
    }

    private var forcesWorkout: Bool {
#if DEBUG
        ProcessInfo.processInfo.arguments.contains("-reconWorkout")
#else
        false
#endif
    }

    var body: some View {
        ZStack {
            ReconTheme.canvas
                .ignoresSafeArea()

            if localDataError != nil {
                ContentUnavailableView {
                    Label("Couldn't update your data", systemImage: "arrow.triangle.2.circlepath")
                } description: {
                    Text("Your existing records are unchanged.")
                } actions: {
                    Button("Try again", action: migrateLocalData)
                        .buttonStyle(.borderedProminent)
                }
            } else if forcesOnboarding {
                OnboardingView(onComplete: finishOnboarding)
            } else if forcesMainApp || forcesWorkout, let profile = profiles.first {
                mainApp(profile)
            } else {
                switch authSession.state {
                case .loading:
                    ProgressView("Loading Recon")
                        .tint(ReconTheme.accentBright)
                case .configurationMissing:
                    ConfigurationRequiredView()
                case .signedOut:
                    signedOutContent
                case .authenticated:
                    authenticatedContent
                case .localDevelopment:
                    localDevelopmentContent
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(ReconTheme.accent)
#if DEBUG
        .sheet(isPresented: $showsPlanSamples) { PlanSampleGallery() }
#endif
        .task { seedDebugProfileIfNeeded() }
        .task(id: profiles.first?.id) { migrateLocalData() }
        .task(id: profiles.first?.id) { seedDebugProgressIfNeeded() }
        .task(id: profiles.first?.id) {
#if DEBUG
            await importDevicePlanIfRequested()
#endif
        }
        .task(id: authStateKey) {
            await syncAccountIfNeeded()
#if DEBUG
            await importDevicePlanIfRequested()
            if ProcessInfo.processInfo.arguments.contains("-reconUpgradeProgram") {
                await rebuildActiveProgram()
            }
#endif
        }
        .task(id: scenePhase) {
            applyDueTrainingAdjustments()
            await refreshAppleHealthIfNeeded()
            await syncAccountIfNeeded()
        }
    }

    /// Explicit upgrade path for existing users, not just new onboarding plans.
    /// Generate and validate before touching the active record; history is retained.
    @MainActor
    private func rebuildActiveProgram() async {
        guard !isRebuildingProgram, let profile = profiles.first,
              case .authenticated = authSession.state,
              let client = authSession.client else { return }
        isRebuildingProgram = true
        defer { isRebuildingProgram = false }
        let diagnosticKey = "recon.programUpgradeDiagnostic"
        do {
            let records = try modelContext.fetch(FetchDescriptor<WorkoutProgramRecord>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))
                .filter { $0.profileID == profile.id && $0.isActive }
            guard let previous = records.first?.program else { return }
            var snapshot = profile.snapshot
            snapshot.preferredTrainingWeekdays = Set(previous.trainingWeekdays)
            snapshot.desiredTimelineWeeks = previous.durationWeeks
            let blueprint = PlanBlueprintBuilder.make(for: snapshot, programID: previous.programID,
                recentLifts: StartingLoadPolicy.references(
                    sessions: try modelContext.fetch(FetchDescriptor<WorkoutSessionLog>()),
                    exercises: try modelContext.fetch(FetchDescriptor<ExercisePerformanceLog>()),
                    sets: try modelContext.fetch(FetchDescriptor<WorkoutSetLog>())))
            let hash = try PlanBlueprintBuilder.requestHash(profileID: profile.id, blueprint: blueprint)
            guard previous.requestHash != hash else {
                UserDefaults.standard.set("already-current", forKey: diagnosticKey)
                return
            }
            UserDefaults.standard.set("generating", forKey: diagnosticKey)
            let selection = try await SupabaseAIPlanService(client: client).generatePlanWithRetry(for:
                PlanGenerationRequest(requestID: UUID(), profileID: profile.id, requestHash: hash,
                                      blueprint: blueprint, useFallbackModel: false))
            let catalog = ExerciseCatalogService.loadCatalog()
            let program = try WorkoutProgramValidator.materialize(selection: selection, blueprint: blueprint,
                profileID: profile.id, requestHash: hash, catalog: catalog, effectiveDate: previous.effectiveDate)
            try WorkoutProgramValidator.validate(program, blueprint: blueprint, catalog: catalog)
            try Task.checkCancellation()
            guard profiles.first?.id == profile.id else { return }
            let replacement = try WorkoutProgramRecord(program: program)
            modelContext.insert(replacement)
            records.forEach { $0.isActive = false }
            let previousDuration = profile.desiredTimelineWeeks
            if snapshot.trainingGoalIntent?.usesExplicitWeightTarget == true {
                profile.desiredTimelineWeeks = program.durationWeeks
            }
            do {
                try modelContext.save()
            } catch {
                records.forEach { $0.isActive = true }
                profile.desiredTimelineWeeks = previousDuration
                modelContext.delete(replacement)
                throw error
            }
            UserDefaults.standard.set("saved: \(program.splitName); \(program.sessions.map(\.title).joined(separator: ", "))", forKey: diagnosticKey)
            await syncAccountIfNeeded()
        } catch {
            UserDefaults.standard.set("failed: \(error.localizedDescription)", forKey: diagnosticKey)
            programUpgradeError = error.localizedDescription
        }
    }

    @ViewBuilder
    private var signedOutContent: some View {
        WelcomeView()
    }

    private var authStateKey: String {
        switch authSession.state {
        case .authenticated(let userID, _): "authenticated-\(userID.uuidString)"
        case .loading: "loading"
        case .signedOut: "signedOut"
        case .localDevelopment: "localDevelopment"
        case .configurationMissing: "configurationMissing"
        }
    }

    @ViewBuilder
    private var authenticatedContent: some View {
        if onboardingPresentation.shouldPresent(forceRequested: forcesOnboarding) {
            OnboardingView(onComplete: finishOnboarding)
        } else if let profile = profiles.first, !forcesWelcome {
            mainApp(profile)
        } else if forcesWelcome {
            WelcomeView()
        } else {
            OnboardingView(onComplete: finishOnboarding)
        }
    }

    @ViewBuilder
    private var localDevelopmentContent: some View {
        if onboardingPresentation.shouldPresent(forceRequested: forcesOnboarding) {
            OnboardingView(onComplete: finishOnboarding)
        } else if let profile = profiles.first, !forcesWelcome {
            mainApp(profile)
        } else if !hasCompletedWelcome || forcesWelcome {
            WelcomeView(onLocalContinue: continueFromWelcome)
        } else {
            OnboardingView(onComplete: finishOnboarding)
        }
    }

    private func continueFromWelcome() {
        hasCompletedWelcome = true
        onboardingPresentation.begin()
        Task { await authSession.startTemporaryOnboardingSession() }
    }

    private func finishOnboarding() {
        onboardingPresentation.finish()
        hasCompletedWelcome = true
    }

    private func mainApp(_ profile: UserProfile) -> some View {
        MainTabView(profile: profile)
            .safeAreaInset(edge: .top, spacing: 0) {
                if let program = workoutPrograms.first(where: { $0.profileID == profile.id && $0.isActive })?.program,
                   program.needsProgrammingUpdate,
                   authSession.client != nil {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Your plan has a programming update.").font(.subheadline.weight(.semibold))
                            Text("Update your plan and keep your history.").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        if isRebuildingProgram {
                            ProgressView().accessibilityLabel("Updating your plan")
                        } else {
                            Button("Update plan") { Task { await rebuildActiveProgram() } }
                                .font(.subheadline.weight(.bold))
                        }
                    }
                    .padding()
                    .background(ReconTheme.canvas)
                }
            }
            .alert("Your plan wasn't updated", isPresented: Binding(
                get: { programUpgradeError != nil }, set: { if !$0 { programUpgradeError = nil } }
            )) {
                Button("OK", role: .cancel) { programUpgradeError = nil }
            } message: {
                Text(programUpgradeError ?? "Your current plan and history are unchanged.")
            }
            .onAppear {
#if DEBUG
                UserDefaults.standard.set("main", forKey: "recon.lastPresentedRoute")
#endif
            }
            .task(id: profile.id) {
                if revisions.isEmpty {
                    modelContext.insert(ProgressEngine.makeInitialRevision(profile: profile.snapshot))
                }
            }
    }

    @MainActor
    private func migrateLocalData() {
        do {
            try LocalDataMigrator.migrate(modelContext)
            localDataError = nil
        } catch {
            localDataError = String(describing: error)
        }
    }

    @MainActor
    private func seedDebugProfileIfNeeded() {
#if DEBUG
        guard profiles.isEmpty,
              ProcessInfo.processInfo.arguments.contains("-reconSeedProfile") else { return }
        let snapshot = ProfileSnapshot.preview
        modelContext.insert(UserProfile(
            goal: snapshot.goal,
            sex: snapshot.sex,
            age: snapshot.age,
            heightInches: snapshot.heightInches,
            startingWeightPounds: snapshot.startingWeightPounds ?? snapshot.currentWeightPounds,
            currentWeightPounds: snapshot.currentWeightPounds,
            targetWeightPounds: snapshot.targetWeightPounds,
            planStartDate: snapshot.planStartDate,
            desiredTimelineWeeks: snapshot.desiredTimelineWeeks,
            paceDifficulty: snapshot.paceDifficulty,
            activityLevel: snapshot.activityLevel,
            experience: snapshot.experience,
            equipment: snapshot.equipment,
            preferredTrainingWeekdays: snapshot.preferredTrainingWeekdays,
            wantsCardio: snapshot.wantsCardio,
            gymSessionMinutes: snapshot.gymSessionMinutes,
            preferredConditioning: snapshot.preferredConditioning,
            preferredSports: snapshot.preferredSports,
            openToConditioningSuggestions: snapshot.openToConditioningSuggestions
        ))
        try? modelContext.save()
#endif
    }

    @MainActor
    private func seedDebugProgressIfNeeded() {
#if DEBUG
        guard let profile = profiles.first else { return }
        DebugDemoDataSeeder.seedIfRequested(profile: profile, modelContext: modelContext)
#endif
    }

    @MainActor
    private func refreshAppleHealthIfNeeded() async {
        guard scenePhase == .active else { return }
        try? AppleHealthSyncCoordinator.purgeRetiredData(
            existingSummaries: activitySummaries,
            modelContext: modelContext
        )
        guard let connection = healthConnections.first,
              AppleHealthSyncCoordinator.shouldAutoRefresh(connection) else { return }
        _ = try? await AppleHealthSyncCoordinator.sync(
            connection: connection,
            existingSummaries: activitySummaries,
            modelContext: modelContext,
            service: AppleHealthDataService()
        )
    }

    @MainActor
    private func applyDueTrainingAdjustments(today: Date = .now) {
        guard scenePhase == .active, let profile = profiles.first else { return }
        let due = trainingAdjustments.filter {
            $0.decision == .accepted
                && Calendar.current.startOfDay(for: $0.effectiveDate) <= Calendar.current.startOfDay(for: today)
        }
        guard !due.isEmpty else { return }

        let record = workoutPrograms.first { $0.isActive && $0.profileID == profile.id }
        var snapshot = profile.snapshot
        do {
            for adjustment in due.sorted(by: { $0.effectiveDate < $1.effectiveDate }) {
                if let program = record?.program,
                   program.hasFixedDates || adjustment.effectiveDate < program.effectiveDate
                    || adjustment.effectiveDate >= program.endDateExclusive {
                    adjustment.decide(.dismissed, appliedAt: today)
                    continue
                }
                let updated = TrainingAdaptationEngine.applying(adjustment, to: snapshot)
                if let record, let program = record.program, !program.blocks.isEmpty {
                    switch adjustment.kind {
                    case .shortenSessions:
                        try record.updateSessionBudget(updated.gymSessionMinutes, effectiveDate: adjustment.effectiveDate)
                    case .rescheduleTrainingDay:
                        try record.updateSchedule(updated.preferredTrainingWeekdays,
                            baseline: WorkoutPlanner.resolvedTrainingWeekdays(profile: snapshot, program: program),
                            effectiveDate: adjustment.effectiveDate)
                    }
                }
                snapshot = updated
                adjustment.decide(.applied, appliedAt: today)
            }
            profile.apply(snapshot: snapshot)
            try modelContext.save()
        } catch {
            modelContext.rollback()
        }
    }

    @MainActor
    private func syncAccountIfNeeded() async {
        guard scenePhase == .active,
              !profiles.isEmpty,
              case let .authenticated(userID, email) = authSession.state,
              let client = authSession.client else { return }
        await syncEngine.sync(userID: userID, email: email, client: client, modelContext: modelContext)
    }

#if DEBUG
    @MainActor
    private func importDevicePlanIfRequested() async {
        guard ProcessInfo.processInfo.arguments.contains("-reconImportDatedPlan"),
              !isImportingDevicePlan,
              let profile = profiles.first,
              case let .authenticated(userID, email) = authSession.state,
              let client = authSession.client else { return }
        isImportingDevicePlan = true
        defer { isImportingDevicePlan = false }
        do {
            let documents = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask,
                                                         appropriateFor: nil, create: true)
            let data = try Data(contentsOf: documents.appendingPathComponent("dated-plan-import.json"))
            let imported = try FixedDatePlanImporter.program(from: data, profileID: profile.id)
            let records = try modelContext.fetch(FetchDescriptor<WorkoutProgramRecord>())
            if !records.contains(where: { $0.id == imported.id && $0.isActive }) {
                try FixedDatePlanInstaller.install(imported, for: profile, records: records, in: modelContext)
            }
            await syncEngine.sync(userID: userID, email: email, client: client, modelContext: modelContext)
            UserDefaults.standard.set(syncEngine.state == .failed ? "saved-locally-sync-failed" : "synced",
                                      forKey: "recon.datedPlanImportDiagnostic")
        } catch {
            modelContext.rollback()
            UserDefaults.standard.set("failed: \(error.localizedDescription)", forKey: "recon.datedPlanImportDiagnostic")
        }
    }
#endif
}

private struct ConfigurationRequiredView: View {
    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "person.crop.circle.badge.exclamationmark")
                .font(.system(size: 48, weight: .bold))
                .foregroundStyle(ReconTheme.accentBright)
            Text("Account setup required")
                .font(.title2.bold())
                .foregroundStyle(ReconTheme.warmWhite)
            Text("This build is missing its Recon account configuration. Install a configured TestFlight build or contact support.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(28)
        .reconScreenBackground()
    }
}

struct MainTabView: View {
    @Bindable var profile: UserProfile
    @State private var selectedTab: MainTab
    @State private var showsProgressReview = false

    init(profile: UserProfile) {
        self.profile = profile
#if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        let requestedTab = arguments.firstIndex(of: "-reconTab")
            .flatMap { arguments.indices.contains($0 + 1) ? MainTab(rawValue: arguments[$0 + 1]) : nil }
        _selectedTab = State(initialValue: requestedTab ?? .today)
#else
        _selectedTab = State(initialValue: .today)
#endif
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                switch selectedTab {
                case .today:
                    ReconTodayView(profile: profile, openFood: { selectedTab = .food },
                                   openProgress: { showsProgressReview = true }, openPlan: { selectedTab = .plan })
                case .plan:
                    ReconPlanView(profile: profile)
                case .activities:
                    ReconActivitiesView(profile: profile, openReview: { showsProgressReview = true })
                case .food:
                    FoodLogView(profile: profile)
                case .more:
                    MoreView(profile: profile)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            ReconMainTabBar(selection: $selectedTab)
        }
        .background(ReconMainChrome.canvas.ignoresSafeArea())
        .fullScreenCover(isPresented: $showsProgressReview) {
            ProgressScreen(profile: profile)
        }
    }
}

private struct ReconMainTabBar: View {
    @Binding var selection: MainTab

    private let items: [(MainTab, String, String, String)] = [
        (.today, "Today", "sun.max", "sun.max.fill"),
        (.food, "Food", "fork.knife", "fork.knife"),
        (.activities, "Progress", "chart.bar.xaxis", "chart.bar.xaxis"),
        (.plan, "Plan", "list.clipboard", "list.clipboard.fill"),
        (.more, "More", "ellipsis.circle", "ellipsis.circle.fill")
    ]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items, id: \.0) { tab, title, icon, selectedIcon in
                Button {
                    selection = tab
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: selection == tab ? selectedIcon : icon)
                            .font(.system(size: 18, weight: .semibold))
                            .frame(height: 22)
                        Text(title)
                            .font(.system(size: 9.5, weight: .bold))
                    }
                    .foregroundStyle(selection == tab ? ReconMainChrome.primary : ReconMainChrome.secondary)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == tab ? .isSelected : [])
            }
        }
        .frame(height: 54)
        .padding(.horizontal, 4)
        .background(ReconMainChrome.canvas.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) {
            Rectangle()
                .fill(ReconMainChrome.border.opacity(0.45))
                .frame(height: 1)
        }
    }
}

private enum MainTab: String, Hashable {
    case today
    case plan
    case activities
    case food
    case more
}
