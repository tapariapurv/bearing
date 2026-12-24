package com.tapariapurv.bearing;

import android.app.*;
import android.content.*;
import android.location.*;
import android.net.Uri;
import android.os.Build;
import java.util.*;
import org.json.*;

/** "Remind me when I get there": Android watches the places itself, so this also works while Bearing is closed and after a restart. */
public class Place extends BroadcastReceiver {
  static final int RADIUS = 150;
  static SharedPreferences prefs(Context c) { return c.getSharedPreferences("places", 0); }
  static boolean may(Context c, String p) { return c.checkSelfPermission("android.permission." + p) == 0; }
  static PendingIntent alert(Context c, String id) {   // mutable: Android adds whether you came or left
    return PendingIntent.getBroadcast(c, 3, new Intent(c, Place.class).setData(new Uri.Builder().scheme("place").authority(id).build()), PendingIntent.FLAG_UPDATE_CURRENT | (Build.VERSION.SDK_INT >= 31 ? PendingIntent.FLAG_MUTABLE : 0));
  }
  static JSONArray list(Context c) { try { return new JSONArray(prefs(c).getString("list", "[]")); } catch (JSONException e) { return new JSONArray(); } }

  /** Replaces the watched places. A place you are standing in when you add it rings the next time you come. */
  static void set(Context c, String json) throws JSONException {
    JSONArray next = new JSONArray(json), old = list(c);
    LocationManager lm = c.getSystemService(LocationManager.class);
    Set<String> had = new HashSet<>(), keep = new HashSet<>(), inside = new HashSet<>(prefs(c).getStringSet("inside", new HashSet<>()));
    for (int i = 0; i < old.length(); i++) { JSONObject p = old.getJSONObject(i); had.add(key(p)); lm.removeProximityAlert(alert(c, p.getString("id"))); }
    Location here = null;
    if (may(c, "ACCESS_FINE_LOCATION")) for (String s : lm.getProviders(true)) { Location l = lm.getLastKnownLocation(s); if (l != null && (here == null || l.getTime() > here.getTime())) here = l; }
    for (int i = 0; i < next.length(); i++) {
      JSONObject p = next.getJSONObject(i); String id = p.getString("id"); keep.add(id);
      if (had.contains(key(p))) continue;
      inside.remove(id);
      float[] d = new float[1];
      if (here != null) { Location.distanceBetween(here.getLatitude(), here.getLongitude(), p.getDouble("lat"), p.getDouble("lon"), d); if (d[0] <= RADIUS) inside.add(id); }
    }
    inside.retainAll(keep);
    prefs(c).edit().putString("list", next.toString()).putStringSet("inside", inside).apply();
    watch(c);
  }
  static String key(JSONObject p) throws JSONException { return p.getString("id") + p.getDouble("lat") + "," + p.getDouble("lon"); }

  static void watch(Context c) {
    if (!may(c, "ACCESS_FINE_LOCATION")) return;
    LocationManager lm = c.getSystemService(LocationManager.class); JSONArray l = list(c);
    for (int i = 0; i < l.length(); i++) try {
      JSONObject p = l.getJSONObject(i); lm.addProximityAlert(p.getDouble("lat"), p.getDouble("lon"), RADIUS, -1, alert(c, p.getString("id")));
    } catch (JSONException | SecurityException e) { }
  }

  @Override public void onReceive(Context c, Intent i) {
    if (Intent.ACTION_BOOT_COMPLETED.equals(i.getAction())) { watch(c); return; }
    if (i.getData() == null || !i.hasExtra(LocationManager.KEY_PROXIMITY_ENTERING)) return;
    String id = i.getData().getAuthority(); boolean in = i.getBooleanExtra(LocationManager.KEY_PROXIMITY_ENTERING, false);
    Set<String> inside = new HashSet<>(prefs(c).getStringSet("inside", new HashSet<>()));
    boolean news = in ? inside.add(id) : inside.remove(id);
    prefs(c).edit().putStringSet("inside", inside).apply();
    if (!in || !news) return;
    JSONArray l = list(c);
    for (int n = 0; n < l.length(); n++) {
      JSONObject p = l.optJSONObject(n); if (p == null || !id.equals(p.optString("id"))) continue;
      NotificationManager m = c.getSystemService(NotificationManager.class);
      m.createNotificationChannel(new NotificationChannel("places", "Place reminders", NotificationManager.IMPORTANCE_HIGH));
      m.notify(id, 2, new Notification.Builder(c, "places").setSmallIcon(R.drawable.ic_timer).setColor(c.getColor(R.color.brand)).setAutoCancel(true)
        .setContentTitle(p.optString("title")).setContentText(p.optString("name"))
        .setContentIntent(PendingIntent.getActivity(c, 3, new Intent(c, Main.class).setAction(Intent.ACTION_VIEW).setData(Uri.parse("bearing://Tasks")), PendingIntent.FLAG_IMMUTABLE)).build());
    }
  }
}
