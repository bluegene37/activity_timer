// Gene - Dec, 26, 2026: WidgetBundle exporting only the Lock Screen Live Activity (no Home Screen widgets)
import SwiftUI
import WidgetKit

@main
struct ActivityTimerLiveActivityBundle: WidgetBundle {
  var body: some Widget {
    if #available(iOS 16.1, *) {
      ActivityTimerLiveActivity()
    }
  }
}
