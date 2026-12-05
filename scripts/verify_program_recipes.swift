// Native macOS core verification (not iOS UI/device verification).
// Compile with the production Domain + planning service Swift files.
import Foundation
import CryptoKit
import SwiftData

@main
struct VerifyProgramRecipes {
    @MainActor
    static func main() throws {
        let catalog = ExerciseCatalogService.loadCatalog()
        precondition(!catalog.isEmpty, "Place exercises.normalized.json beside this executable")
        if CommandLine.arguments.contains("--performance") {
            try benchmarkRendering()
            return
        }
        if CommandLine.arguments.contains("--swap-audit") {
            var profile = ProfileSnapshot.preview
            profile.experience = .intermediate
            profile.equipment = [.fullGym]
            let reviewed = catalog.filter { $0.isReviewedForPlans && $0.force != "static" }
            var covered: [String: Int] = [:]
            var gaps: [String: [String]] = [:]
            for exercise in reviewed {
                let item = WorkoutItem(id: exercise.id, title: exercise.name, detail: "", category: "Strength", estimatedMinutes: 5,
                    prescribedSets: 3, minimumReps: 8, maximumReps: 8, loadBasis: exercise.resolvedLoadBasis)
                for equipment in WorkoutSwapEquipment.allCases {
                    let options = WorkoutSubstitutionEngine.alternatives(for: item, in: [item], profile: profile, equipment: equipment, catalog: catalog)
                    if options.isEmpty { gaps[equipment.rawValue, default: []].append(item.id) }
                    else { covered[equipment.rawValue, default: 0] += 1 }
                    precondition(options.allSatisfy { $0.exercise.substitutionRole == exercise.substitutionRole })
                }
            }
            let report: [String: Any] = ["catalogTotal": catalog.count, "reviewedDynamicExercises": reviewed.count,
                "context": "Intermediate user, 3 sets of 8, no other exercises in the session; bodyweight means no equipment",
                "covered": covered, "gaps": gaps]
            let data = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
            print(String(decoding: data, as: UTF8.self))
            return
        }
        if CommandLine.arguments.contains("--selector-replay") {
            try verifySelectorWire(catalog: catalog)
            return
        }
        var checked = 0
        var exportedBlueprints: [PlanBlueprint] = []
        for programID in TrainingProgramID.allCases {
            for days in 2...6 {
                for equipment: Set<EquipmentAccess> in [[.fullGym], [.dumbbells], [.bodyweight]] {
                    var profile = ProfileSnapshot.preview
                    if CommandLine.arguments.contains("--beginner") { profile.experience = .beginner }
                    if CommandLine.arguments.contains("--bulk") { profile.goal = .bulk }
                    profile.equipment = equipment
                    if CommandLine.arguments.contains("--short") { profile.gymSessionMinutes = 30 }
                    profile.preferredTrainingWeekdays = Set([2, 3, 4, 5, 6, 7].prefix(days))
                    profile.desiredTimelineWeeks = 12
                    let blueprint = PlanBlueprintBuilder.make(for: profile, programID: programID, liftingRecency: CommandLine.arguments.contains("--never-trained") ? "neverLifted" : nil)
                    if CommandLine.arguments.contains("--export-blueprints") {
                        exportedBlueprints.append(blueprint)
                        continue
                    }
                    let split = blueprint.splitOptions[0]
                    let label = "\(programID.rawValue)/\(days)/\(equipment)"
                    precondition(split.sessions.count == blueprint.trainingWeekdays.count, label)
                    let upper: Set<ExerciseMovementPattern> = [.horizontalPush, .verticalPush, .horizontalPull, .verticalPull, .armAccessory]
                    let lower: Set<ExerciseMovementPattern> = [.squat, .hinge, .singleLeg, .kneeFlexion, .calfRaise]
                    let coverage = WeeklyProgramDesigner.weeklySets(split.sessions)
                    for muscle: MuscleRegion in [.chest, .back, .quads, .hamstrings] {
                        precondition(coverage[muscle, default: 0] >= 2, "Missing weekly \(muscle): \(label)")
                    }
                    for session in split.sessions {
                        let key = String(session.id.dropFirst(programID.rawValue.count + 1))
                        let patterns = Set(session.slots.flatMap(\.acceptedPatterns))
                        if key.contains("upper") { precondition(patterns.isDisjoint(with: lower), label) }
                        if key.contains("lower") || key.contains("legs") { precondition(patterns.isDisjoint(with: upper), label) }
                        if key.hasPrefix("push") { precondition(patterns.isDisjoint(with: [.horizontalPull, .verticalPull, .hinge]), label) }
                        if key.hasPrefix("pull"), split.title.contains("Push") { precondition(patterns.isDisjoint(with: [.horizontalPush, .verticalPush]), label) }
                    }
                    var selections = try split.sessions.map { session in
                        var ids = Set<String>()
                        let choices = try session.slots.map { slot in
                            precondition(slot.minimumReps == slot.maximumReps, label)
                            guard let candidate = ExerciseCatalogService.planCandidates(for: slot, blueprint: blueprint, excluding: ids).first else {
                                throw VerificationFailure(message: "No unique candidate: \(label), \(slot.id)")
                            }
                            ids.insert(candidate.id)
                            return AIExerciseSelection(slotID: slot.id, catalogExerciseID: candidate.id, substitutionIDs: [], selectionReason: "Core verification")
                        }
                        return AISessionSelection(sessionID: session.id, title: session.title, exercises: choices)
                    }
                    let primaries = Set(selections.flatMap(\.exercises).map(\.catalogExerciseID))
                    for sessionIndex in selections.indices {
                        for slotIndex in selections[sessionIndex].exercises.indices {
                            let slot = split.sessions[sessionIndex].slots[slotIndex]
                            selections[sessionIndex].exercises[slotIndex].substitutionIDs = ExerciseCatalogService.planCandidates(for: slot, blueprint: blueprint, excluding: primaries, limit: 3).map(\.id)
                        }
                    }
                    let selection = AIPlanSelection(selectedSplitID: split.id, sessions: selections,
                        rationale: "Core verification", sourceIDs: ["verification"], model: "verification", providerRequestID: nil,
                        loadEstimates: blueprint.loadContext.map { context in
                            let ids = Set(selections.flatMap(\.exercises).flatMap { [$0.catalogExerciseID] + $0.substitutionIDs })
                            return catalog.filter { ids.contains($0.id) }.map {
                                AIExerciseLoadEstimate(catalogExerciseID: $0.id, loadPounds: StartingLoadPolicy.limit(for: $0, context: context),
                        progression: context.forecastVersion == nil ? nil : LoadProgressionForecast(gainPercentPerExposure: 2, maximumGainPercent: 30, adaptationExposures: 2))
                            }
                        })
                    let program = try WorkoutProgramValidator.materialize(selection: selection, blueprint: blueprint,
                        profileID: UUID(), requestHash: "verification", catalog: catalog)
                    try WorkoutProgramValidator.validate(program, blueprint: blueprint, catalog: catalog)
                    for week in 1...12 {
                        for exercise in program.sessions(forWeek: week).flatMap(\.exercises) {
                            precondition(exercise.minimumReps == exercise.maximumReps, label)
                            precondition(!exercise.detail.contains("–"), label)
                            precondition(exercise.workoutItem.startingLoadPounds != nil, "Missing weight: \(label)")
                            if profile.experience == .beginner { precondition((exercise.targetRepsInReserve ?? 0) >= 3, label) }
                            if exercise.loadBasis == .bodyweight, program.block(forWeek: week)?.isRecovery != true,
                               let opening = program.blocks.first?.sessions.flatMap(\.exercises).first(where: { $0.slotID == exercise.slotID }) {
                                precondition(exercise.maximumReps >= opening.maximumReps, "Unloaded progression regressed: \(label)")
                            }
                        }
                    }
                    checked += 1
                }
            }
        }
        if !exportedBlueprints.isEmpty {
            FileHandle.standardOutput.write(try JSONEncoder().encode(exportedBlueprints))
            return
        }
        print("PASS: \(checked) real compiler/materializer configurations, 12 weeks each; \(CommandLine.arguments.dropFirst())")
        verifyProgression()
    }

