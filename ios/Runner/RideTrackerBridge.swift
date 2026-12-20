import ActivityKit
import Flutter
import Foundation

/// Native side of the `flettra/ride_tracker` channel: starts, updates and ends
/// the ride Live Activity (lock screen + Dynamic Island), and tells Dart when
/// the user taps it (`flettra://ride-tracker/<rideId>`).
///
/// Every method answers false/nil instead of throwing, and does nothing below
/// iOS 16.2.
final class RideTrackerBridge: NSObject {
  static let shared = RideTrackerBridge()

  private static let channelName = "flettra/ride_tracker"
  private static let defaultStaleAfterSeconds = 180

  private var channel: FlutterMethodChannel?
  /// Set once Dart has called any method, so it is listening for `opened`.
  private var dartReady = false
  /// A tap that arrived before Dart was listening; delivered on the first call.
  private var pendingRideId: String?

  func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: Self.channelName, binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
    self.channel = channel
  }

  // MARK: - Tap on the activity

  /// Handles `flettra://ride-tracker/<rideId>` only. Anything else returns
  /// false so it reaches the plugins (app_links) and Flutter untouched.
  func handleOpenURL(_ url: URL) -> Bool {
    guard url.scheme?.lowercased() == "flettra",
      url.host?.lowercased() == "ride-tracker"
    else { return false }

    // pathComponents are already percent-decoded; the first is "/".
    let rideId = url.pathComponents.first(where: { $0 != "/" }) ?? ""
    if !rideId.isEmpty {
      deliverOpened(rideId)
    }
    return true
  }

  private func deliverOpened(_ rideId: String) {
    guard dartReady, let channel = channel else {
      pendingRideId = rideId
      return
    }
    channel.invokeMethod("opened", arguments: ["rideId": rideId])
  }

  private func markDartReady() {
    guard !dartReady else { return }
    dartReady = true
    if let rideId = pendingRideId {
      pendingRideId = nil
      // After the current call has been answered.
      DispatchQueue.main.async { [weak self] in self?.deliverOpened(rideId) }
    }
  }

  // MARK: - Method calls

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    markDartReady()
    let args = call.arguments as? [String: Any]

    switch call.method {
    case "isSupported":
      if #available(iOS 16.2, *) {
        result(ActivityAuthorizationInfo().areActivitiesEnabled)
      } else {
        result(false)
      }

    case "start":
      guard #available(iOS 16.2, *),
        let rideId = args?["rideId"] as? String, !rideId.isEmpty,
        let raw = args?["state"] as? [String: Any]
      else {
        result(false)
        return
      }
      let parsed = Self.parseState(raw)
      Task { @MainActor in
        result(await Self.start(rideId: rideId, state: parsed.state, staleAfter: parsed.staleAfter))
      }

    case "update":
      guard #available(iOS 16.2, *),
        let raw = args?["state"] as? [String: Any]
      else {
        result(false)
        return
      }
      let parsed = Self.parseState(raw)
      Task { @MainActor in
        result(await Self.update(state: parsed.state, staleAfter: parsed.staleAfter))
      }

    case "end":
      let immediate = (args?["immediate"] as? NSNumber)?.boolValue ?? false
      guard #available(iOS 16.2, *) else {
        result(nil)
        return
      }
      Task { @MainActor in
        await Self.endAll(immediate: immediate)
        result(nil)
      }

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: - ActivityKit

  @available(iOS 16.2, *)
  private static func parseState(
    _ raw: [String: Any]
  ) -> (state: RideTrackerAttributes.ContentState, staleAfter: Int) {
    func string(_ key: String) -> String? { raw[key] as? String }
    let state = RideTrackerAttributes.ContentState(
      title: string("title") ?? "",
      riders: string("riders") ?? "",
      distance: string("distance") ?? "",
      target: string("target") ?? "",
      time: string("time"),
      progress: (raw["progress"] as? NSNumber)?.doubleValue,  // NSNull -> nil
      warning: string("warning")
    )
    let staleAfter = (raw["staleAfterSeconds"] as? NSNumber)?.intValue
      ?? defaultStaleAfterSeconds
    return (state, max(staleAfter, 1))
  }

  @available(iOS 16.2, *)
  private static func content(
    _ state: RideTrackerAttributes.ContentState, staleAfter: Int
  ) -> ActivityContent<RideTrackerAttributes.ContentState> {
    ActivityContent(
      state: state,
      staleDate: Date().addingTimeInterval(TimeInterval(staleAfter))
    )
  }

  @available(iOS 16.2, *)
  private static func start(
    rideId: String, state: RideTrackerAttributes.ContentState, staleAfter: Int
  ) async -> Bool {
    let all = Activity<RideTrackerAttributes>.activities
    for activity in all where activity.attributes.rideId != rideId {
      await activity.end(nil, dismissalPolicy: .immediate)
    }
    let same = all.filter { $0.attributes.rideId == rideId && isLive($0) }
    if !same.isEmpty {
      for activity in same {
        await activity.update(content(state, staleAfter: staleAfter))
      }
      return true
    }
    do {
      _ = try Activity.request(
        attributes: RideTrackerAttributes(rideId: rideId),
        content: content(state, staleAfter: staleAfter),
        pushType: nil
      )
      return true
    } catch {
      return false
    }
  }

  @available(iOS 16.2, *)
  private static func update(
    state: RideTrackerAttributes.ContentState, staleAfter: Int
  ) async -> Bool {
    let live = Activity<RideTrackerAttributes>.activities.filter(isLive)
    guard !live.isEmpty else { return false }
    for activity in live {
      await activity.update(content(state, staleAfter: staleAfter))
    }
    return true
  }

  @available(iOS 16.2, *)
  private static func endAll(immediate: Bool) async {
    for activity in Activity<RideTrackerAttributes>.activities {
      await activity.end(nil, dismissalPolicy: immediate ? .immediate : .default)
    }
  }

  @available(iOS 16.2, *)
  private static func isLive(_ activity: Activity<RideTrackerAttributes>) -> Bool {
    switch activity.activityState {
    case .active, .stale: return true
    default: return false
    }
  }
}
