import ActivityKit
import SwiftUI
import WidgetKit

private let plum = Color(red: 0.31, green: 0.13, blue: 0.24)
private let coral = Color(red: 0.89, green: 0.38, blue: 0.27)

@available(iOS 16.1, *)
private struct TimerText: View {
  let state: MuttasaActivityAttributes.ContentState
  var body: some View {
    if let end = state.end, end > Date() {
      Text(timerInterval: Date()...end, countsDown: true)
        .monospacedDigit()
    } else {
      Text(state.start, style: .timer).monospacedDigit()
    }
  }
}

@available(iOS 16.1, *)
struct MuttasaLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: MuttasaActivityAttributes.self) { ctx in
      // الشاشة المقفلة.
      HStack(spacing: 12) {
        Image(systemName: ctx.state.symbol)
          .font(.title2)
          .foregroundColor(coral)
        VStack(alignment: .leading, spacing: 2) {
          Text(ctx.state.title).font(.headline)
          if !ctx.state.subtitle.isEmpty {
            Text(ctx.state.subtitle).font(.caption).foregroundColor(.secondary)
          }
        }
        Spacer()
        TimerText(state: ctx.state)
          .font(.title2.weight(.semibold))
          .frame(maxWidth: 110, alignment: .trailing)
      }
      .padding(16)
      .environment(\.layoutDirection, .rightToLeft)
      .activityBackgroundTint(Color(.systemBackground).opacity(0.9))
      .activitySystemActionForegroundColor(plum)
    } dynamicIsland: { ctx in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Image(systemName: ctx.state.symbol).foregroundColor(coral)
        }
        DynamicIslandExpandedRegion(.trailing) {
          TimerText(state: ctx.state).frame(maxWidth: 90)
        }
        DynamicIslandExpandedRegion(.bottom) {
          Text(ctx.state.title).font(.headline)
        }
      } compactLeading: {
        Image(systemName: ctx.state.symbol).foregroundColor(coral)
      } compactTrailing: {
        TimerText(state: ctx.state).frame(maxWidth: 52)
      } minimal: {
        Image(systemName: ctx.state.symbol).foregroundColor(coral)
      }
    }
  }
}
