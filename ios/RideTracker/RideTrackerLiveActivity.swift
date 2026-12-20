import ActivityKit
import SwiftUI
import UIKit
import WidgetKit

@main
struct RideTrackerBundle: WidgetBundle {
  var body: some Widget {
    RideTrackerLiveActivity()
  }
}

// MARK: - Brand tokens (mirror lib/src/theme/flettra_colors.dart)

private enum Palette {
  // Daylight (lock screen card).
  static let highlight = Color(hex: 0xC5F12E)  // lime: a fill only, never text
  static let onHighlight = Color(hex: 0x11150D)
  static let ink = Color(hex: 0x12140F)
  static let ink2 = Color(hex: 0x5C6156)
  static let surface = Color(hex: 0xFFFFFF)
  static let track = Color(hex: 0xEDEEE6)
  static let warn = Color(hex: 0x8A5B0A)
  static let warnWash = Color(hex: 0xFBF1DC)

  // On black (Dynamic Island).
  static let islandText = Color(hex: 0xFFFFFF)
  static let islandSecondary = Color(hex: 0x9AA692)
  static let islandTrack = Color(hex: 0x272B24)
  static let islandWarning = Color(hex: 0xE8B33D)
}

private extension Color {
  init(hex: UInt32) {
    self.init(
      .sRGB,
      red: Double((hex >> 16) & 0xFF) / 255,
      green: Double((hex >> 8) & 0xFF) / 255,
      blue: Double(hex & 0xFF) / 255,
      opacity: 1
    )
  }
}

/// `motorcycle.fill` only ships with iOS 18; older systems get the arrow.
private let rideGlyphName: String =
  UIImage(systemName: "motorcycle.fill") != nil ? "motorcycle.fill" : "location.north.fill"

private func rideURL(_ rideId: String) -> URL? {
  let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/?#"))
  let id = rideId.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
  return URL(string: "flettra://ride-tracker/\(id)")
}

// MARK: - Activity

struct RideTrackerLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: RideTrackerAttributes.self) { context in
      LockScreenView(state: context.state, isStale: context.isStale)
        .activityBackgroundTint(Palette.surface)
        .activitySystemActionForegroundColor(Palette.ink)
        .widgetURL(rideURL(context.attributes.rideId))
    } dynamicIsland: { context in
      let state = context.state
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          GlyphTile(size: 36, radius: 10)
            .padding(.leading, 4)
        }
        DynamicIslandExpandedRegion(.center) {
          VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
              Text(state.distance)
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(Palette.islandText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
              Text(state.target)
                .font(.subheadline)
                .foregroundColor(Palette.islandText)
                .lineLimit(1)
            }
            // Time and riders share one line: the trailing region is too
            // narrow for "5 riders on the road".
            Text(state.time.map { "\($0) · \(state.riders)" } ?? state.riders)
              .font(.caption)
              .foregroundColor(Palette.islandSecondary)
              .lineLimit(1)
              .minimumScaleFactor(0.8)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        DynamicIslandExpandedRegion(.bottom) {
          VStack(alignment: .leading, spacing: 8) {
            if let progress = state.progress {
              ProgressTrack(
                progress: progress,
                track: Palette.islandTrack,
                dot: Palette.islandText
              )
            }
            if let warning = state.warning, !context.isStale {
              HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                  .font(.caption)
                Text(warning)
                  .font(.caption)
                  .lineLimit(1)
              }
              .foregroundColor(Palette.islandWarning)
            } else if context.isStale {
              Text("Open Flettra to update")
                .font(.caption)
                .foregroundColor(Palette.islandSecondary)
                .lineLimit(1)
            }
          }
          .padding(.horizontal, 4)
          .padding(.top, 4)
        }
      } compactLeading: {
        GlyphDot(size: 18)
      } compactTrailing: {
        Text(state.distance)
          .font(.caption.weight(.semibold))
          .foregroundColor(Palette.islandText)
          .lineLimit(1)
          .minimumScaleFactor(0.7)
      } minimal: {
        GlyphDot(size: 18)
      }
      .widgetURL(rideURL(context.attributes.rideId))
      .keylineTint(Palette.highlight)
    }
  }
}

