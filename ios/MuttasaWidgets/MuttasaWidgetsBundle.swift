import SwiftUI
import WidgetKit

@main
struct MuttasaWidgetsBundle: WidgetBundle {
  var body: some Widget {
    if #available(iOS 16.1, *) {
      MuttasaLiveActivity()
    }
  }
}
