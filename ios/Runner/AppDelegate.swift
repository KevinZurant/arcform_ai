import AVFoundation
import CoreVideo
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "VideoFrameExtractor") {
      VideoFrameExtractor.register(with: registrar.messenger())
    }
    if let exportRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "VideoHighlightExporter") {
      VideoHighlightExporter.register(with: exportRegistrar.messenger())
    }
  }
}

/// Lightweight native frame extractor replacing the deprecated ffmpeg_kit_flutter package.
/// Kept inside AppDelegate.swift so macOS CI / Codemagic compiles it cleanly without
/// manual Xcode .pbxproj edits on Windows.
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

/// Encodes composited HUD PNG frames into a shareable H.264 MP4 highlight clip via AVAssetWriter.
final class VideoHighlightExporter {
  private static let channelName = "com.arcform.shotcoach/video_exporter"

  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: channelName, binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "encodeMp4" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard
        let args = call.arguments as? [String: Any],
        let framePaths = args["framePaths"] as? [String],
        let outputPath = args["outputPath"] as? String,
        !framePaths.isEmpty
      else {
        result(FlutterError(code: "INVALID_ARGS", message: "Missing framePaths or outputPath.", details: nil))
        return
      }

      let repeatCounts = args["repeatCounts"] as? [Int] ?? []
      let rawWidth = args["width"] as? Int ?? 544
      let rawHeight = args["height"] as? Int ?? 960
      let width = rawWidth % 2 == 0 ? rawWidth : rawWidth - 1
      let height = rawHeight % 2 == 0 ? rawHeight : rawHeight - 1
      let fps = max(4, min(30, args["fps"] as? Int ?? 10))

      encode(
        framePaths: framePaths,
        repeatCounts: repeatCounts,
        outputPath: outputPath,
        width: width,
        height: height,
        fps: fps,
        result: result
      )
    }
  }

  private static func encode(
    framePaths: [String],
    repeatCounts: [Int],
    outputPath: String,
    width: Int,
    height: Int,
    fps: Int,
    result: @escaping FlutterResult
  ) {
    DispatchQueue.global(qos: .userInitiated).async {
      let outURL = URL(fileURLWithPath: outputPath)
      try? FileManager.default.removeItem(at: outURL)

      guard let writer = try? AVAssetWriter(outputURL: outURL, fileType: .mp4) else {
        DispatchQueue.main.async {
          result(FlutterError(code: "WRITER_INIT_FAILED", message: "Could not initialize AVAssetWriter.", details: nil))
        }
        return
      }

      let settings: [String: Any] = [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: width,
        AVVideoHeightKey: height,
        AVVideoCompressionPropertiesKey: [
          AVVideoAverageBitRateKey: 3_500_000,
          AVVideoMaxKeyFrameIntervalKey: fps
        ]
      ]

      let writerInput = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
      writerInput.expectsMediaDataInRealTime = false

      let pixelAttrs: [String: Any] = [
        kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
        kCVPixelBufferWidthKey as String: width,
        kCVPixelBufferHeightKey as String: height
      ]
      let adaptor = AVAssetWriterInputPixelBufferAdaptor(
        assetWriterInput: writerInput,
        sourcePixelBufferAttributes: pixelAttrs
      )

      guard writer.canAdd(writerInput) else {
        DispatchQueue.main.async {
          result(FlutterError(code: "INPUT_ERROR", message: "Could not add video writer input.", details: nil))
        }
        return
      }
      writer.add(writerInput)
      writer.startWriting()
      writer.startSession(atSourceTime: .zero)

      var frameIndex: Int64 = 0
      for (i, path) in framePaths.enumerated() {
        guard let image = UIImage(contentsOfFile: path), let cgImage = image.cgImage else {
          continue
        }
        let repeats = max(1, min(30, i < repeatCounts.count ? repeatCounts[i] : 1))
        for _ in 0..<repeats {
          while !writerInput.isReadyForMoreMediaData {
            Thread.sleep(forTimeInterval: 0.005)
          }
          if let buffer = makePixelBuffer(from: cgImage, pool: adaptor.pixelBufferPool, width: width, height: height) {
            let pts = CMTime(value: frameIndex, timescale: CMTimeScale(fps))
            adaptor.append(buffer, withPresentationTime: pts)
            frameIndex += 1
          }
        }
      }

      writerInput.markAsFinished()
      let sem = DispatchSemaphore(value: 0)
      writer.finishWriting {
        sem.signal()
      }
      sem.wait()

      DispatchQueue.main.async {
        if writer.status == .completed {
          result(outputPath)
        } else {
          result(FlutterError(
            code: "ENCODE_FAILED",
            message: writer.error?.localizedDescription ?? "MP4 encoding failed.",
            details: nil
          ))
        }
      }
    }
  }

  private static func makePixelBuffer(
    from cgImage: CGImage,
    pool: CVPixelBufferPool?,
    width: Int,
    height: Int
  ) -> CVPixelBuffer? {
    var pixelBuffer: CVPixelBuffer?
    let status: CVReturn
    if let pool {
      status = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixelBuffer)
    } else {
      status = CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, nil, &pixelBuffer)
    }
    guard status == kCVReturnSuccess, let buffer = pixelBuffer else { return nil }

    CVPixelBufferLockBaseAddress(buffer, [])
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

    guard let baseAddress = CVPixelBufferGetBaseAddress(buffer) else { return nil }
    let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

    guard let ctx = CGContext(
      data: baseAddress,
      width: width,
      height: height,
      bitsPerComponent: 8,
      bytesPerRow: bytesPerRow,
      space: colorSpace,
      bitmapInfo: bitmapInfo
    ) else { return nil }

    ctx.setFillColor(UIColor.black.cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
    return buffer
  }
}
