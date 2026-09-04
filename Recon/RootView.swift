import SwiftData
import SwiftUI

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
    @AppStorage("recon.hasCompletedWelcome") private var hasCompletedWelcome = false
    @State private var continuesFromWelcome = false
    @State private var localDataError: String?

    private var forcesWelcome: Bool {
#if DEBUG
        ProcessInfo.processInfo.arguments.contains("-reconWelcome")
#else
        false
#endif
    }

    private var forcesOnboarding: Bool {
#if DEBUG
        ProcessInfo.processInfo.arguments.contains("-reconOnboarding")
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
                OnboardingView()
            } else if forcesWorkout, let profile = profiles.first {
                WorkoutView(profile: profile, date: .now, showsCloseButton: true)
            } else if forcesMainApp, let profile = profiles.first {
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
        .task { seedDebugProfileIfNeeded() }
        .task(id: profiles.first?.id) { migrateLocalData() }
        .task(id: profiles.first?.id) { seedDebugProgressIfNeeded() }
        .task(id: authStateKey) {
            await syncAccountIfNeeded()
        }
        .task(id: scenePhase) {
            applyDueTrainingAdjustments()
            await refreshAppleHealthIfNeeded()
            await syncAccountIfNeeded()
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
        if continuesFromWelcome || forcesOnboarding {
            OnboardingView()
        } else if let profile = profiles.first, !forcesWelcome {
            mainApp(profile)
        } else if forcesWelcome {
            WelcomeView()
        } else {
            OnboardingView()
        }
    }

    @ViewBuilder
    private var localDevelopmentContent: some View {
        if continuesFromWelcome || forcesOnboarding {
            OnboardingView()
        } else if let profile = profiles.first, !forcesWelcome {
            mainApp(profile)
        } else if !hasCompletedWelcome || forcesWelcome {
            WelcomeView(onLocalContinue: continueFromWelcome)
        } else {
            OnboardingView()
        }
    }

    private func continueFromWelcome() {
        hasCompletedWelcome = true
        continuesFromWelcome = true
        Task { await authSession.startTemporaryOnboardingSession() }
    }

    private func mainApp(_ profile: UserProfile) -> some View {
        MainTabView(profile: profile)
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

        let updated = due
            .sorted { $0.effectiveDate < $1.effectiveDate }
            .reduce(profile.snapshot) { TrainingAdaptationEngine.applying($1, to: $0) }
        profile.apply(snapshot: updated)
        due.forEach { $0.decide(.applied, appliedAt: today) }
        try? modelContext.save()
    }

    @MainActor
    private func syncAccountIfNeeded() async {
        guard scenePhase == .active,
              case let .authenticated(userID, email) = authSession.state,
              let client = authSession.client else { return }
        await syncEngine.sync(userID: userID, email: email, client: client, modelContext: modelContext)
    }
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
                    ReconTodayView(profile: profile) { selectedTab = .food }
                case .plan:
                    ReconPlanView(profile: profile)
                case .activities:
                    ReconActivitiesView(profile: profile)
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
    }
}

private struct ReconMainTabBar: View {
    @Binding var selection: MainTab

    private let items: [(MainTab, String, String, String)] = [
        (.today, "Today", "sun.max", "sun.max.fill"),
        (.food, "Food", "fork.knife", "fork.knife"),
        (.activities, "Activities", "chart.bar.xaxis", "chart.bar.xaxis"),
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
