import AVFoundation
import Flutter
import UIKit

/// Reference template synced with VideoFrameExtractor in ios/Runner/AppDelegate.swift.
final class VideoFrameExtractor {
    private static let channelName = "com.arcform.shotcoach/frame_extractor"

    static func register(with messenger: FlutterBinaryMessenger) {
        let channel = FlutterMethodChannel(name: channelName, binaryMessenger: messenger)
        channel.setMethodCallHandler { call, result in
            guard
                let args = call.arguments as? [String: Any],
                let rawPath = args["videoPath"] as? String
            else {
                result(FlutterError(code: "INVALID_PATH", message: "Missing video path.", details: nil))
                return
            }

            let resolvedURL: URL
            if rawPath.hasPrefix("file://"), let fileURL = URL(string: rawPath) {
                resolvedURL = fileURL
            } else {
                resolvedURL = URL(fileURLWithPath: rawPath)
            }
            let videoPath = resolvedURL.path

            guard FileManager.default.fileExists(atPath: videoPath) else {
                result(FlutterError(code: "INVALID_PATH", message: "Video file does not exist: \(videoPath)", details: nil))
                return
            }

            switch call.method {
            case "extractFrames":
                let targetFps = max(5, min(30, args["targetFps"] as? Int ?? 15))
                let maxDurationSec = max(1, min(30, args["maxDurationSec"] as? Int ?? 10))
                extract(videoPath: videoPath, targetFps: targetFps, maxDurationSec: maxDurationSec, result: result)
            case "extractFramesAtTimestamps":
                let timestampsMs = args["timestampsMs"] as? [Int] ?? []
                extractAtTimestamps(videoPath: videoPath, timestampsMs: timestampsMs, result: result)
            default:
                result(FlutterMethodNotImplemented)
            }
        }
    }

    private static func extract(
        videoPath: String,
        targetFps: Int,
        maxDurationSec: Int,
        result: @escaping FlutterResult
    ) {
        DispatchQueue.global(qos: .userInitiated).async {
            let asset = AVURLAsset(url: URL(fileURLWithPath: videoPath))
            let durationSec = CMTimeGetSeconds(asset.duration)
            guard durationSec.isFinite, durationSec > 0 else {
                DispatchQueue.main.async {
                    result(FlutterError(code: "EMPTY_VIDEO", message: "Could not read video duration.", details: nil))
                }
                return
            }

            let cappedSec = min(durationSec, Double(maxDurationSec))
            let stepSec = 1.0 / Double(targetFps)

            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 960, height: 960)
            generator.requestedTimeToleranceBefore = CMTime(seconds: 0.03, preferredTimescale: 600)
            generator.requestedTimeToleranceAfter = CMTime(seconds: 0.03, preferredTimescale: 600)

            let outDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("arcform_frames_\(Int(Date().timeIntervalSince1970 * 1000))")
            try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

            var frames: [[String: Any]] = []
            var currentSec = 0.0
            var index = 0

            while currentSec <= cappedSec {
                let time = CMTime(seconds: currentSec, preferredTimescale: 600)
                if let cgImage = try? generator.copyCGImage(at: time, actualTime: nil) {
                    if let entry = saveFrame(cgImage: cgImage, outDir: outDir, index: index, timestampMs: Int(currentSec * 1000.0)) {
                        frames.append(entry)
                        index += 1
                    }
                }
                currentSec += stepSec
            }

            DispatchQueue.main.async {
                if frames.isEmpty {
                    result(FlutterError(code: "NO_FRAMES", message: "Could not decode frames from this video format.", details: nil))
                } else {
                    result(frames)
                }
            }
        }
    }

    private static func extractAtTimestamps(
        videoPath: String,
        timestampsMs: [Int],
        result: @escaping FlutterResult
    ) {
        if timestampsMs.isEmpty {
            result([])
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let asset = AVURLAsset(url: URL(fileURLWithPath: videoPath))
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 960, height: 960)
            generator.requestedTimeToleranceBefore = CMTime(seconds: 0.03, preferredTimescale: 600)
            generator.requestedTimeToleranceAfter = CMTime(seconds: 0.03, preferredTimescale: 600)

            let outDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("arcform_hl_\(Int(Date().timeIntervalSince1970 * 1000))")
            try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

            var frames: [[String: Any]] = []
            for (index, tsMs) in timestampsMs.enumerated() {
                let time = CMTime(seconds: max(0.0, Double(tsMs) / 1000.0), preferredTimescale: 600)
                if let cgImage = try? generator.copyCGImage(at: time, actualTime: nil) {
                    if let entry = saveFrame(cgImage: cgImage, outDir: outDir, index: index, timestampMs: tsMs) {
                        frames.append(entry)
                    }
                }
            }

            DispatchQueue.main.async {
                result(frames)
            }
        }
    }

    private static func saveFrame(cgImage: CGImage, outDir: URL, index: Int, timestampMs: Int) -> [String: Any]? {
        let uiImage = UIImage(cgImage: cgImage)
        guard let jpegData = uiImage.jpegData(compressionQuality: 0.82) else { return nil }
        let fileName = String(format: "frame_%04d.jpg", index)
        let fileURL = outDir.appendingPathComponent(fileName)
        guard (try? jpegData.write(to: fileURL)) != nil else { return nil }
        return [
            "path": fileURL.path,
            "timestampMs": timestampMs,
            "width": cgImage.width,
            "height": cgImage.height
        ]
    }
}
