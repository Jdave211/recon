import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
import Supabase
import Vision

enum BodyCaptureIssue: String, Codable, Equatable, Sendable {
    case unreadableImage
    case landscapeFraming
    case personNotFound
    case multiplePeople
    case incompleteBody
    case lowLight

    var message: String {
        switch self {
        case .unreadableImage: "Choose a clear JPEG or PNG image."
        case .landscapeFraming: "Use a portrait photo with your whole body centered."
        case .personNotFound: "Recon could not find a person in this photo."
        case .multiplePeople: "Use a photo containing only you."
        case .incompleteBody: "Use a clear full-body photo with your head and feet visible."
        case .lowLight: "Use brighter, even lighting so your outline is clear."
        }
    }

    var blocksMapping: Bool {
        switch self {
        case .unreadableImage, .personNotFound, .multiplePeople:
            true
        case .landscapeFraming, .incompleteBody, .lowLight:
            false
        }
    }
}

struct BodyCaptureValidation: Equatable, Sendable {
    var issues: [BodyCaptureIssue]
    var bodyConfidence: Double

    var isValid: Bool { issues.isEmpty }
}

protocol BodyCaptureValidationService: Sendable {
    func validate(imageData: Data) async -> BodyCaptureValidation
}

struct VisionBodyCaptureValidationService: BodyCaptureValidationService {
    func validate(imageData: Data) async -> BodyCaptureValidation {
        await Task.detached(priority: .userInitiated) {
            guard let decoded = decodeVisionImage(from: imageData) else {
                return BodyCaptureValidation(issues: [.unreadableImage], bodyConfidence: 0)
            }
            let image = decoded.image

            let peopleRequest = VNDetectHumanRectanglesRequest()
            peopleRequest.upperBodyOnly = false
            let poseRequest = VNDetectHumanBodyPoseRequest()
            let handler = VNImageRequestHandler(cgImage: image, orientation: decoded.orientation)

            do {
                try handler.perform([peopleRequest, poseRequest])
                let people = peopleRequest.results ?? []
                if people.count > 1 {
                    return BodyCaptureValidation(issues: [.multiplePeople], bodyConfidence: 0)
                }
                if let pose = poseRequest.results?.first {
                    let points = try pose.recognizedPoints(.all).values.filter { $0.confidence >= 0.1 }
                    let confidence = points.isEmpty
                        ? 0.5
                        : points.map { Double($0.confidence) }.reduce(0, +) / Double(points.count)
                    return BodyCaptureValidation(issues: [], bodyConfidence: confidence)
                }
                if people.count == 1 {
                    return BodyCaptureValidation(issues: [], bodyConfidence: 0.5)
                }
                return BodyCaptureValidation(issues: [.personNotFound], bodyConfidence: 0)
            } catch {
                return BodyCaptureValidation(issues: [.unreadableImage], bodyConfidence: 0)
            }
        }.value
    }
}

struct PassingBodyCaptureValidationService: BodyCaptureValidationService {
    func validate(imageData: Data) async -> BodyCaptureValidation {
        BodyCaptureValidation(issues: [], bodyConfidence: 1)
    }
}

struct BodyPhotoMappingResult: Equatable, Sendable {
    var measurements: [BodyScanMeasurementValue]
    var confidence: Double
    var source: BodyPhotoMappingSource
}

enum BodyPhotoMappingSource: String, Codable, Equatable, Sendable {
    case appleVision
    case openAI
    case profileEstimate
}

protocol BodyPhotoMappingService: Sendable {
    func map(
        frontImageData: Data,
        sideImageData: Data,
        backImageData: Data?,
        heightInches: Double
    ) async throws -> BodyPhotoMappingResult
}

enum BodyPhotoMappingError: LocalizedError, Equatable {
    case unreadableImage
    case personMaskUnavailable
    case incompleteSilhouette
    case remoteUnavailable
    case photosNotUsable

    var errorDescription: String? {
        switch self {
        case .unreadableImage:
            "Recon could not read one of the photos."
        case .personMaskUnavailable:
            "Recon could not separate your outline from the background."
        case .incompleteSilhouette:
            "Keep your full body visible in both photos and try again."
        case .remoteUnavailable:
            "AI body mapping is unavailable right now. Try again shortly."
        case .photosNotUsable:
            "Recon could not confidently map these photos. Use clear front and side full-body pictures."
        }
    }
}

