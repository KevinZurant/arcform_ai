import AVFoundation
import CoreVideo
import Flutter
import UIKit

/// Encodes composited HUD PNG frames into a shareable H.264 MP4 highlight clip via AVAssetWriter,
/// and optionally muxes the trimmed original audio track from `sourceVideoPath`.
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
