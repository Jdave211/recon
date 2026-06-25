import SwiftData
import SwiftUI

struct RootView: View {
    @Query(sort: \UserProfile.createdAt) private var profiles: [UserProfile]

    var body: some View {
        if let profile = profiles.first {
            MainTabView(profile: profile)
        } else {
            OnboardingView()
        }
    }
}

struct MainTabView: View {
    @Bindable var profile: UserProfile

    var body: some View {
        TabView {
            DashboardView(profile: profile)
                .tabItem {
                    Label("Today", systemImage: "target")
                }

            FoodLogView()
                .tabItem {
                    Label("Food", systemImage: "fork.knife")
                }

            WorkoutView(profile: profile)
                .tabItem {
                    Label("Workout", systemImage: "figure.strengthtraining.traditional")
                }

            ScheduleCalendarView(profile: profile)
                .tabItem {
                    Label("Calendar", systemImage: "calendar")
                }

            MoreView(profile: profile)
                .tabItem {
                    Label("More", systemImage: "ellipsis")
                }
        }
        .tint(.primary)
    }
}
