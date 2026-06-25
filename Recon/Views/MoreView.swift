import SwiftData
import SwiftUI

struct MoreView: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var profile: UserProfile
    @Query private var profiles: [UserProfile]

    @State private var confirmRestartSetup = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        ProgressScreen(profile: profile)
                    } label: {
                        Label("Progress", systemImage: "chart.line.uptrend.xyaxis")
                    }

                    NavigationLink {
                        SettingsView(profile: profile)
                    } label: {
                        Label("Settings", systemImage: "gearshape")
                    }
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
            }
            .navigationTitle("More")
            .confirmationDialog("Restart setup?", isPresented: $confirmRestartSetup, titleVisibility: .visible) {
                Button("Go to onboarding", role: .destructive) {
                    restartSetup()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Recon will remove the current profile and show onboarding again.")
            }
        }
    }

    private func restartSetup() {
        profiles.forEach(modelContext.delete)
    }
}
