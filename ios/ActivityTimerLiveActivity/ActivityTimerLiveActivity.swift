// Gene - Dec, 26, 2026: Lock Screen Live Activity and Dynamic Island UI (no Home Screen widgets)
import ActivityKit
import SwiftUI
import WidgetKit

@available(iOS 16.1, *)
struct ActivityTimerLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: TimerLiveActivityAttributes.self) { context in
      LockScreenLiveBanner(context: context)
        .activityBackgroundTint(Color(.systemBackground).opacity(0.92))
        .activitySystemActionForegroundColor(liveAccentColor(from: context.state.accentHex))
        .widgetURL(deepLinkUrl(for: context.attributes))
    } dynamicIsland: { context in
      let accent = liveAccentColor(from: context.state.accentHex)
      let symbol = symbolName(for: context.attributes.sessionType)
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          HStack(spacing: 6) {
            Image(systemName: symbol)
              .foregroundColor(accent)
              .font(.headline)
            Text(context.attributes.title)
              .font(.headline)
              .lineLimit(1)
          }
        }
        DynamicIslandExpandedRegion(.trailing) {
          CountdownReadout(state: context.state, accent: accent)
            .font(.title3.monospacedDigit().weight(.bold))
        }
        DynamicIslandExpandedRegion(.bottom) {
          VStack(alignment: .leading, spacing: 6) {
            if !context.state.subtitle.isEmpty {
              Text(context.state.subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            LiveProgressBar(state: context.state, accent: accent)
          }
          .padding(.top, 2)
        }
      } compactLeading: {
        Image(systemName: symbol)
          .foregroundColor(accent)
      } compactTrailing: {
        CountdownReadout(state: context.state, accent: accent)
          .font(.caption.monospacedDigit().weight(.semibold))
          .frame(maxWidth: 56)
      } minimal: {
        Image(systemName: symbol)
          .foregroundColor(accent)
      }
      .widgetURL(deepLinkUrl(for: context.attributes))
    }
  }
}

@available(iOS 16.1, *)
private struct LockScreenLiveBanner: View {
  let context: ActivityViewContext<TimerLiveActivityAttributes>

  var body: some View {
    let accent = liveAccentColor(from: context.state.accentHex)
    let symbol = symbolName(for: context.attributes.sessionType)

    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .center, spacing: 10) {
        ZStack {
          Circle()
            .fill(accent.opacity(0.16))
            .frame(width: 34, height: 34)
          Image(systemName: symbol)
            .foregroundColor(accent)
            .font(.system(size: 16, weight: .semibold))
        }
        VStack(alignment: .leading, spacing: 2) {
          Text(context.attributes.title)
            .font(.headline)
            .lineLimit(1)
          if !context.state.subtitle.isEmpty {
            Text(context.state.subtitle)
              .font(.subheadline)
              .foregroundStyle(.secondary)
              .lineLimit(1)
          }
        }
        Spacer(minLength: 8)
        VStack(alignment: .trailing, spacing: 2) {
          CountdownReadout(state: context.state, accent: accent)
            .font(.title2.monospacedDigit().weight(.bold))
          if context.state.isPaused {
            Text("Paused")
              .font(.caption2.weight(.semibold))
              .foregroundColor(accent)
          }
        }
      }
      LiveProgressBar(state: context.state, accent: accent)
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 12)
  }
}

@available(iOS 16.1, *)
private struct CountdownReadout: View {
  let state: TimerLiveActivityAttributes.ContentState
  let accent: Color

  var body: some View {
    if !state.isPaused, let endsAt = state.endsAt {
      let safeEnd = max(Date.now, endsAt)
      Text(timerInterval: Date.now...safeEnd, countsDown: true)
        .multilineTextAlignment(.trailing)
    } else {
      Text(formatClock(state.remainingSeconds))
        .foregroundColor(state.isPaused ? .secondary : .primary)
    }
  }
}

@available(iOS 16.1, *)
private struct LiveProgressBar: View {
  let state: TimerLiveActivityAttributes.ContentState
  let accent: Color

  var body: some View {
    let total = max(1, state.totalSeconds)
    let elapsed = max(0, total - max(0, state.remainingSeconds))
    let fraction = min(1.0, max(0.0, Double(elapsed) / Double(total)))

    if !state.isPaused, let endsAt = state.endsAt {
      let start = endsAt.addingTimeInterval(-TimeInterval(total))
      let safeEnd = max(start.addingTimeInterval(1), endsAt)
      ProgressView(timerInterval: start...safeEnd, countsDown: false) {
        EmptyView()
      } currentValueLabel: {
        EmptyView()
      }
      .tint(accent)
    } else {
      ProgressView(value: fraction)
        .tint(accent.opacity(0.6))
    }
  }
}

private func symbolName(for sessionType: String) -> String {
  switch sessionType {
  case "brew":
    return "cup.and.saucer.fill"
  case "interval":
    return "bell.fill"
  default:
    return "timer"
  }
}

private func liveAccentColor(from argb: Int) -> Color {
  let r = Double((argb >> 16) & 0xFF) / 255.0
  let g = Double((argb >> 8) & 0xFF) / 255.0
  let b = Double(argb & 0xFF) / 255.0
  return Color(red: r, green: g, blue: b)
}

private func formatClock(_ totalSeconds: Int) -> String {
  let safe = max(0, totalSeconds)
  let hours = safe / 3600
  let minutes = (safe % 3600) / 60
  let seconds = safe % 60
  if hours > 0 {
    return String(format: "%d:%02d:%02d", hours, minutes, seconds)
  }
  return String(format: "%02d:%02d", minutes, seconds)
}

@available(iOS 16.1, *)
private func deepLinkUrl(for attributes: TimerLiveActivityAttributes) -> URL? {
  var components = URLComponents()
  components.scheme = "activitytimer"
  components.host = "live"
  components.queryItems = [
    URLQueryItem(name: "type", value: attributes.sessionType),
    URLQueryItem(name: "id", value: attributes.sessionId),
  ]
  return components.url
}
