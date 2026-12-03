package app.muttasa.muttasa

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/** ودجت «يومي»: الحين أو الجاي، والإنجاز. التطبيق يحدّث البيانات. */
class TodayWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        appWidgetIds.forEach { id ->
            val views = RemoteViews(context.packageName, R.layout.today_widget).apply {
                setTextViewText(R.id.w_title, widgetData.getString("w_title", "مُتَّسَع"))
                setTextViewText(R.id.w_now, widgetData.getString("w_now", "افتح التطبيق"))
                setTextViewText(R.id.w_next, widgetData.getString("w_next", ""))
                setTextViewText(R.id.w_ring, widgetData.getString("w_ring", ""))
                setOnClickPendingIntent(
                    R.id.w_root,
                    HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java),
                )
            }
            appWidgetManager.updateAppWidget(id, views)
        }
    }
}
