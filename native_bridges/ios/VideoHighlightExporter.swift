import AVFoundation
import CoreVideo
import Flutter
import UIKit

/// Reference template synced with VideoHighlightExporter in ios/Runner/AppDelegate.swift.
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
