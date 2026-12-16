package app.vinyltone.lab

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.*
import android.widget.RemoteViews

class ShelfWidget:AppWidgetProvider() {
    override fun onUpdate(context:Context, manager:AppWidgetManager, ids:IntArray) {
        val intent=Intent(context,MainActivity::class.java).setAction("app.vinyltone.SHELF")
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        val open=PendingIntent.getActivity(context,23,intent,PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val lang=context.getSharedPreferences("studio",0).getInt("lang",0).coerceIn(0,3)
        val title=listOf("Коллекция","Record shelf","Colección","唱片架")[lang]
        val view=RemoteViews(context.packageName,R.layout.shelf_widget)
        view.setTextViewText(R.id.shelf_name,"Vinyl Tone\n"+title)
        view.setOnClickPendingIntent(R.id.shelf,open)
        manager.updateAppWidget(ids,view)
    }
}
