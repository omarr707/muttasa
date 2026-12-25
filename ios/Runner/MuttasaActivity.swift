import Foundation
#if canImport(ActivityKit)
import ActivityKit

/// العدّاد في الشاشة المقفلة والجزيرة الديناميكية (القيلولة، النوم، المؤقّت).
/// نفس الملف في التطبيق وفي الإضافة MuttasaWidgets.
@available(iOS 16.1, *)
struct MuttasaActivityAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    var title: String
    var subtitle: String
    /// اسم أيقونة SF Symbols.
    var symbol: String
    var start: Date
    /// لو فيه وقت نهاية (المنبّه): عدّ تنازلي، وإلا عدّاد من البداية.
    var end: Date?
  }

  var kind: String
}
#endif
