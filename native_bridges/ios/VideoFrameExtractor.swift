import AVFoundation
import Flutter
import UIKit

/// Lightweight native frame extractor replacing the deprecated ffmpeg_kit_flutter package.
///
/// Registration inside AppDelegate.swift (Flutter 3.50+ FlutterImplicitEngineDelegate):
///   func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
///       GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
///       if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "VideoFrameExtractor") {
///           VideoFrameExtractor.register(with: registrar.messenger())
///       }
///   }
final class VideoFrameExtractor {
    private static let channelName = "com.arcform.shotcoach/frame_extractor"

    static func register(with messenger: FlutterBinaryMessenger) {
        let channel = FlutterMethodChannel(name: channelName, binaryMessenger: messenger)
        channel.setMethodCallHandler { call, result in
            guard call.method == "extractFrames" else {
                result(FlutterMethodNotImplemented)
                return
            }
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

            let targetFps = max(5, min(30, args["targetFps"] as? Int ?? 15))
            let maxDurationSec = max(1, min(30, args["maxDurationSec"] as? Int ?? 10))
            extract(videoPath: videoPath, targetFps: targetFps, maxDurationSec: maxDurationSec, result: result)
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
                    let uiImage = UIImage(cgImage: cgImage)
                    if let jpegData = uiImage.jpegData(compressionQuality: 0.82) {
                        let fileName = String(format: "frame_%04d.jpg", index)
                        let fileURL = outDir.appendingPathComponent(fileName)
                        if (try? jpegData.write(to: fileURL)) != nil {
                            frames.append([
                                "path": fileURL.path,
                                "timestampMs": Int(currentSec * 1000.0),
                                "width": cgImage.width,
                                "height": cgImage.height
                            ])
                            index += 1
                        }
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
}