    @MainActor
    static func benchmarkRendering() throws {
        // Keep the golden projection independent of the machine's daylight-saving zone.
        if let utc = TimeZone(secondsFromGMT: 0) { NSTimeZone.default = utc }
        struct Sample: Decodable { var id: String; var program: GeneratedWorkoutProgram }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let samples = try decoder.decode([Sample].self, from: Data(contentsOf: URL(fileURLWithPath: "Recon/Resources/plan-audit-samples.json")))
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        var digest = SHA256()
        for sample in samples {
            for week in 1...sample.program.durationWeeks {
                digest.update(data: try encoder.encode(sample.program.sessions(forWeek: week)))
            }
        }
        let fingerprint = digest.finalize().map { String(format: "%02x", $0) }.joined()
        print("All sample weeks fingerprint: \(fingerprint)")
        // Captured from the unoptimized implementation. Covers all six plans and every
        // week, including deloads, alternatives, bodyweight rep growth and time budgets.
        precondition(fingerprint == "1dabc6f3819b23ac1c8958c31e2932aae0d17243d9fc0bd8350cdfd8ff6e8641", "Projection output changed")
        let container = try ModelContainer(for: WorkoutProgramRecord.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let record = try WorkoutProgramRecord(program: samples[0].program)
        let initial = record.program
        precondition(initial != nil && initial == record.program)
        try record.updateTrainingWeekdays([2, 4, 6])
        precondition(record.program?.trainingWeekdays == [2, 4, 6])
        let validPayload = record.payload
        record.payload = Data("invalid".utf8)
        precondition(record.program == nil && record.program == nil)
        record.payload = validPayload
        container.mainContext.insert(record)
        try container.mainContext.save()
        let reloaded = try ModelContext(container).fetch(FetchDescriptor<WorkoutProgramRecord>()).first
        precondition(reloaded?.program == record.program && reloaded?.program?.trainingWeekdays == [2, 4, 6])
        let separate = try WorkoutProgramRecord(program: samples[0].program)
        precondition(separate.program == initial)
        print("PASS: cache invalidation, corrupt payload recovery, instance isolation and SwiftData reload")
        var checksum = 0
        func measure(_ label: String, count: Int, _ work: () -> Int) {
            let start = ContinuousClock.now
            for _ in 0..<count { checksum += work() }
            let elapsed = start.duration(to: .now)
            let ms = Double(elapsed.components.seconds) * 1_000 + Double(elapsed.components.attoseconds) / 1e15
            print(String(format: "%@: %.3f ms total / %d (%.3f ms each)", label, ms, count, ms / Double(count)))
        }
        for sample in samples where sample.id == "bulk-five-days" || sample.id == "muscle-two-days" {
            let program = sample.program
            let record = try WorkoutProgramRecord(program: program)
            var profile = ProfileSnapshot.preview
            profile.planStartDate = program.effectiveDate
            profile.preferredTrainingWeekdays = Set(program.trainingWeekdays)
            profile.desiredTimelineWeeks = program.durationWeeks
            let date = Calendar.current.date(byAdding: .day, value: (program.durationWeeks - 1) * 7, to: program.effectiveDate)!
            print("\(sample.id), \(record.payload.count) bytes, week \(program.durationWeeks)")
            measure("program reads", count: 100) { record.program?.sessions.count ?? 0 }
            measure("projected week", count: 100) { program.sessions(forWeek: program.durationWeeks).count }
            measure("day rendering inputs", count: 100) {
                WorkoutPlanner.prescription(for: date, profile: profile, program: record.program).items.count
            }
        }
        precondition(checksum > 0)
        print("checksum: \(checksum)")
    }

    @MainActor
    static func verifySelectorWire(catalog: [CatalogExercise]) throws {
        struct WireCase: Decodable {
            let blueprint: PlanBlueprint
            let selection: AIPlanSelection
        }
        let cases = try JSONDecoder().decode([WireCase].self, from: FileHandle.standardInput.readDataToEndOfFile())
        precondition(!cases.isEmpty)
        for fixture in cases {
            var blueprint = fixture.blueprint
            if blueprint.policyVersion != PlanningPolicy.current.version {
                do {
                    _ = try WorkoutProgramValidator.materialize(selection: fixture.selection, blueprint: blueprint,
                        profileID: UUID(), requestHash: "obsolete-policy", catalog: catalog)
                    preconditionFailure("Obsolete policies must be rejected")
                } catch WorkoutProgramValidationError.policyMismatch { }
                // Replay the historic selection shape against the current policy after
                // explicitly checking migration rejection; retain original fixture data.
                blueprint.policyVersion = PlanningPolicy.current.version
            }
            let program = try WorkoutProgramValidator.materialize(
                selection: fixture.selection, blueprint: blueprint,
                profileID: UUID(), requestHash: "selector-wire-regression", catalog: catalog)
            try WorkoutProgramValidator.validate(program, blueprint: blueprint, catalog: catalog)
            for week in 1...fixture.blueprint.durationWeeks {
                let sessions = program.sessions(forWeek: week)
                precondition(sessions.count == fixture.blueprint.trainingWeekdays.count)
                for session in sessions {
                    precondition(Set(session.exercises.map(\.catalogExerciseID)).count == session.exercises.count)
                    for exercise in session.exercises {
                        precondition(exercise.minimumReps == exercise.maximumReps)
                        precondition(exercise.workoutItem.startingLoadPounds != nil)
                    }
                }
            }
        }
        print("PASS: \(cases.count) server-produced selections decoded and materialized by production Swift; every week, rotation, exact rep and starting weight verified")
    }

    @MainActor
    static func verifyProgression() {
        let item = WorkoutItem(id: "bench", title: "Bench", detail: "3 × 8", category: "Strength", estimatedMinutes: 10,
            prescribedSets: 3, minimumReps: 8, maximumReps: 8, targetRepsInReserve: 2, loadBasis: .total, progressionIncrementPounds: 5)
        let sessions = [0, 1].map { index in
            WorkoutSessionLog(date: Date(timeIntervalSince1970: Double(index) * 86400), prescriptionID: "upper", title: "Upper", completedAt: .now)
        }
        let exercises = sessions.map { ExercisePerformanceLog(sessionID: $0.id, item: item, itemOrder: 0) }
        exercises.forEach { $0.reportedRepsInReserve = 3 }
        let sets = exercises.flatMap { exercise in
            (0..<3).map { WorkoutSetLog(exerciseLogID: exercise.id, setIndex: $0, reps: 8, loadPounds: 100) }
        }
        func result(_ target: WorkoutItem = item, _ records: [WorkoutSetLog]? = nil) -> ProgressionSuggestion {
            TrainingProgressionEngine.suggestion(for: target, sessions: sessions, exercises: exercises, sets: records ?? sets)
        }
        precondition(result().kind == .addLoad && result().suggestedLoadPounds == 105 && result().suggestedReps == 8)
        var volumeItem = item
        volumeItem.minimumReps = 12
        volumeItem.maximumReps = 12
        let volumeSession = WorkoutSessionLog(date: .distantFuture, prescriptionID: "volume", title: "Volume", completedAt: .now)
        let volume = ExercisePerformanceLog(sessionID: volumeSession.id, item: volumeItem, itemOrder: 0)
        volume.reportedRepsInReserve = 3
        let volumeSets = (0..<3).map { WorkoutSetLog(exerciseLogID: volume.id, setIndex: $0, reps: 12, loadPounds: 80) }
        precondition(TrainingProgressionEngine.suggestion(for: item, sessions: sessions + [volumeSession], exercises: exercises + [volume], sets: sets + volumeSets).suggestedLoadPounds == 105)
        precondition(result(item, sets.filter { $0.setIndex == 0 }).kind == .repeatLoad)
        exercises.forEach { $0.reportedRepsInReserve = nil }
        precondition(result().kind == .repeatLoad)
        exercises.forEach { $0.reportedRepsInReserve = 0 }
        precondition(result().kind == .repeatLoad)
        exercises.forEach { $0.reportedRepsInReserve = 3 }
        var changed = item
        changed.prescribedSets = 4
        precondition(result(changed).kind == .repeatLoad)
        sets.forEach { $0.reps = 6 }
        precondition(result().kind == .deload)
        sessions.forEach { $0.completedAt = nil }
        precondition(result().kind == .establishBaseline)
        print("PASS: exact targets, overload, partial sets, missing effort, failure effort, phase changes, deload and incomplete-session gates")
    }

    struct VerificationFailure: Error { let message: String }
}
