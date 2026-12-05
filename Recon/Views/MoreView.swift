import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct MoreView: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var auth: AuthSessionStore
    @EnvironmentObject private var syncEngine: SyncEngine
    @Bindable var profile: UserProfile
    @Query private var profiles: [UserProfile]
    @Query private var healthConnections: [AppleHealthConnection]
    @Query private var workoutPrograms: [WorkoutProgramRecord]

    @State private var confirmRestartSetup = false
    @State private var confirmDeleteAccount = false
    @State private var confirmDiscardAndSignOut = false
    @State private var accountError: String?
    @State private var exportURL: URL?
    @State private var showsPlanImporter = false
    @State private var confirmPlanImport = false
    @State private var pendingPlan: GeneratedWorkoutProgram?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        SettingsView(profile: profile)
                    } label: {
                        Label("Plan and profile", systemImage: "slider.horizontal.3")
                    }

                    NavigationLink {
                        AppleHealthConnectionScreen()
                    } label: {
                        HStack(spacing: 12) {
                            AppleHealthBrandIcon(size: 28)
                            Text("Apple Health")
                            Spacer()
                            Text(healthConnections.first?.isEnabled == true ? "Connected" : "Not connected")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .listRowBackground(ReconMainChrome.card)

                if case .authenticated = auth.state {
                    accountSection
                }

                Section {
                    Button(role: .destructive) {
                        confirmRestartSetup = true
                    } label: {
                        Label("Restart setup", systemImage: "arrow.counterclockwise.circle")
                    }
                } footer: {
                    Text("Returns to onboarding. Existing food logs, weight logs, and workout history stay on this device.")
                }
                .listRowBackground(ReconMainChrome.card)
            }
            .scrollContentBackground(.hidden)
            .background(ReconMainChrome.canvas.ignoresSafeArea())
            .foregroundStyle(ReconMainChrome.primary)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(ReconMainChrome.canvas, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .confirmationDialog("Restart setup?", isPresented: $confirmRestartSetup, titleVisibility: .visible) {
                Button("Go to onboarding", role: .destructive) {
                    restartSetup()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Recon will remove the current profile and show onboarding again.")
            }
            .fileImporter(isPresented: $showsPlanImporter, allowedContentTypes: [.json]) { result in
                preparePlanImport(result)
            }
            .confirmationDialog("Import this plan?", isPresented: $confirmPlanImport, titleVisibility: .visible) {
                Button("Use \(pendingPlan?.splitName ?? "plan")") {
                    installPendingPlan()
                }
                Button("Cancel", role: .cancel) { pendingPlan = nil }
            } message: {
                Text("Its dated workouts will become your active Recon plan. Your current plan and completed workouts stay saved.")
            }
            .confirmationDialog("Discard unsynced changes?", isPresented: $confirmDiscardAndSignOut, titleVisibility: .visible) {
                Button("Discard and sign out", role: .destructive) {
                    Task { await finishSignOut(discardPending: true) }
                }
                Button("Keep me signed in", role: .cancel) {}
            } message: {
                Text("Recon could not upload every recent change. Signing out now will discard those pending changes from this device.")
            }
            .confirmationDialog("Permanently delete account?", isPresented: $confirmDeleteAccount, titleVisibility: .visible) {
                Button("Delete account", role: .destructive) {
                    Task { await deleteAccount() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This permanently deletes your synced Recon account and clears its local data. Apple Health data remains managed by Apple Health.")
            }
            .alert("Account action failed", isPresented: Binding(
                get: { accountError != nil },
                set: { if !$0 { accountError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(accountError ?? "Try again.")
            }
        }
    }

    private var accountSection: some View {
        Section("Account") {
            HStack {
                Label("Sync", systemImage: syncIcon)
                Spacer()
                Text(syncLabel)
                    .font(.caption)
                    .foregroundStyle(syncEngine.state == .failed ? .red : .secondary)
            }

            Button {
                Task { await syncNow() }
            } label: {
                Label("Sync now", systemImage: "arrow.triangle.2.circlepath")
            }
            .disabled(syncEngine.state == .syncing)

            Button {
                showsPlanImporter = true
            } label: {
                Label("Import dated training plan", systemImage: "square.and.arrow.down")
            }

            if let exportURL {
                ShareLink(item: exportURL) {
                    Label("Share account export", systemImage: "square.and.arrow.up")
                }
            } else {
                Button {
                    Task { await prepareExport() }
                } label: {
                    Label("Prepare account export", systemImage: "archivebox")
                }
            }

            Button {
                Task { await requestSignOut() }
            } label: {
                Label("Sign out", systemImage: "rectangle.portrait.and.arrow.right")
            }

            Button(role: .destructive) {
                confirmDeleteAccount = true
            } label: {
                Label("Delete account", systemImage: "trash")
            }
        }
        .listRowBackground(ReconMainChrome.card)
    }

    private func preparePlanImport(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            let program = try FixedDatePlanImporter.program(from: data, profileID: profile.id)
            if workoutPrograms.contains(where: { $0.id == program.id && $0.isActive }) {
                accountError = "This plan is already active in Recon."
                return
            }
            pendingPlan = program
            confirmPlanImport = true
        } catch {
            accountError = error.localizedDescription
        }
    }

    private func installPendingPlan() {
        guard let program = pendingPlan else { return }
        do {
            try FixedDatePlanInstaller.install(program, for: profile, records: workoutPrograms, in: modelContext)
            pendingPlan = nil
            if case let .authenticated(userID, email) = auth.state, let client = auth.client {
                Task { await syncEngine.sync(userID: userID, email: email, client: client, modelContext: modelContext) }
            }
        } catch {
            modelContext.rollback()
            accountError = error.localizedDescription
        }
    }

    private var syncIcon: String {
        switch syncEngine.state {
        case .idle: "checkmark.icloud"
        case .syncing: "arrow.triangle.2.circlepath.icloud"
        case .failed: "exclamationmark.icloud"
        }
    }

    private var syncLabel: String {
        switch syncEngine.state {
        case .idle:
            syncEngine.lastSyncAt.map { "Updated \($0.formatted(.relative(presentation: .named)))" } ?? "Ready"
        case .syncing: "Syncing"
        case .failed: "Needs attention"
        }
    }

    private func syncNow() async {
        guard case let .authenticated(userID, email) = auth.state, let client = auth.client else { return }
        await syncEngine.sync(userID: userID, email: email, client: client, modelContext: modelContext)
        accountError = syncEngine.lastError
    }

    private func requestSignOut() async {
        await syncNow()
        if syncEngine.pendingChangeCount(modelContext) > 0 {
            confirmDiscardAndSignOut = true
        } else {
            await finishSignOut(discardPending: false)
        }
    }

    private func finishSignOut(discardPending: Bool) async {
        do {
            if discardPending { try syncEngine.discardPendingChanges(modelContext) }
            try await auth.signOut()
            try syncEngine.clearSyncedLocalData(modelContext)
        } catch {
            accountError = error.localizedDescription
        }
    }

    private func prepareExport() async {
        guard case .authenticated = auth.state, let client = auth.client else { return }
        do {
            await syncNow()
            let data = try await syncEngine.exportAccountData(client: client)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("Recon-Export-\(Date.now.formatted(.iso8601.year().month().day())).json")
            try data.write(to: url, options: .atomic)
            exportURL = url
        } catch {
            accountError = error.localizedDescription
        }
    }

    private func deleteAccount() async {
        guard let client = auth.client else { return }
        do {
            try await syncEngine.deleteAccount(client: client)
            try? await auth.signOut()
            try syncEngine.clearSyncedLocalData(modelContext)
        } catch {
            accountError = error.localizedDescription
        }
    }

    private func restartSetup() {
        profiles.forEach(modelContext.delete)
    }
}
