import ActivityKit
import Foundation

/// The Live Activity shown on the lock screen and in the Dynamic Island while
/// a ride is in progress. Compiled into both the Runner app (which starts,
/// updates and ends it) and the RideTracker widget extension (which draws it).
///
/// Every string is written by the Dart side; the native views only lay it out.
@available(iOS 16.2, *)
struct RideTrackerAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    var title: String
    var riders: String
    var distance: String
    var target: String
    var time: String?
    var progress: Double?  // 0...1
    var warning: String?
  }

  var rideId: String
}
