import SwiftUI
import UIKit

struct ExerciseLibraryView: View {
    var profile: UserProfile?

    @State private var query = ""
    @State private var selectedCategory = "All"
    @State private var catalog = ExerciseCatalogService.loadCatalog()

    private let categories = ["All", "Strength", "Cardio", "Mobility"]

    private var visibleExercises: [CatalogExercise] {
        let categoryFiltered = selectedCategory == "All" ? catalog : catalog.filter { $0.category == selectedCategory }
        return Array(ExerciseCatalogService.search(query, in: categoryFiltered).prefix(120))
    }

    private var recommended: [CatalogExercise] {
        guard let profile else { return [] }
        return ExerciseCatalogService.recommendedExercises(for: profile.snapshot, limit: 12)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !recommended.isEmpty && query.isEmpty && selectedCategory == "All" {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Recommended for your setup")
                                .font(.headline)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 12) {
                                    ForEach(recommended) { exercise in
                                        NavigationLink {
                                            ExerciseDetailView(exercise: exercise)
                                        } label: {
                                            ExercisePosterCard(exercise: exercise)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }

                    Picker("Category", selection: $selectedCategory) {
                        ForEach(categories, id: \.self) { category in
                            Text(category).tag(category)
                        }
                    }
                    .pickerStyle(.segmented)

                    LazyVStack(spacing: 12) {
                        ForEach(visibleExercises) { exercise in
                            NavigationLink {
                                ExerciseDetailView(exercise: exercise)
                            } label: {
                                ExerciseRow(exercise: exercise)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(16)
            }
            .navigationTitle("Library")
            .searchable(text: $query, prompt: "Search exercises")
        }
    }
}

struct ExercisePosterCard: View {
    var exercise: CatalogExercise

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ExerciseImageView(exercise: exercise)
                .frame(width: 150, height: 110)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text(exercise.name)
                .font(.caption.weight(.semibold))
                .lineLimit(2)
            Text(exercise.primaryMuscles.prefix(2).joined(separator: ", "))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(width: 150, alignment: .leading)
    }
}

struct ExerciseRow: View {
    var exercise: CatalogExercise

    var body: some View {
        HStack(spacing: 12) {
            ExerciseImageView(exercise: exercise)
                .frame(width: 86, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(exercise.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                Text("\(exercise.category) • \(exercise.equipmentLabel)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(exercise.primaryMuscles.prefix(3).joined(separator: ", "))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

struct ExerciseDetailView: View {
    var exercise: CatalogExercise

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                TabView {
                    ForEach(exercise.allImageNames, id: \.self) { imageName in
                        ExerciseImageView(imageName: imageName, fallbackURLs: exercise.imageURLs)
                            .scaledToFit()
                            .padding(8)
                    }
                }
                .frame(height: 300)
                .tabViewStyle(.page)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                VStack(alignment: .leading, spacing: 8) {
                    Text(exercise.name)
                        .font(.title.bold())
                    Text("\(exercise.category) • \(exercise.equipmentLabel)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(exercise.primaryMuscles.joined(separator: ", "))
                        .font(.subheadline.weight(.medium))
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Instructions")
                        .font(.headline)
                    Text(exercise.instructions)
                        .font(.body)
                        .foregroundStyle(.secondary)
                }

                Text("\(exercise.source) • \(exercise.license)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
        }
        .navigationTitle("Exercise")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ExerciseImageView: View {
    var imageName: String?
    var fallbackURLs: [String]

    init(exercise: CatalogExercise) {
        self.imageName = exercise.localImageNames.first
        self.fallbackURLs = exercise.imageURLs
    }

    init(imageName: String?, fallbackURLs: [String]) {
        self.imageName = imageName
        self.fallbackURLs = fallbackURLs
    }

    var body: some View {
        if let imageName, let uiImage = BundleImageLoader.load(imageName) {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFill()
                .background(.white)
        } else if let firstURL = fallbackURLs.first, let url = URL(string: firstURL) {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFill().background(.white)
                case .failure:
                    placeholder
                case .empty:
                    SwiftUI.ProgressView()
                @unknown default:
                    placeholder
                }
            }
        } else {
            placeholder
        }
    }

    private var placeholder: some View {
        ZStack {
            Rectangle()
                .fill(.background.secondary)
            Image(systemName: "figure.strengthtraining.traditional")
                .font(.title2)
                .foregroundStyle(.secondary)
        }
    }
}

enum BundleImageLoader {
    static func load(_ name: String) -> UIImage? {
        guard let url = Bundle.main.url(forResource: name, withExtension: nil) else {
            return nil
        }
        return UIImage(contentsOfFile: url.path)
    }
}

private extension CatalogExercise {
    var equipmentLabel: String {
        switch equipment {
        case "fullGym": "Full gym"
        case "dumbbells": "Dumbbells"
        case "bodyweight": "Bodyweight"
        default: equipment
        }
    }

    var allImageNames: [String] {
        localImageNames.isEmpty ? imageURLs : localImageNames
    }
}
