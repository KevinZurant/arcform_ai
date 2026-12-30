import AVFoundation
import Flutter
import PhotosUI
import UIKit
import UniformTypeIdentifiers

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
