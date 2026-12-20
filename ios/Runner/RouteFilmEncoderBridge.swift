import AVFoundation
import Accelerate
import Flutter
import UIKit

/// Native side of the `flettra/route_film_encoder` channel: turns the frames
/// Dart draws into an H.264 MP4 with `AVAssetWriter`, on the phone, with no
/// audio track.
///
/// Dart calls `start` once, `appendFrame` once per frame (RGBA bytes, top row
/// first), then `finish`, or `cancel` at any point. Each `appendFrame` is
/// answered only after the frame has been handed to the writer, which is what
/// holds Dart back from drawing faster than the encoder takes.
///
/// `share` opens the system share sheet for the finished film.
final class RouteFilmEncoderBridge: NSObject {
  static let shared = RouteFilmEncoderBridge()

  private static let channelName = "flettra/route_film_encoder"

  private var channel: FlutterMethodChannel?

  /// All writer work happens here, never on the main thread.
  private let queue = DispatchQueue(label: "com.flettra.route-film-encoder")

  // Touched only on `queue`.
  private var writer: AVAssetWriter?
  private var input: AVAssetWriterInput?
  private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
  private var outputURL: URL?
  private var width = 0
  private var height = 0
  private var fps: Int32 = 30
  private var frameIndex: Int64 = 0

  // Touched only on the main thread.
  private var idleTimerWasDisabled: Bool?