struct VisionBodyPhotoMappingService: BodyPhotoMappingService {
    func map(
        frontImageData: Data,
        sideImageData: Data,
        backImageData: Data? = nil,
        heightInches: Double
    ) async throws -> BodyPhotoMappingResult {
        try await Task.detached(priority: .userInitiated) {
            let front = try Self.silhouette(from: frontImageData)
            let side = try Self.silhouette(from: sideImageData)
            let heightMM = max(heightInches * 25.4, 1)

            func torso(_ fraction: Double) -> Double {
                Self.ellipseCircumference(
                    frontDiameter: front.centerWidth(at: fraction),
                    sideDiameter: side.centerWidth(at: fraction)
                ) * heightMM
            }

            func limb(_ fraction: Double) -> Double {
                Self.ellipseCircumference(
                    frontDiameter: front.limbWidth(at: fraction),
                    sideDiameter: side.largestWidth(at: fraction)
                ) * heightMM
            }

            let measurements = [
                BodyScanMeasurementValue(name: "bustGirth", value: torso(0.29), unit: "mm"),
                BodyScanMeasurementValue(name: "waistGirth", value: torso(0.45), unit: "mm"),
                BodyScanMeasurementValue(name: "hipGirth", value: torso(0.55), unit: "mm"),
                BodyScanMeasurementValue(name: "upperArmGirthR", value: limb(0.35), unit: "mm"),
                BodyScanMeasurementValue(name: "thighGirthR", value: limb(0.69), unit: "mm"),
                BodyScanMeasurementValue(name: "calfGirthR", value: limb(0.84), unit: "mm")
            ]

            guard measurements.allSatisfy({ $0.value.isFinite && $0.value > 0 }) else {
                throw BodyPhotoMappingError.incompleteSilhouette
            }

            let confidence = min(max((front.coverageConfidence + side.coverageConfidence) / 2, 0), 1)
            return BodyPhotoMappingResult(
                measurements: measurements,
                confidence: confidence,
                source: .appleVision
            )
        }.value
    }

    private static func silhouette(from data: Data) throws -> VisionSilhouette {
        guard let decoded = decodeVisionImage(from: data) else {
            throw BodyPhotoMappingError.unreadableImage
        }

        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = .accurate
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8
        let handler = VNImageRequestHandler(cgImage: decoded.image, orientation: decoded.orientation)
        try handler.perform([request])
        guard let buffer = request.results?.first?.pixelBuffer else {
            throw BodyPhotoMappingError.personMaskUnavailable
        }
        return try VisionSilhouette(pixelBuffer: buffer)
    }

    private static func ellipseCircumference(frontDiameter: Double, sideDiameter: Double) -> Double {
        let a = max(frontDiameter / 2, 0.001)
        let b = max(sideDiameter / 2, 0.001)
        return Double.pi * (3 * (a + b) - sqrt((3 * a + b) * (a + 3 * b)))
    }
}

struct OpenAIBodyPhotoMappingService: BodyPhotoMappingService {
    let client: SupabaseClient
    var fallback = VisionBodyPhotoMappingService()

    func map(
        frontImageData: Data,
        sideImageData: Data,
        backImageData: Data? = nil,
        heightInches: Double
    ) async throws -> BodyPhotoMappingResult {
        do {
            let response: BodyMapResponse = try await client.functions.invoke(
                "body-map",
                options: .init(
                    body: BodyMapRequest(
                        frontImageBase64: frontImageData.base64EncodedString(),
                        sideImageBase64: sideImageData.base64EncodedString(),
                        backImageBase64: backImageData?.base64EncodedString(),
                        mediaType: "image/jpeg"
                    )
                )
            )
            guard response.usable else { throw BodyPhotoMappingError.photosNotUsable }
            return BodyPhotoMappingResult(
                measurements: response.proportions.measurements(heightInches: heightInches),
                confidence: min(max(response.confidence, 0), 1),
                source: .openAI
            )
        } catch let error as BodyPhotoMappingError {
            throw error
        } catch {
            return try await fallback.map(
                frontImageData: frontImageData,
                sideImageData: sideImageData,
                backImageData: backImageData,
                heightInches: heightInches
            )
        }
    }

    private struct BodyMapRequest: Encodable {
        var frontImageBase64: String
        var sideImageBase64: String
        var backImageBase64: String?
        var mediaType: String
    }

    private struct BodyMapResponse: Decodable {
        var usable: Bool
        var confidence: Double
        var qualityNote: String
        var proportions: Proportions
    }

    private struct Proportions: Decodable {
        var torsoWidth: Double
        var waistWidth: Double
        var hipWidth: Double
        var armWidth: Double
        var thighWidth: Double
        var calfWidth: Double

        func measurements(heightInches: Double) -> [BodyScanMeasurementValue] {
            let heightMM = max(heightInches * 25.4, 1)
            return [
                BodyScanMeasurementValue(name: "bustGirth", value: clamp(torsoWidth, to: 0.38...0.78) * heightMM, unit: "mm"),
                BodyScanMeasurementValue(name: "waistGirth", value: clamp(waistWidth, to: 0.30...0.75) * heightMM, unit: "mm"),
                BodyScanMeasurementValue(name: "hipGirth", value: clamp(hipWidth, to: 0.38...0.78) * heightMM, unit: "mm"),
                BodyScanMeasurementValue(name: "upperArmGirthR", value: clamp(armWidth, to: 0.10...0.30) * heightMM, unit: "mm"),
                BodyScanMeasurementValue(name: "thighGirthR", value: clamp(thighWidth, to: 0.20...0.45) * heightMM, unit: "mm"),
                BodyScanMeasurementValue(name: "calfGirthR", value: clamp(calfWidth, to: 0.13...0.30) * heightMM, unit: "mm"),
            ]
        }

