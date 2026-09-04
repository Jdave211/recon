import AVFoundation
import PhotosUI
import SwiftData
import SwiftUI
import UIKit

struct AnatomyGoalStudioView: View {
    @Bindable var profile: UserProfile

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \BodyScanRecord.createdAt, order: .reverse) private var scans: [BodyScanRecord]
    @Query private var measurements: [BodyScanMeasurement]
    @Query(sort: \AnatomyGoal.createdAt, order: .reverse) private var goals: [AnatomyGoal]
    @Query private var storedPriorities: [AnatomyRegionPriority]

    @State private var scanService: any BodyScanService = BodyScanServiceFactory.makeDefault()
    @State private var validationService: any BodyCaptureValidationService = VisionBodyCaptureValidationService()
    @State private var frontImageData: Data?
    @State private var sideImageData: Data?
    @State private var frontValidation: BodyCaptureValidation?
    @State private var sideValidation: BodyCaptureValidation?
    @State private var acceptedScanDisclosure = false
    @State private var isProcessing = false
    @State private var errorMessage: String?
    @State private var selectedGoal: GoalType
    @State private var targetWeight: Double
    @State private var morphSettings = AnatomyMorphSettings.neutral
    @State private var priorities: [MuscleRegion: AnatomyPriority] = [:]
    @State private var comparisonMix = 0.0
    @State private var selectedAngle: AnatomyViewAngle = .front
    @State private var goalWasApplied = false
    @State private var confirmsDelete = false
    @State private var didSeedDebugScan = false

    init(profile: UserProfile) {
        self.profile = profile
        let snapshot = profile.snapshot
        _selectedGoal = State(initialValue: snapshot.goal)
        _targetWeight = State(initialValue: snapshot.targetWeightPounds ?? snapshot.currentWeightPounds)
    }

    private var activeScan: BodyScanRecord? {
        scans.first { $0.status == .ready }
    }

    private var activeGoal: AnatomyGoal? {
        goals.first { $0.isActive }
    }

    private var activeMeasurements: [BodyScanMeasurementValue] {
        guard let scanID = activeScan?.id else { return [] }
        return measurements
            .filter { $0.scanID == scanID }
            .map { BodyScanMeasurementValue(name: $0.name, value: $0.value, unit: $0.unit) }
    }

    private var planningSnapshot: ProfileSnapshot {
        var snapshot = profile.snapshot
        snapshot.goal = selectedGoal
        snapshot.targetWeightPounds = targetWeight
        snapshot.anatomyPriorities = priorities
        return snapshot
    }

    private var targetBounds: TargetWeightBounds {
        var snapshot = profile.snapshot
        snapshot.goal = selectedGoal
        snapshot.targetWeightPounds = nil
        return NutritionCalculator.targetWeightBounds(for: snapshot)
    }

    private var currentRenderState: AnatomyRenderState {
        AnatomyMorphEngine.renderState(
            measurements: activeMeasurements,
            heightInches: profile.heightInches,
            weightPounds: profile.currentWeightPounds,
            sex: BiologicalSex(rawValue: profile.sexRaw) ?? .male
        )
    }

    private var goalRenderState: AnatomyRenderState {
        AnatomyMorphEngine.renderState(
            measurements: activeMeasurements,
            heightInches: profile.heightInches,
            weightPounds: targetWeight,
            sex: BiologicalSex(rawValue: profile.sexRaw) ?? .male,
            settings: morphSettings,
            priorities: priorities,
            isGoal: true
        )
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header
                ScrollView {
                    Group {
                        if profile.age < 18 {
                            unavailableView
                        } else if activeScan == nil {
                            captureView
                        } else {
                            studioView
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 40)
                }
                .scrollIndicators(.hidden)
            }
            .reconScreenBackground()
            .toolbar(.hidden, for: .navigationBar)
            .alert("Delete anatomy data?", isPresented: $confirmsDelete) {
                Button("Delete", role: .destructive) { deleteAnatomyData() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes scans, measurements, goal models, and muscle priorities. Your ordinary progress photos and workout history stay intact.")
            }
            .onAppear {
                restoreGoal()
                seedDebugScanIfNeeded()
            }
            .onChange(of: selectedGoal) { _, newGoal in
                let defaultTarget = newGoal == .cut
                    ? profile.currentWeightPounds - 10
                    : profile.currentWeightPounds + 8
                targetWeight = NutritionCalculator.targetWeightBounds(for: planningSnapshot).clamped(defaultTarget)
            }
        }
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Anatomy goal")
                    .font(.system(size: 27, weight: .bold))
                Text("Current shape. Clear training priorities.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if activeScan != nil {
                Menu {
                    Button("Delete anatomy data", role: .destructive) { confirmsDelete = true }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.headline.weight(.bold))
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Anatomy goal options")
            }
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.headline.weight(.bold))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close anatomy goal")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var unavailableView: some View {
        VStack(spacing: 18) {
            Image(systemName: "person.crop.circle.badge.exclamationmark")
                .font(.system(size: 54))
                .foregroundStyle(ReconTheme.accentBright)
            Text("Anatomy goals are available at 18")
                .font(.title2.weight(.bold))
            Text("Weight, food, workout, and progress tracking remain available without body scanning.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 80)
    }

    private var captureView: some View {
        VStack(alignment: .leading, spacing: 24) {
            AnatomyRendererView(
                current: currentRenderState,
                goal: currentRenderState,
                mix: 0,
                angle: .front
            )
            .frame(height: 330)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 7) {
                Text("BUILD YOUR BASELINE")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(ReconTheme.accentBright)
                Text("Two photos shape one private anatomy illustration.")
                    .font(.title2.weight(.bold))
                Text("Use a front and right-side photo with your full body visible. Recon checks framing before anything is uploaded.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 12) {
                AnatomyPhotoSlot(
                    title: "Front",
                    systemImage: "figure.stand",
                    imageData: $frontImageData,
                    validation: frontValidation
                ) { data in validate(data, isFront: true) }
                AnatomyPhotoSlot(
                    title: "Right side",
                    systemImage: "figure.walk",
                    imageData: $sideImageData,
                    validation: sideValidation
                ) { data in validate(data, isFront: false) }
            }

            VStack(alignment: .leading, spacing: 10) {
                Label("Your scan photos are sent to Bodygram only when you start a live scan.", systemImage: "lock.shield.fill")
                Label("Progress check-in photos stay separate and are never uploaded automatically.", systemImage: "iphone")
                Label("Recon never scores your body or diagnoses health from an image.", systemImage: "eye.slash.fill")
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            Toggle("I agree to this scan processing", isOn: $acceptedScanDisclosure)
                .font(.subheadline.weight(.bold))
                .tint(ReconTheme.accentBright)

            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(ReconTheme.accentBright)
            }

            Button {
                buildScan(includePhotos: true)
            } label: {
                ReconActionLabel(
                    title: isProcessing ? "BUILDING VIEW" : "BUILD ANATOMY VIEW",
                    systemImage: isProcessing ? "hourglass" : "figure.stand"
                )
            }
            .buttonStyle(.plain)
            .disabled(!canSubmitPhotos || isProcessing)
            .opacity(canSubmitPhotos ? 1 : 0.45)

            Button("USE PROFILE MEASUREMENTS ONLY") {
                buildScan(includePhotos: false)
            }
            .buttonStyle(.plain)
            .font(.caption.weight(.bold))
            .foregroundStyle(acceptedScanDisclosure ? ReconTheme.warmWhite : Color.secondary)
            .frame(maxWidth: .infinity, minHeight: 44)
            .disabled(!acceptedScanDisclosure || isProcessing)
        }
    }

    private var studioView: some View {
        VStack(alignment: .leading, spacing: 26) {
            HStack {
                Picker("Anatomy state", selection: currentGoalSelection) {
                    Text("Current").tag(false)
                    Text("Goal").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 220)
                Spacer()
                Label("Anatomy view", systemImage: "figure.strengthtraining.traditional")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
            }

            AnatomyRendererView(
                current: currentRenderState,
                goal: goalRenderState,
                mix: comparisonMix,
                angle: selectedAngle,
                sex: BiologicalSex(rawValue: profile.sexRaw) ?? .male,
                onRegionTap: cyclePriority
            )
            .frame(height: 390)
            .clipShape(Rectangle())

            HStack(spacing: 8) {
                ForEach(AnatomyViewAngle.allCases) { angle in
                    Button {
                        withAnimation(.snappy) { selectedAngle = angle }
                    } label: {
                        Image(systemName: angleIcon(angle))
                            .frame(maxWidth: .infinity, minHeight: 42)
                            .foregroundStyle(selectedAngle == angle ? .white : .secondary)
                            .background(selectedAngle == angle ? ReconTheme.accent : Color.clear, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(angle.title + " anatomy view")
                }
            }
            .frame(maxWidth: 190)
            .frame(maxWidth: .infinity)

            VStack(spacing: 6) {
                Slider(value: $comparisonMix, in: 0...1)
                    .tint(ReconTheme.accentBright)
                HStack {
                    Text("CURRENT")
                    Spacer()
                    Text("GOAL")
                }
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
            }

            Divider()

            VStack(alignment: .leading, spacing: 16) {
                sectionTitle("Set the direction", detail: "Weight anchors the plan. Shape controls only change this anatomy visualization.")

                Picker("Goal", selection: $selectedGoal) {
                    ForEach(GoalType.allCases) { goal in
                        Text(goal.title).tag(goal)
                    }
                }
                .pickerStyle(.segmented)

                HStack(alignment: .firstTextBaseline) {
                    Text("Target weight")
                        .font(.headline.weight(.bold))
                    Spacer()
                    Text(targetWeight.formatted(.number.precision(.fractionLength(1))))
                        .font(.system(size: 29, weight: .bold))
                    Text("lb")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                }
                Slider(value: $targetWeight, in: targetBounds.range, step: 0.5)
                    .tint(ReconTheme.accentBright)
                    .disabled(!targetBounds.isFeasible)

                let timeline = NutritionCalculator.goalTimeline(for: planningSnapshot)
                Label(timeline.summary, systemImage: "calendar.badge.clock")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            VStack(alignment: .leading, spacing: 16) {
                sectionTitle("Shape direction", detail: "Adjust the drawing to express your goal, never a promised outcome.")
                MorphSlider(title: "Leaner torso", value: $morphSettings.leanerTorso, icon: "arrow.down.left.and.arrow.up.right")
                MorphSlider(title: "Upper-body development", value: $morphSettings.upperBodyDevelopment, icon: "figure.strengthtraining.traditional")
                MorphSlider(title: "Lower-body development", value: $morphSettings.lowerBodyDevelopment, icon: "figure.stairs")
            }

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                sectionTitle("Training priorities", detail: "Priority adds controlled weekly working sets without removing balanced training.")
                ForEach(MuscleRegion.allCases) { region in
                    HStack {
                        Text(region.title)
                            .font(.subheadline.weight(.bold))
                        Spacer()
                        Menu {
                            ForEach(AnatomyPriority.allCases) { priority in
                                Button(priority.title) { priorities[region] = priority }
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(priorityColor(priorities[region] ?? .maintain))
                                    .frame(width: 8, height: 8)
                                Text((priorities[region] ?? .maintain).title)
                                    .font(.caption.weight(.bold))
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.caption2.weight(.bold))
                            }
                            .foregroundStyle(ReconTheme.warmWhite)
                        }
                    }
                    .frame(minHeight: 46)
                    .overlay(alignment: .bottom) { Divider() }
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Label("Visualization, not a guaranteed outcome", systemImage: "info.circle.fill")
                    .font(.caption.weight(.bold))
                Text("Recon uses your confirmed target weight and training priorities. The drawing itself never calculates your plan.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(ReconTheme.accentBright)
            }

            Button {
                applyGoal()
            } label: {
                ReconActionLabel(
                    title: goalWasApplied ? "PLAN UPDATED" : (isProcessing ? "UPDATING MODEL" : "APPLY TO MY PLAN"),
                    systemImage: goalWasApplied ? "checkmark.circle.fill" : "arrow.right"
                )
            }
            .buttonStyle(.plain)
            .disabled(isProcessing || !targetBounds.contains(targetWeight))
        }
    }

    private var currentGoalSelection: Binding<Bool> {
        Binding(
            get: { comparisonMix >= 0.5 },
            set: { showsGoal in
                withAnimation(.snappy) { comparisonMix = showsGoal ? 1 : 0 }
            }
        )
    }

    private var canSubmitPhotos: Bool {
        acceptedScanDisclosure
            && frontImageData != nil
            && sideImageData != nil
            && frontValidation?.isValid == true
            && sideValidation?.isValid == true
    }

    private func validate(_ data: Data?, isFront: Bool) {
        guard let data else {
            if isFront { frontValidation = nil } else { sideValidation = nil }
            return
        }
        Task {
            let result = await validationService.validate(imageData: data)
            if isFront { frontValidation = result } else { sideValidation = result }
        }
    }

    private func buildScan(includePhotos: Bool) {
        guard acceptedScanDisclosure else { return }
        isProcessing = true
        errorMessage = nil
        Task {
            do {
                let input = BodyScanInput(
                    age: profile.age,
                    sex: BiologicalSex(rawValue: profile.sexRaw) ?? .male,
                    heightInches: profile.heightInches,
                    weightPounds: profile.currentWeightPounds,
                    frontImageData: includePhotos ? frontImageData : nil,
                    sideImageData: includePhotos ? sideImageData : nil
                )
                let session = try await scanService.createSession(input: input)
                let result = try await scanService.fetchResult(sessionID: session.id)
                persist(result: result, sourcePhotosWereUploaded: includePhotos)
            } catch {
                errorMessage = error.localizedDescription
            }
            isProcessing = false
        }
    }

    private func persist(result: BodyScanResult, sourcePhotosWereUploaded: Bool) {
        let nextDate = Calendar.current.date(byAdding: .day, value: AnatomyMorphEngine.rescanIntervalDays, to: .now)
        let scan = BodyScanRecord(
            providerID: result.providerScanID,
            completedAt: .now,
            nextEligibleScanDate: nextDate,
            provider: result.provider,
            status: result.status,
            heightInches: profile.heightInches,
            weightPounds: profile.currentWeightPounds,
            topologySignature: result.topologySignature,
            failureMessage: result.failureMessage,
            sourcePhotosWereUploaded: sourcePhotosWereUploaded,
            currentGeometryData: result.geometryData
        )
        modelContext.insert(scan)
        result.measurements.forEach { value in
            modelContext.insert(BodyScanMeasurement(scanID: scan.id, name: value.name, value: value.value, unit: value.unit))
        }
        comparisonMix = ProcessInfo.processInfo.arguments.contains("-reconAnatomyStudioDemo") ? 1 : 0
        try? modelContext.save()
    }

    private func applyGoal() {
        guard targetBounds.contains(targetWeight) else { return }
        isProcessing = true
        errorMessage = nil
        Task {
            var providerGoal: BodyScanResult?
            if let providerScanID = activeScan?.providerID {
                do {
                    providerGoal = try await scanService.createGoalAvatar(
                        providerScanID: providerScanID,
                        targetWeightPounds: targetWeight,
                        adjustments: AnatomyMorphEngine.measurementAdjustments(settings: morphSettings, priorities: priorities)
                    )
                } catch {
                    errorMessage = "Your plan was saved locally. The provider goal model could not be refreshed."
                }
            }
            completeGoalApplication(providerGoal: providerGoal)
            isProcessing = false
        }
    }

    private func cyclePriority(_ region: MuscleRegion) {
        let next: AnatomyPriority
        switch priorities[region] ?? .maintain {
        case .maintain: next = .prioritize
        case .prioritize: next = .highPriority
        case .highPriority: next = .maintain
        }
        priorities[region] = next
        withAnimation(.snappy) { comparisonMix = 1 }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func completeGoalApplication(providerGoal: BodyScanResult?) {
        goals.filter(\.isActive).forEach { $0.isActive = false }

        var snapshot = profile.snapshot
        snapshot.goal = selectedGoal
        snapshot.targetWeightPounds = targetWeight
        snapshot.anatomyPriorities = priorities.filter { $0.value != .maintain }
        profile.apply(snapshot: snapshot)

        let tomorrow = Calendar.current.date(
            byAdding: .day,
            value: 1,
            to: Calendar.current.startOfDay(for: .now)
        ) ?? .now
        let revision = ProgressEngine.makeInitialRevision(profile: snapshot, on: tomorrow)
        revision.sourceRaw = PlanRevisionSource.anatomyGoal.rawValue
        revision.rationale = "Anatomy goal: \(prioritySummary)"
        modelContext.insert(revision)

        let goal = AnatomyGoal(
            scanID: activeScan?.id,
            appliedAt: .now,
            goal: selectedGoal,
            targetWeightPounds: targetWeight,
            desiredTimelineWeeks: snapshot.desiredTimelineWeeks,
            morphSettings: AnatomyMorphEngine.capped(morphSettings),
            providerGoalID: providerGoal?.providerScanID,
            goalTopologySignature: providerGoal?.topologySignature,
            planRevisionID: revision.id,
            goalGeometryData: providerGoal?.geometryData
        )
        modelContext.insert(goal)
        priorities.filter { $0.value != .maintain }.forEach { region, priority in
            modelContext.insert(AnatomyRegionPriority(goalID: goal.id, region: region, priority: priority))
        }
        try? modelContext.save()
        comparisonMix = 1
        goalWasApplied = true
    }

    private var prioritySummary: String {
        let names = priorities
            .filter { $0.value != .maintain }
            .map { $0.key.title }
            .sorted()
        return names.isEmpty ? "balanced training" : names.joined(separator: ", ")
    }

    private func restoreGoal() {
        guard let goal = activeGoal else {
            priorities = profile.snapshot.anatomyPriorities
            return
        }
        selectedGoal = goal.goal
        targetWeight = goal.targetWeightPounds
        morphSettings = goal.morphSettings
        priorities = Dictionary(uniqueKeysWithValues: storedPriorities
            .filter { $0.goalID == goal.id }
            .map { ($0.region, $0.priority) })
    }

    private func seedDebugScanIfNeeded() {
#if DEBUG
        guard ProcessInfo.processInfo.arguments.contains("-reconAnatomyStudioDemo") else { return }

        priorities[.chest] = .highPriority
        priorities[.shoulders] = .prioritize
        priorities[.arms] = .prioritize
        priorities[.quads] = .prioritize
        morphSettings = AnatomyMorphSettings(
            leanerTorso: 0.45,
            upperBodyDevelopment: 0.65,
            lowerBodyDevelopment: 0.35
        )
        comparisonMix = 1
        if ProcessInfo.processInfo.arguments.contains("-reconAnatomySide") {
            selectedAngle = .side
        } else if ProcessInfo.processInfo.arguments.contains("-reconAnatomyBack") {
            selectedAngle = .back
        }

        guard !didSeedDebugScan, activeScan == nil else { return }
        didSeedDebugScan = true
        acceptedScanDisclosure = true
        buildScan(includePhotos: false)
#endif
    }

    private func deleteAnatomyData() {
        let providerIDs = scans.compactMap(\.providerID) + goals.compactMap(\.providerGoalID)
        Task {
            for providerID in providerIDs {
                try? await scanService.deleteScan(providerScanID: providerID)
            }
        }
        storedPriorities.forEach(modelContext.delete)
        goals.forEach(modelContext.delete)
        measurements.forEach(modelContext.delete)
        scans.forEach(modelContext.delete)
        var snapshot = profile.snapshot
        snapshot.anatomyPriorities = [:]
        profile.apply(snapshot: snapshot)
        try? modelContext.save()
    }

    private func sectionTitle(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.title3.weight(.bold))
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func angleIcon(_ angle: AnatomyViewAngle) -> String {
        switch angle {
        case .front: "person.fill"
        case .side: "figure.stand"
        case .back: "person.fill"
        }
    }

    private func priorityColor(_ priority: AnatomyPriority) -> Color {
        switch priority {
        case .maintain: .secondary
        case .prioritize: ReconTheme.mutedRed
        case .highPriority: ReconTheme.accentBright
        }
    }
}

@MainActor
private struct AnatomyPhotoSlot: View {
    var title: String
    var systemImage: String
    @Binding var imageData: Data?
    var validation: BodyCaptureValidation?
    var onChange: (Data?) -> Void

    @State private var selection: PhotosPickerItem?
    @State private var showsCamera = false
    @State private var cameraMessage: String?

    var body: some View {
        let selectedImageData = imageData
        let outlineColor = borderColor
        return VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                PhotosPicker(selection: $selection, matching: .images) {
                    ZStack {
                        if let selectedImageData, let image = UIImage(data: selectedImageData) {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                        } else {
                            VStack(spacing: 9) {
                                Image(systemName: systemImage)
                                    .font(.title2)
                                Text(title)
                                    .font(.caption.weight(.bold))
                            }
                            .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 178)
                    .clipped()
                    .overlay {
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(outlineColor, style: StrokeStyle(lineWidth: 1, dash: selectedImageData == nil ? [5] : []))
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)

                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button(action: requestCamera) {
                        Image(systemName: "camera.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.black)
                            .frame(width: 34, height: 34)
                            .background(.white, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .padding(8)
                    .accessibilityLabel("Take \(title.lowercased()) photo")
                }
            }

            if let issue = validation?.issues.first {
                Text(issue.message)
                    .font(.caption2)
                    .foregroundStyle(ReconTheme.accentBright)
                    .fixedSize(horizontal: false, vertical: true)
            } else if validation?.isValid == true {
                Label("Ready", systemImage: "checkmark.circle.fill")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.green)
            } else if let cameraMessage {
                Text(cameraMessage)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .onChange(of: selection) { _, item in
            guard let item else { return }
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self) else { return }
                let sanitized = sanitize(data) ?? data
                imageData = sanitized
                onChange(sanitized)
            }
        }
        .fullScreenCover(isPresented: $showsCamera) {
            AnatomyCameraCaptureView { data in
                guard let data, let sanitized = sanitize(data) else { return }
                imageData = sanitized
                onChange(sanitized)
            }
            .ignoresSafeArea()
        }
    }

    private var borderColor: Color {
        if validation?.isValid == true { return .green.opacity(0.7) }
        if validation?.issues.isEmpty == false { return ReconTheme.accentBright }
        return Color.white.opacity(0.18)
    }

    private func sanitize(_ data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let maxDimension: CGFloat = 1_600
        let scale = min(1, maxDimension / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
            .jpegData(compressionQuality: 0.82)
    }

    private func requestCamera() {
        cameraMessage = nil
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            showsCamera = true
        case .notDetermined:
            Task {
                let granted = await AVCaptureDevice.requestAccess(for: .video)
                if granted {
                    showsCamera = true
                } else {
                    cameraMessage = "Camera access is unavailable. Choose an existing photo instead."
                }
            }
        case .denied, .restricted:
            cameraMessage = "Camera access is unavailable. Choose an existing photo instead."
        @unknown default:
            cameraMessage = "Camera access is unavailable. Choose an existing photo instead."
        }
    }
}

@MainActor
private struct AnatomyCameraCaptureView: UIViewControllerRepresentable {
    @Environment(\.dismiss) private var dismiss
    var onCapture: (Data?) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let controller = UIImagePickerController()
        controller.sourceType = .camera
        controller.cameraCaptureMode = .photo
        controller.cameraDevice = .rear
        controller.delegate = context.coordinator
        controller.modalPresentationStyle = .fullScreen
        return controller
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        var parent: AnatomyCameraCaptureView

        init(parent: AnatomyCameraCaptureView) {
            self.parent = parent
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            let data = (info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.9)
            parent.onCapture(data)
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

private struct MorphSlider: View {
    var title: String
    @Binding var value: Double
    var icon: String

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Label(title, systemImage: icon)
                    .font(.subheadline.weight(.bold))
                Spacer()
                Text(value == 0 ? "Neutral" : value < 0.5 ? "Subtle" : "Focused")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
            }
            Slider(value: $value, in: 0...1, step: 0.1)
                .tint(ReconTheme.accentBright)
        }
    }
}

private struct ReconActionLabel: View {
    var title: String
    var systemImage: String

    var body: some View {
        HStack {
            Image(systemName: systemImage)
            Text(title)
            Spacer()
            Image(systemName: "arrow.right")
        }
        .font(.subheadline.weight(.bold))
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: 52)
        .background(ReconTheme.accent, in: RoundedRectangle(cornerRadius: 8))
    }
}