  func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: Self.channelName, binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
    self.channel = channel
  }

  // MARK: - Method calls

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    // Every answer goes back on the main thread.
    let reply: FlutterResult = { value in
      DispatchQueue.main.async { result(value) }
    }

    switch call.method {
    case "start":
      guard let args = call.arguments as? [String: Any],
        let width = (args["width"] as? NSNumber)?.intValue,
        let height = (args["height"] as? NSNumber)?.intValue,
        let fps = (args["fps"] as? NSNumber)?.int32Value,
        let bitrate = (args["bitrate"] as? NSNumber)?.intValue,
        let path = args["path"] as? String, !path.isEmpty,
        width > 0, height > 0, width % 2 == 0, height % 2 == 0, fps > 0, bitrate > 0
      else {
        reply(Self.error("bad_args", "start needs width, height, fps, bitrate and path"))
        return
      }
      keepScreenOn(true)
      queue.async {
        do {
          try self.start(width: width, height: height, fps: fps, bitrate: bitrate, path: path)
          reply(nil)
        } catch {
          self.abandon()
          reply(Self.error((error as? FilmError)?.code ?? "encoder", "\(error)"))
        }
      }

    case "appendFrame":
      guard let frame = call.arguments as? FlutterStandardTypedData else {
        reply(Self.error("bad_args", "appendFrame needs the frame's bytes"))
        return
      }
      queue.async {
        do {
          try self.append(frame.data)
          reply(nil)
        } catch {
          self.abandon()
          reply(Self.error((error as? FilmError)?.code ?? "encoder", "\(error)"))
        }
      }

    case "finish":
      queue.async {
        self.finish { outcome in
          switch outcome {
          case .success(let path):
            reply(path)
          case .failure(let error):
            reply(Self.error((error as? FilmError)?.code ?? "encoder", "\(error)"))
          }
        }
      }

    case "cancel":
      queue.async {
        self.abandon()
        reply(nil)
      }

    case "share":
      share(call.arguments as? [String: Any], result: result)

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private struct FilmError: Error, CustomStringConvertible {
    let code: String
    let description: String
  }

  private static func error(_ code: String, _ message: String) -> FlutterError {
    FlutterError(code: code, message: message, details: nil)
  }

  // MARK: - Writing

  private func start(width: Int, height: Int, fps: Int32, bitrate: Int, path: String) throws {
    if writer != nil {
      // A film left open by a hot restart or an earlier failure.
      abandon(keepingScreenOn: true)
    }
    let url = URL(fileURLWithPath: path)
    try? FileManager.default.removeItem(at: url)

    let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    // The index goes at the front of the file, so apps that stream or
    // re-encode it can start at once.
    writer.shouldOptimizeForNetworkUse = true

    let compression: [String: Any] = [
      AVVideoAverageBitRateKey: bitrate,
      AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
      AVVideoH264EntropyModeKey: AVVideoH264EntropyModeCABAC,
      AVVideoExpectedSourceFrameRateKey: fps,
      // A key frame every second, and no reordered frames: the plainest
      // stream there is for other apps to cut and re-encode.
      AVVideoMaxKeyFrameIntervalKey: fps,
      AVVideoAllowFrameReorderingKey: false,
    ]
    let settings: [String: Any] = [
      AVVideoCodecKey: AVVideoCodecType.h264,
      AVVideoWidthKey: width,
      AVVideoHeightKey: height,
      AVVideoCompressionPropertiesKey: compression,
      AVVideoColorPropertiesKey: [
        AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
        AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
      ],
    ]
    guard writer.canApply(outputSettings: settings, forMediaType: .video) else {
      throw FilmError(code: "unsupported", description: "No H.264 encoder for \(width)x\(height)")
    }

    let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
    // Frames arrive as fast as Dart can draw them, not on a clock.
    input.expectsMediaDataInRealTime = false
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(
      assetWriterInput: input,
      sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: width,
        kCVPixelBufferHeightKey as String: height,
        kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
      ])
    guard writer.canAdd(input) else {
      throw FilmError(code: "unsupported", description: "The writer refused the video input")
    }
    writer.add(input)
    guard writer.startWriting() else {
      throw FilmError(
        code: "encoder",
        description: "startWriting failed: \(String(describing: writer.error))")
    }
    writer.startSession(atSourceTime: .zero)

    self.writer = writer
    self.input = input
    self.adaptor = adaptor
    self.outputURL = url
    self.width = width
    self.height = height
    self.fps = fps
    self.frameIndex = 0
  }

  private func append(_ rgba: Data) throws {
    guard let writer = writer, let input = input, let adaptor = adaptor else {
      throw FilmError(code: "not_started", description: "appendFrame before start")
    }
    guard rgba.count == width * height * 4 else {
      throw FilmError(
        code: "bad_args",
        description: "A frame is \(width * height * 4) bytes; got \(rgba.count)")
    }

    // Wait for the encoder to catch up. It only stays unready this long if
    // it has stopped, which happens when the app is put in the background.
    var waited = 0.0
    while !input.isReadyForMoreMediaData {
      guard writer.status == .writing, waited < 10 else {
        throw FilmError(
          code: "encoder",
          description: "The encoder stopped taking frames: \(String(describing: writer.error))")
      }
      Thread.sleep(forTimeInterval: 0.002)
      waited += 0.002
    }

    guard let pool = adaptor.pixelBufferPool else {
      throw FilmError(code: "encoder", description: "No pixel buffer pool")
    }
    var made: CVPixelBuffer?
    guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &made) == kCVReturnSuccess,
      let buffer = made
    else {
      throw FilmError(code: "encoder", description: "No pixel buffer")
    }

    CVPixelBufferLockBaseAddress(buffer, [])
    guard let base = CVPixelBufferGetBaseAddress(buffer) else {
      CVPixelBufferUnlockBaseAddress(buffer, [])
      throw FilmError(code: "encoder", description: "The pixel buffer has no memory")
    }
    // Dart sends red, green, blue, alpha; the buffer wants blue, green, red,
    // alpha. vImage swaps the channels a row at a time, so a buffer whose
    // rows are padded is filled correctly too.
    let converted: vImage_Error = rgba.withUnsafeBytes { raw in
      var source = vImage_Buffer(
        data: UnsafeMutableRawPointer(mutating: raw.baseAddress!),
        height: vImagePixelCount(height),
        width: vImagePixelCount(width),
        rowBytes: width * 4)
      var target = vImage_Buffer(
        data: base,
        height: vImagePixelCount(height),
        width: vImagePixelCount(width),
        rowBytes: CVPixelBufferGetBytesPerRow(buffer))
      let map: [UInt8] = [2, 1, 0, 3]
      return vImagePermuteChannels_ARGB8888(&source, &target, map, vImage_Flags(kvImageNoFlags))
    }
    CVPixelBufferUnlockBaseAddress(buffer, [])
    guard converted == kvImageNoError else {
      throw FilmError(code: "encoder", description: "Could not copy the frame (\(converted))")
    }

    let time = CMTime(value: frameIndex, timescale: fps)
    guard adaptor.append(buffer, withPresentationTime: time) else {
      throw FilmError(
        code: "encoder",
        description: "The writer refused frame \(frameIndex): \(String(describing: writer.error))")
    }
    frameIndex += 1
  }

  private func finish(_ done: @escaping (Result<String, Error>) -> Void) {
    guard let writer = writer, let input = input, let url = outputURL else {
      done(.failure(FilmError(code: "not_started", description: "finish before start")))
      return
    }
    guard frameIndex > 0, writer.status == .writing else {
      let reason = "Nothing to finish: \(String(describing: writer.error))"
      abandon()
      done(.failure(FilmError(code: "encoder", description: reason)))
      return
    }
    input.markAsFinished()
    // The last frame lasts as long as every other.
    writer.endSession(atSourceTime: CMTime(value: frameIndex, timescale: fps))
    writer.finishWriting {
      self.queue.async {
        if writer.status == .completed {
          self.reset()
          done(.success(url.path))
        } else {
          let reason = "finishWriting failed: \(String(describing: writer.error))"
          self.abandon()
          done(.failure(FilmError(code: "encoder", description: reason)))
        }
      }
    }
  }

  /// Stops the writer, if one is open, and deletes what it wrote.
  private func abandon(keepingScreenOn: Bool = false) {
    if let writer = writer, writer.status == .writing {
      input?.markAsFinished()
      writer.cancelWriting()
    }
    if let url = outputURL {
      try? FileManager.default.removeItem(at: url)
    }
    reset(keepingScreenOn: keepingScreenOn)
  }

  private func reset(keepingScreenOn: Bool = false) {
    writer = nil
    input = nil
    adaptor = nil
    outputURL = nil
    frameIndex = 0
    if !keepingScreenOn {
      keepScreenOn(false)
    }
  }

  /// The phone must not lock while a film is being made: locking stops the
  /// encoder. Whatever the setting was before is put back afterwards.
  private func keepScreenOn(_ on: Bool) {
    DispatchQueue.main.async {
      let app = UIApplication.shared
      if on {
        if self.idleTimerWasDisabled == nil {
          self.idleTimerWasDisabled = app.isIdleTimerDisabled
        }
        app.isIdleTimerDisabled = true
      } else if let before = self.idleTimerWasDisabled {
        app.isIdleTimerDisabled = before
        self.idleTimerWasDisabled = nil
      }
    }
  }

  // MARK: - Sharing

  /// Opens the share sheet for the film at `path`, anchored to the rectangle
  /// Dart gives (`x`, `y`, `width`, `height` in the window's points).
  ///
  /// "Save Video" writes to the photo library, which iOS allows only for an
  /// app whose Info.plist explains why (`NSPhotoLibraryAddUsageDescription`).
  /// Without that line the save can end the app, so the action is left off
  /// the sheet until the line is there. Adding the line brings it back with
  /// no change here.
  private func share(_ args: [String: Any]?, result: @escaping FlutterResult) {
    guard let path = args?["path"] as? String, FileManager.default.fileExists(atPath: path) else {
      result(Self.error("bad_args", "share needs the path of a file that exists"))
      return
    }
    guard let presenter = Self.topViewController() else {
      result(Self.error("no_window", "Nothing to present the share sheet from"))
      return
    }
    let sheet = UIActivityViewController(
      activityItems: [URL(fileURLWithPath: path)], applicationActivities: nil)
    if Bundle.main.object(forInfoDictionaryKey: "NSPhotoLibraryAddUsageDescription") == nil {
      sheet.excludedActivityTypes = [.saveToCameraRoll]
    }
    if let popover = sheet.popoverPresentationController {
      popover.sourceView = presenter.view
      func number(_ key: String) -> CGFloat? {
        (args?[key] as? NSNumber).map { CGFloat($0.doubleValue) }
      }
      if let x = number("x"), let y = number("y"), let w = number("width"),
        let h = number("height"), w > 0, h > 0
      {
        popover.sourceRect = CGRect(x: x, y: y, width: w, height: h)
      } else {
        let bounds = presenter.view.bounds
        popover.sourceRect = CGRect(x: bounds.midX, y: bounds.maxY - 80, width: 1, height: 1)
      }
    }
    sheet.completionWithItemsHandler = { activity, completed, _, _ in
      result(["completed": completed, "activity": activity?.rawValue ?? ""])
    }
    presenter.present(sheet, animated: true)
  }

  private static func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let windows = scenes.flatMap { $0.windows }
    let window = windows.first(where: { $0.isKeyWindow }) ?? windows.first
    var top = window?.rootViewController
    while let presented = top?.presentedViewController {
      top = presented
    }
    return top
  }
}
