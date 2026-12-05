package com.vjnaveen.actualtrack

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/** Home-screen widget: this month's spending and budget left, plus a quick "Add" button. */
class SpendWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        for (id in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.spend_widget).apply {
                setTextViewText(R.id.widget_month, widgetData.getString("month", "This month"))
                setTextViewText(R.id.widget_spent, widgetData.getString("spent", "Open the app once"))
                setTextViewText(R.id.widget_left, widgetData.getString("left", ""))
                setOnClickPendingIntent(R.id.widget_root, HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java))
                setOnClickPendingIntent(
                    R.id.widget_add,
                    HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, Uri.parse("actualtrack://add")),
                )
            }
            appWidgetManager.updateAppWidget(id, views)
        }
    }
}
