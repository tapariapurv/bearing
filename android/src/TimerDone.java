package com.tapariapurv.bearing;

import android.app.*;
import android.content.*;

public class TimerDone extends BroadcastReceiver {
  @Override public void onReceive(Context c, Intent i) {
    NotificationManager n = c.getSystemService(NotificationManager.class);
    n.createNotificationChannel(new NotificationChannel("focus", "Focus timer", NotificationManager.IMPORTANCE_HIGH));
    String t = i.getStringExtra("title");
    n.notify(1, new Notification.Builder(c, "focus").setSmallIcon(R.drawable.ic_timer).setColor(c.getColor(R.color.brand)).setAutoCancel(true)
      .setContentTitle("Time's up").setContentText(t == null || t.isEmpty() ? "Your focus session is done." : t)
      .setContentIntent(PendingIntent.getActivity(c, 2, new Intent(c, Main.class).setAction(Intent.ACTION_VIEW).setData(android.net.Uri.parse("bearing://Focus")), PendingIntent.FLAG_IMMUTABLE)).build());
  }
}