        private func clamp(_ value: Double, to range: ClosedRange<Double>) -> Double {
            min(max(value, range.lowerBound), range.upperBound)
        }
    }
}

enum BodyPhotoMappingServiceFactory {
    static func make(client: SupabaseClient?) -> any BodyPhotoMappingService {
        guard let client else {
            return VisionBodyPhotoMappingService()
        }
        return OpenAIBodyPhotoMappingService(client: client)
    }
}

private struct DecodedVisionImage: @unchecked Sendable {
    var image: CGImage
    var orientation: CGImagePropertyOrientation
}

private func decodeVisionImage(from data: Data) -> DecodedVisionImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
        return nil
    }
    let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
    let rawOrientation = (properties?[kCGImagePropertyOrientation] as? NSNumber)?.uint32Value ?? 1
    let orientation = CGImagePropertyOrientation(rawValue: rawOrientation) ?? .up
    return DecodedVisionImage(image: image, orientation: orientation)
}

private extension CGImagePropertyOrientation {
    var isQuarterTurn: Bool {
        switch self {
        case .left, .leftMirrored, .right, .rightMirrored:
            true
        default:
            false
        }
    }
}

private struct VisionSilhouette: Sendable {
    private var rows: [[ClosedRange<Int>]]
    private var minY: Int
    private var maxY: Int
    private var centerX: Int
    private var bodyHeight: Double
    var coverageConfidence: Double

    init(pixelBuffer: CVPixelBuffer) throws {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else {
            throw BodyPhotoMappingError.personMaskUnavailable
        }
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let pixels = baseAddress.assumingMemoryBound(to: UInt8.self)
        let threshold: UInt8 = 48

        var parsedRows = Array(repeating: [ClosedRange<Int>](), count: height)
        var globalMinX = width
        var globalMaxX = -1
        var globalMinY = height
        var globalMaxY = -1
        var foregroundPixels = 0

        for y in 0..<height {
            var runStart: Int?
            for x in 0..<width {
                let isForeground = pixels[y * bytesPerRow + x] >= threshold
                if isForeground {
                    foregroundPixels += 1
                    globalMinX = min(globalMinX, x)
                    globalMaxX = max(globalMaxX, x)
                    globalMinY = min(globalMinY, y)
                    globalMaxY = max(globalMaxY, y)
                    if runStart == nil { runStart = x }
                } else if let start = runStart {
                    parsedRows[y].append(start...max(start, x - 1))
                    runStart = nil
                }
            }
            if let start = runStart {
                parsedRows[y].append(start...max(start, width - 1))
            }
        }

        guard globalMaxX > globalMinX,
              globalMaxY > globalMinY,
              Double(globalMaxY - globalMinY) >= Double(height) * 0.55 else {
            throw BodyPhotoMappingError.incompleteSilhouette
        }

        rows = parsedRows
        minY = globalMinY
        maxY = globalMaxY
        centerX = (globalMinX + globalMaxX) / 2
        bodyHeight = Double(globalMaxY - globalMinY + 1)
        let boundingArea = max((globalMaxX - globalMinX + 1) * (globalMaxY - globalMinY + 1), 1)
        let fillRatio = Double(foregroundPixels) / Double(boundingArea)
        coverageConfidence = min(max((fillRatio - 0.18) / 0.42, 0.35), 0.98)
    }

    func centerWidth(at fraction: Double) -> Double {
        averagedWidth(at: fraction) { runs in
            runs.first(where: { $0.contains(centerX) }) ?? runs.max(by: { $0.count < $1.count })
        }
    }

    func largestWidth(at fraction: Double) -> Double {
        averagedWidth(at: fraction) { runs in
            runs.max(by: { $0.count < $1.count })
        }
    }

    func limbWidth(at fraction: Double) -> Double {
        averagedWidth(at: fraction) { runs in
            let limbs = runs.filter { !$0.contains(centerX) }
            return limbs.max(by: { $0.count < $1.count })
                ?? runs.min(by: { $0.count < $1.count })
        }
    }

    private func averagedWidth(
        at fraction: Double,
        choose: ([ClosedRange<Int>]) -> ClosedRange<Int>?
    ) -> Double {
        let centerY = min(max(minY + Int(bodyHeight * fraction), minY), maxY)
        let radius = max(Int(bodyHeight * 0.012), 1)
        let values = (max(minY, centerY - radius)...min(maxY, centerY + radius)).compactMap { y -> Double? in
            guard let run = choose(rows[y]) else { return nil }
            return Double(run.count) / bodyHeight
        }
        guard !values.isEmpty else { return 0.001 }
        return values.reduce(0, +) / Double(values.count)
    }
}
