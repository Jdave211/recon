import SwiftUI
import UIKit
import ImageIO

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
            .reconScreenBackground()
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
        .reconCard()
    }
}

struct ExerciseDetailView: View {
    var exercise: CatalogExercise

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                TabView {
                    ForEach(exercise.allImageNames, id: \.self) { imageName in
                        ExerciseImageView(imageName: imageName, fallbackURLs: exercise.imageURLs, contentMode: .fit)
                            .scaledToFit()
                            .padding(8)
                    }
                }
                .frame(height: 300)
                .tabViewStyle(.page)
                .reconCard()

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
        .reconScreenBackground()
        .navigationTitle("Exercise")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ExerciseImageView: View {
    @State private var loaded: LoadedImage?
    var imageName: String?
    var fallbackURLs: [String]
    var contentMode: ContentMode

    private struct Request: Hashable {
        var name: String?
        var pixels: Int
    }
    private struct LoadedImage {
        var request: Request
        var image: UIImage?
    }
    private var request: Request { Request(name: imageName, pixels: contentMode == .fit ? 1024 : 384) }

    init(exercise: CatalogExercise, contentMode: ContentMode = .fill) {
        self.imageName = exercise.localImageNames.first
        self.fallbackURLs = exercise.imageURLs
        self.contentMode = contentMode
    }

    init(imageName: String?, fallbackURLs: [String], contentMode: ContentMode = .fill) {
        self.imageName = imageName
        self.fallbackURLs = fallbackURLs
        self.contentMode = contentMode
    }

    var body: some View {
        Group {
            if loaded?.request == request, let uiImage = loaded?.image {
                Image(uiImage: uiImage)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .background(.white)
            } else if (imageName == nil || loaded?.request == request),
                      let firstURL = fallbackURLs.first, let url = URL(string: firstURL) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().aspectRatio(contentMode: contentMode).background(.white)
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
        .task(id: request) {
            let requested = request
            guard let name = requested.name else { return }
            let image = await BundleImageLoader.shared.image(named: name, maximumPixelSize: requested.pixels)
            guard !Task.isCancelled else { return }
            loaded = LoadedImage(request: requested, image: image)
        }
    }

    private var placeholder: some View {
        ZStack {
            Rectangle()
                .fill(ReconTheme.surface)
            Image(systemName: "figure.strengthtraining.traditional")
                .font(.title2)
                .foregroundStyle(.secondary)
        }
    }
}

/// Serial, off-main decoding prevents a scrolling list from starting a decode storm.
/// NSCache bounds decoded memory and can evict images under memory pressure.
actor BundleImageLoader {
    static let shared = BundleImageLoader()
    private let cache = NSCache<NSString, UIImage>()
    private var missing = Set<String>()

    init() {
        cache.totalCostLimit = 32 * 1024 * 1024
        cache.countLimit = 80
    }

    func image(named name: String, maximumPixelSize: Int) -> UIImage? {
        guard !Task.isCancelled else { return nil }
        let pixels = min(max(maximumPixelSize, 1), 2048)
        let key = "\(pixels):\(name)" as NSString
        if let image = cache.object(forKey: key) { return image }
        guard !missing.contains(name) else { return nil }
        guard let url = Bundle.main.url(forResource: name, withExtension: nil),
              let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: pixels,
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary) else {
            if missing.count >= 128 { missing.removeAll(keepingCapacity: true) }
            missing.insert(name)
            return nil
        }
        let image = UIImage(cgImage: thumbnail)
        cache.setObject(image, forKey: key, cost: thumbnail.bytesPerRow * thumbnail.height)
        return image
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
