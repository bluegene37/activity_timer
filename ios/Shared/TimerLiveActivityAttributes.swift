// Gene - Dec, 26, 2026: shared ActivityKit attributes compiled into Runner and ActivityTimerLiveActivity
import Foundation

#if canImport(ActivityKit)
import ActivityKit

@available(iOS 16.1, *)
public struct TimerLiveActivityAttributes: ActivityAttributes {
  public struct ContentState: Codable, Hashable {
    public var subtitle: String
    public var endsAt: Date?
    public var remainingSeconds: Int
    public var totalSeconds: Int
    public var isPaused: Bool
    public var accentHex: Int

    public init(
      subtitle: String,
      endsAt: Date?,
      remainingSeconds: Int,
      totalSeconds: Int,
      isPaused: Bool,
      accentHex: Int
    ) {
      self.subtitle = subtitle
      self.endsAt = endsAt
      self.remainingSeconds = remainingSeconds
      self.totalSeconds = totalSeconds
      self.isPaused = isPaused
      self.accentHex = accentHex
    }
  }

  public var sessionType: String
  public var sessionId: String
  public var title: String

  public init(sessionType: String, sessionId: String, title: String) {
    self.sessionType = sessionType
    self.sessionId = sessionId
    self.title = title
  }
}
#endif
