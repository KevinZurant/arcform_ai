import AVFoundation
import CoreVideo
import Flutter
import PhotosUI
import UIKit
import UniformTypeIdentifiers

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
    if let pickerRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "NativeVideoPicker") {
      NativeVideoPicker.register(with: pickerRegistrar.messenger())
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
      let sourceVideoPath = args["sourceVideoPath"] as? String
      let audioStartMs = max(0, args["audioStartMs"] as? Int ?? 0)

      encode(
        framePaths: framePaths,
        repeatCounts: repeatCounts,
        outputPath: outputPath,
        width: width,
        height: height,
        fps: fps,
        sourceVideoPath: sourceVideoPath,
        audioStartMs: audioStartMs,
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
    sourceVideoPath: String?,
    audioStartMs: Int,
    result: @escaping FlutterResult
  ) {
    DispatchQueue.global(qos: .userInitiated).async {
      let outURL = URL(fileURLWithPath: outputPath)
      try? FileManager.default.removeItem(at: outURL)

      var hasAudioSource = false
      var sourceAudioURL: URL?
      if let rawSrc = sourceVideoPath, !rawSrc.isEmpty {
        let candidateURL: URL
        if rawSrc.hasPrefix("file://"), let parsed = URL(string: rawSrc) {
          candidateURL = parsed
        } else {
          candidateURL = URL(fileURLWithPath: rawSrc)
        }
        if FileManager.default.fileExists(atPath: candidateURL.path) {
          let srcAsset = AVURLAsset(url: candidateURL)
          if !srcAsset.tracks(withMediaType: .audio).isEmpty {
            hasAudioSource = true
            sourceAudioURL = candidateURL
          }
        }
      }

      let videoTargetURL = hasAudioSource
        ? outURL.deletingLastPathComponent().appendingPathComponent("arcform_vo_\(UUID().uuidString).mp4")
        : outURL
      try? FileManager.default.removeItem(at: videoTargetURL)

      guard let writer = try? AVAssetWriter(outputURL: videoTargetURL, fileType: .mp4) else {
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

      if writer.status == .completed {
        if hasAudioSource, let srcURL = sourceAudioURL {
          muxOriginalAudio(
            videoURL: videoTargetURL,
            sourceAudioURL: srcURL,
            audioStartMs: audioStartMs,
            outputURL: outURL
          )
        }
        DispatchQueue.main.async {
          result(outputPath)
        }
      } else {
        try? FileManager.default.removeItem(at: videoTargetURL)
        DispatchQueue.main.async {
          result(FlutterError(
            code: "ENCODE_FAILED",
            message: writer.error?.localizedDescription ?? "MP4 encoding failed.",
            details: nil
          ))
        }
      }
    }
  }

  private static func muxOriginalAudio(
    videoURL: URL,
    sourceAudioURL: URL,
    audioStartMs: Int,
    outputURL: URL
  ) {
    defer {
      try? FileManager.default.removeItem(at: videoURL)
    }

    let videoAsset = AVURLAsset(url: videoURL)
    let sourceAsset = AVURLAsset(url: sourceAudioURL)
    let videoDuration = videoAsset.duration

    guard
      let videoTrack = videoAsset.tracks(withMediaType: .video).first,
      let audioTrack = sourceAsset.tracks(withMediaType: .audio).first,
      CMTimeGetSeconds(videoDuration) > 0
    else {
      try? FileManager.default.moveItem(at: videoURL, to: outputURL)
      return
    }

    let composition = AVMutableComposition()
    guard
      let compVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
      let compAudio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
    else {
      try? FileManager.default.moveItem(at: videoURL, to: outputURL)
      return
    }

    do {
      try compVideo.insertTimeRange(CMTimeRange(start: .zero, duration: videoDuration), of: videoTrack, at: .zero)
      let startSec = max(0.0, Double(audioStartMs) / 1000.0)
      let srcSec = CMTimeGetSeconds(sourceAsset.duration)
      let clampedStart = min(startSec, max(0.0, srcSec - 0.1))
      let audioDurSec = min(CMTimeGetSeconds(videoDuration), max(0.0, srcSec - clampedStart))
      if audioDurSec > 0.05 {
        let range = CMTimeRange(
          start: CMTime(seconds: clampedStart, preferredTimescale: 600),
          duration: CMTime(seconds: audioDurSec, preferredTimescale: 600)
        )
        try compAudio.insertTimeRange(range, of: audioTrack, at: .zero)
      }
    } catch {
      try? FileManager.default.moveItem(at: videoURL, to: outputURL)
      return
    }

    try? FileManager.default.removeItem(at: outputURL)
    guard let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough) else {
      try? FileManager.default.moveItem(at: videoURL, to: outputURL)
      return
    }
    exporter.outputURL = outputURL
    exporter.outputFileType = .mp4

    let exportSem = DispatchSemaphore(value: 0)
    exporter.exportAsynchronously {
      exportSem.signal()
    }
    exportSem.wait()

    if exporter.status != .completed {
      try? FileManager.default.removeItem(at: outputURL)
      try? FileManager.default.moveItem(at: videoURL, to: outputURL)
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

/// Hardened native iOS video picker replacing image_picker_ios for video selection and capture.
/// Avoids upstream temp-filename formatting bugs (e.g. `%` in URL-encoded filenames),
/// requests `UTType.movie`, handles security-scoped URLs with coordinated streaming fallback,
/// and surfaces the real underlying NSError instead of a generic copy failure.
final class NativeVideoPicker: NSObject,
  PHPickerViewControllerDelegate,
  UIImagePickerControllerDelegate,
  UINavigationControllerDelegate,
  UIAdaptivePresentationControllerDelegate
{
  private static let channelName = "com.arcform.shotcoach/video_picker"
  private static let allowedExtensions: Set<String> = ["mov", "mp4", "m4v", "3gp"]
  private static let shared = NativeVideoPicker()

  private var pendingResult: FlutterResult?
  private var isLoadingSelection = false

  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: channelName, binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "pickVideo" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let args = call.arguments as? [String: Any] ?? [:]
      let source = args["source"] as? String ?? "gallery"
      let maxDurationSec = args["maxDurationSec"] as? Int ?? 0
      DispatchQueue.main.async {
        shared.startPick(source: source, maxDurationSec: maxDurationSec, result: result)
      }
    }
  }

  private func startPick(source: String, maxDurationSec: Int, result: @escaping FlutterResult) {
    if pendingResult != nil {
      finish(
        path: nil,
        error: FlutterError(
          code: "CANCELLED",
          message: "Replaced by a new video request.",
          details: nil
        )
      )
    }
    pendingResult = result
    isLoadingSelection = false

    if source == "camera" {
      presentCamera(maxDurationSec: maxDurationSec)
    } else {
      presentGallery()
    }
  }

  private func finish(path: String?, error: FlutterError?) {
    DispatchQueue.main.async {
      guard let callback = self.pendingResult else { return }
      self.pendingResult = nil
      self.isLoadingSelection = false
      if let error {
        callback(error)
      } else {
        callback(path)
      }
    }
  }

  private static func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
    let activeScene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
    let window = activeScene?.windows.first(where: { $0.isKeyWindow }) ?? activeScene?.windows.first
    var controller = window?.rootViewController
    while let presented = controller?.presentedViewController {
      controller = presented
    }
    return controller
  }

  private func presentGallery() {
    guard let presenter = Self.topViewController() else {
      finish(
        path: nil,
        error: FlutterError(
          code: "NO_PRESENTER",
          message: "Could not find an active view controller.",
          details: nil
        )
      )
      return
    }

    var config = PHPickerConfiguration()
    config.filter = .videos
    config.selectionLimit = 1
    config.preferredAssetRepresentationMode = .current

    let picker = PHPickerViewController(configuration: config)
    picker.delegate = self
    picker.presentationController?.delegate = self
    presenter.present(picker, animated: true)
  }

  private func presentCamera(maxDurationSec: Int) {
    guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
      finish(
        path: nil,
        error: FlutterError(
          code: "CAMERA_UNAVAILABLE",
          message: "Camera is not available on this device.",
          details: nil
        )
      )
      return
    }

    let status = AVCaptureDevice.authorizationStatus(for: .video)
    switch status {
    case .authorized:
      openCameraPicker(maxDurationSec: maxDurationSec)
    case .notDetermined:
      AVCaptureDevice.requestAccess(for: .video) { granted in
        DispatchQueue.main.async {
          if granted {
            self.openCameraPicker(maxDurationSec: maxDurationSec)
          } else {
            self.finish(
              path: nil,
              error: FlutterError(
                code: "CAMERA_DENIED",
                message: "Camera permission was denied. Please enable it in Settings.",
                details: nil
              )
            )
          }
        }
      }
    case .denied, .restricted:
      finish(
        path: nil,
        error: FlutterError(
          code: "CAMERA_DENIED",
          message: "Camera permission was denied. Please enable it in Settings.",
          details: nil
        )
      )
    @unknown default:
      finish(
        path: nil,
        error: FlutterError(
          code: "CAMERA_DENIED",
          message: "Camera permission is unavailable.",
          details: nil
        )
      )
    }
  }

  private func openCameraPicker(maxDurationSec: Int) {
    guard let presenter = Self.topViewController() else {
      finish(
        path: nil,
        error: FlutterError(
          code: "NO_PRESENTER",
          message: "Could not find an active view controller.",
          details: nil
        )
      )
      return
    }

    let picker = UIImagePickerController()
    picker.sourceType = .camera
    picker.mediaTypes = [UTType.movie.identifier]
    picker.cameraCaptureMode = .video
    picker.videoQuality = .typeHigh
    if maxDurationSec > 0 {
      picker.videoMaximumDuration = TimeInterval(maxDurationSec)
    }
    picker.delegate = self
    picker.presentationController?.delegate = self
    presenter.present(picker, animated: true)
  }

  // MARK: - UIAdaptivePresentationControllerDelegate

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    if !isLoadingSelection {
      finish(path: nil, error: nil)
    }
  }

  // MARK: - PHPickerViewControllerDelegate

  func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
    guard let first = results.first else {
      picker.dismiss(animated: true) {
        self.finish(path: nil, error: nil)
      }
      return
    }

    isLoadingSelection = true
    let provider = first.itemProvider
    let typeId: String?
    if provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) {
      typeId = UTType.movie.identifier
    } else if let audiovisual = provider.registeredTypeIdentifiers.first(where: {
      UTType($0)?.conforms(to: .audiovisualContent) == true
    }) {
      typeId = audiovisual
    } else {
      typeId = provider.registeredTypeIdentifiers.first
    }

    picker.dismiss(animated: true)

    guard let resolvedTypeId = typeId else {
      finish(
        path: nil,
        error: FlutterError(
          code: "VIDEO_IMPORT_ERROR",
          message: "Selected item does not expose a supported video type.",
          details: nil
        )
      )
      return
    }

    // Apple deletes the URL returned by loadFileRepresentation immediately after
    // this closure returns, so copy synchronously inside the callback.
    provider.loadFileRepresentation(forTypeIdentifier: resolvedTypeId) { url, error in
      if let url {
        do {
          let destURL = try self.copyVideoToSafeTemp(from: url)
          self.finish(path: destURL.path, error: nil)
          return
        } catch {
          self.loadDataRepresentationFallback(
            provider: provider,
            typeId: resolvedTypeId,
            primaryError: error
          )
          return
        }
      }

      self.loadDataRepresentationFallback(
        provider: provider,
        typeId: resolvedTypeId,
        primaryError: error
      )
    }
  }

  private func loadDataRepresentationFallback(
    provider: NSItemProvider,
    typeId: String,
    primaryError: Error?
  ) {
    provider.loadDataRepresentation(forTypeIdentifier: typeId) { data, dataError in
      if let data, !data.isEmpty {
        let ext = self.sanitizedExtension(from: UTType(typeId)?.preferredFilenameExtension)
        let destURL = FileManager.default.temporaryDirectory
          .appendingPathComponent("arcform_video_\(UUID().uuidString).\(ext)")
        do {
          try data.write(to: destURL, options: .atomic)
          if Self.fileSize(at: destURL) > 0 {
            self.finish(path: destURL.path, error: nil)
            return
          }
          try? FileManager.default.removeItem(at: destURL)
          self.finish(
            path: nil,
            error: FlutterError(
              code: "VIDEO_IMPORT_ERROR",
              message: "Imported video file is empty.",
              details: nil
            )
          )
          return
        } catch {
          try? FileManager.default.removeItem(at: destURL)
          let primaryMsg = primaryError?.localizedDescription ?? "none"
          self.finish(
            path: nil,
            error: FlutterError(
              code: "VIDEO_IMPORT_ERROR",
              message: "Failed to save video (\(error.localizedDescription); initial: \(primaryMsg)).",
              details: nil
            )
          )
          return
        }
      }

      let primaryMsg = primaryError?.localizedDescription ?? "File representation unavailable"
      let fallbackMsg = dataError?.localizedDescription ?? "Data representation empty"
      self.finish(
        path: nil,
        error: FlutterError(
          code: "VIDEO_IMPORT_ERROR",
          message: "\(primaryMsg) (fallback: \(fallbackMsg))",
          details: nil
        )
      )
    }
  }

  // MARK: - UIImagePickerControllerDelegate

  func imagePickerController(
    _ picker: UIImagePickerController,
    didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
  ) {
    isLoadingSelection = true
    let mediaURL = info[.mediaURL] as? URL
    picker.dismiss(animated: true) {
      guard let mediaURL else {
        self.finish(
          path: nil,
          error: FlutterError(
            code: "VIDEO_IMPORT_ERROR",
            message: "Camera did not return a video URL.",
            details: nil
          )
        )
        return
      }
      DispatchQueue.global(qos: .userInitiated).async {
        do {
          let destURL = try self.copyVideoToSafeTemp(from: mediaURL)
          self.finish(path: destURL.path, error: nil)
        } catch {
          self.finish(
            path: nil,
            error: FlutterError(
              code: "VIDEO_IMPORT_ERROR",
              message: "Could not cache recorded video: \(error.localizedDescription)",
              details: nil
            )
          )
        }
      }
    }
  }

  func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
    picker.dismiss(animated: true) {
      self.finish(path: nil, error: nil)
    }
  }

  // MARK: - Safe Video Copy Helpers

  private func sanitizedExtension(from rawExtension: String?) -> String {
    let lower = (rawExtension ?? "").lowercased()
    return Self.allowedExtensions.contains(lower) ? lower : "mov"
  }

  private func copyVideoToSafeTemp(from sourceURL: URL) throws -> URL {
    let ext = sanitizedExtension(from: sourceURL.pathExtension)
    let destURL = FileManager.default.temporaryDirectory
      .appendingPathComponent("arcform_video_\(UUID().uuidString).\(ext)")

    let didStart = sourceURL.startAccessingSecurityScopedResource()
    defer {
      if didStart {
        sourceURL.stopAccessingSecurityScopedResource()
      }
    }

    do {
      try FileManager.default.copyItem(at: sourceURL, to: destURL)
      if Self.fileSize(at: destURL) > 0 {
        return destURL
      }
      try? FileManager.default.removeItem(at: destURL)
    } catch {
      try? FileManager.default.removeItem(at: destURL)
    }

    var coordError: NSError?
    var streamError: Error?
    let coordinator = NSFileCoordinator(filePresenter: nil)
    coordinator.coordinate(
      readingItemAt: sourceURL,
      options: .withoutChanges,
      error: &coordError
    ) { readURL in
      do {
        try self.streamCopy(from: readURL, to: destURL)
      } catch {
        streamError = error
      }
    }

    if let streamError {
      try? FileManager.default.removeItem(at: destURL)
      throw streamError
    }
    if let coordError {
      try? FileManager.default.removeItem(at: destURL)
      throw coordError
    }
    guard Self.fileSize(at: destURL) > 0 else {
      try? FileManager.default.removeItem(at: destURL)
      throw NSError(
        domain: "ArcFormVideoPicker",
        code: -1,
        userInfo: [NSLocalizedDescriptionKey: "Copied video file is empty."]
      )
    }
    return destURL
  }

  private func streamCopy(from sourceURL: URL, to destURL: URL) throws {
    guard let input = InputStream(url: sourceURL) else {
      throw NSError(
        domain: "ArcFormVideoPicker",
        code: -2,
        userInfo: [NSLocalizedDescriptionKey: "Could not open input stream for video."]
      )
    }
    guard let output = OutputStream(url: destURL, append: false) else {
      throw NSError(
        domain: "ArcFormVideoPicker",
        code: -3,
        userInfo: [NSLocalizedDescriptionKey: "Could not open output stream for video."]
      )
    }

    input.open()
    output.open()
    defer {
      input.close()
      output.close()
    }

    let bufferSize = 262_144
    var buffer = [UInt8](repeating: 0, count: bufferSize)

    while input.hasBytesAvailable {
      let bytesRead = input.read(&buffer, maxLength: bufferSize)
      if bytesRead < 0 {
        throw input.streamError ?? NSError(
          domain: "ArcFormVideoPicker",
          code: -4,
          userInfo: [NSLocalizedDescriptionKey: "Error reading video stream."]
        )
      }
      if bytesRead == 0 {
        break
      }

      var totalWritten = 0
      try buffer.withUnsafeBytes { rawBuffer in
        guard let base = rawBuffer.bindMemory(to: UInt8.self).baseAddress else { return }
        while totalWritten < bytesRead {
          let written = output.write(base.advanced(by: totalWritten), maxLength: bytesRead - totalWritten)
          if written <= 0 {
            throw output.streamError ?? NSError(
              domain: "ArcFormVideoPicker",
              code: -5,
              userInfo: [NSLocalizedDescriptionKey: "Error writing video stream."]
            )
          }
          totalWritten += written
        }
      }
    }
  }

  private static func fileSize(at url: URL) -> Int64 {
    let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
    return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
  }
}