// MARK: - Lock screen / banner

private struct LockScreenView: View {
  let state: RideTrackerAttributes.ContentState
  let isStale: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      // Row 1: glyph, title, riders.
      HStack(spacing: 10) {
        GlyphTile(size: 28, radius: 8)
        VStack(alignment: .leading, spacing: 1) {
          Text(state.title)
            .font(.subheadline.weight(.semibold))
            .foregroundColor(Palette.ink)
            .lineLimit(1)
            .truncationMode(.tail)
          Text(state.riders)
            .font(.caption)
            .foregroundColor(Palette.ink2)
            .lineLimit(1)
        }
        Spacer(minLength: 0)
      }

      // Rows 2 and 3: distance (+ time), target.
      VStack(alignment: .leading, spacing: 2) {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          Text(state.distance)
            .font(.system(size: 22, weight: .semibold))
            .foregroundColor(Palette.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
          if let time = state.time {
            Text(time)
              .font(.caption)
              .foregroundColor(Palette.ink2)
              .lineLimit(1)
          }
          Spacer(minLength: 0)
        }
        Text(state.target)
          .font(.caption)
          .foregroundColor(Palette.ink2)
          .lineLimit(1)
      }

      // Row 4: progress.
      if let progress = state.progress {
        ProgressTrack(progress: progress, track: Palette.track, dot: Palette.ink)
      }

      // Row 5: warning, or the stale hint.
      if isStale {
        Text("Open Flettra to update")
          .font(.caption)
          .foregroundColor(Palette.ink2)
          .lineLimit(1)
      } else if let warning = state.warning {
        HStack(spacing: 6) {
          Image(systemName: "exclamationmark.triangle.fill")
            .font(.caption)
          Text(warning)
            .font(.caption.weight(.medium))
            .lineLimit(1)
          Spacer(minLength: 0)
        }
        .foregroundColor(Palette.warn)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
          RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.warnWash)
        )
      }
    }
    .padding(16)
  }
}

// MARK: - Pieces

/// Lime rounded square holding the ride glyph in onHighlight.
private struct GlyphTile: View {
  let size: CGFloat
  let radius: CGFloat

  var body: some View {
    RoundedRectangle(cornerRadius: radius, style: .continuous)
      .fill(Palette.highlight)
      .frame(width: size, height: size)
      .overlay(
        Image(systemName: rideGlyphName)
          .font(.system(size: size * 0.5, weight: .semibold))
          .foregroundColor(Palette.onHighlight)
      )
  }
}

/// Lime circle with the glyph, for the compact and minimal island.
private struct GlyphDot: View {
  let size: CGFloat

  var body: some View {
    Circle()
      .fill(Palette.highlight)
      .frame(width: size, height: size)
      .overlay(
        Image(systemName: rideGlyphName)
          .font(.system(size: size * 0.5, weight: .bold))
          .foregroundColor(Palette.onHighlight)
      )
  }
}

/// 8pt capsule track, lime fill up to `progress`, 12pt dot at the fill's end.
private struct ProgressTrack: View {
  let progress: Double
  let track: Color
  let dot: Color

  private let barHeight: CGFloat = 8
  private let dotSize: CGFloat = 12

  var body: some View {
    GeometryReader { geo in
      let clamped = CGFloat(min(max(progress.isFinite ? progress : 0, 0), 1))
      let width = geo.size.width
      let fill = max(barHeight, width * clamped)
      let dotX = min(max(width * clamped, dotSize / 2), width - dotSize / 2)
      ZStack(alignment: .leading) {
        Capsule().fill(track).frame(height: barHeight)
        Capsule().fill(Palette.highlight).frame(width: fill, height: barHeight)
        Circle()
          .fill(dot)
          .frame(width: dotSize, height: dotSize)
          .position(x: dotX, y: geo.size.height / 2)
      }
      .frame(width: width, height: geo.size.height)
    }
    .frame(height: dotSize)
  }
}
