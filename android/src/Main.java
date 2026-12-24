package com.tapariapurv.bearing;

import android.app.*;
import android.content.*;
import android.net.Uri;
import android.os.*;
import android.view.*;
import android.webkit.*;

/** The Bearing web app in its own window, plus what a browser tab can't do: share to Bearing, app shortcuts, and a timer that rings. */
public class Main extends Activity {
  static final String HOST = "bearing-planner.vercel.app", APP = "https://" + HOST + "/app/";
  WebView web;
  Runnable asked;   // answers the page once you have allowed or refused location

  @Override protected void onCreate(Bundle b) {
    super.onCreate(b);
    web = new WebView(this);
    web.setBackgroundColor(getColor(R.color.bg));
    WebSettings s = web.getSettings();
    s.setJavaScriptEnabled(true); s.setDomStorageEnabled(true); s.setAllowFileAccess(false);
    web.addJavascriptInterface(new Bridge(), "BearingAndroid");
    web.setWebChromeClient(new WebChromeClient() {
      @Override public void onGeolocationPermissionsShowPrompt(String origin, GeolocationPermissions.Callback cb) {
        if (!HOST.equals(Uri.parse(origin).getHost())) cb.invoke(origin, false, false);
        else if (Place.may(Main.this, "ACCESS_FINE_LOCATION")) cb.invoke(origin, true, false);
        else { asked = () -> cb.invoke(origin, Place.may(Main.this, "ACCESS_FINE_LOCATION"), false); ask(2, "ACCESS_FINE_LOCATION", "ACCESS_COARSE_LOCATION"); }
      }
    });
    web.setWebViewClient(new WebViewClient() {
      @Override public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest r) {   // only Bearing opens in here
        Uri u = r.getUrl();
        if ("https".equals(u.getScheme()) && HOST.equals(u.getHost()) && String.valueOf(u.getPath()).startsWith("/app")) return false;
        try { startActivity(new Intent(Intent.ACTION_VIEW, u)); } catch (ActivityNotFoundException e) { }
        return true;
      }
      @Override public void onReceivedError(WebView v, WebResourceRequest r, WebResourceError e) {
        if (r.isForMainFrame()) v.loadDataWithBaseURL(null, "<meta name=viewport content='width=device-width'><style>:root{color-scheme:light dark}body{font:17px/1.5 sans-serif;display:grid;place-items:center;height:90vh;margin:0;text-align:center}a{display:inline-block;background:#2E9E74;color:#fff;text-decoration:none;border-radius:99px;padding:12px 24px}</style><div><p>Bearing can't connect right now.</p><a href='" + APP + "'>Try again</a></div>", "text/html", "utf-8", null);
      }
    });
    web.setOnApplyWindowInsetsListener((v, in) -> {   // keep clear of the status bar, navigation bar and keyboard
      if (Build.VERSION.SDK_INT >= 30) {
        android.graphics.Insets i = in.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout() | WindowInsets.Type.ime());
        ((View) v.getParent()).setPadding(i.left, i.top, i.right, i.bottom);
        return WindowInsets.CONSUMED;
      }
      return v.onApplyWindowInsets(in);
    });
    setContentView(web);
    if (Build.VERSION.SDK_INT >= 33) getOnBackInvokedDispatcher().registerOnBackInvokedCallback(0, this::back);
    if (b == null || web.restoreState(b) == null) web.loadUrl(APP + route(getIntent()));
  }
  void ask(int code, String... p) { for (int i = 0; i < p.length; i++) p[i] = "android.permission." + p[i]; requestPermissions(p, code); }
  /** Place reminders need location, then "all the time" so they ring while Bearing is closed. Android asks for these one by one. */
  void askPlaces() {
    if (Place.list(this).length() == 0) return;
    if (Build.VERSION.SDK_INT >= 33 && !Place.may(this, "POST_NOTIFICATIONS") && once("notify")) ask(3, "POST_NOTIFICATIONS");
    else if (!Place.may(this, "ACCESS_FINE_LOCATION")) { if (once("fine")) ask(3, "ACCESS_FINE_LOCATION", "ACCESS_COARSE_LOCATION"); }
    else if (Build.VERSION.SDK_INT >= 29 && !Place.may(this, "ACCESS_BACKGROUND_LOCATION") && once("always")) {
      android.widget.Toast.makeText(this, "Choose \"Allow all the time\" to be reminded while Bearing is closed", android.widget.Toast.LENGTH_LONG).show(); ask(3, "ACCESS_BACKGROUND_LOCATION");
    }
  }
  boolean once(String k) { SharedPreferences p = Place.prefs(this); boolean first = !p.contains(k); p.edit().putBoolean(k, true).apply(); return first; }
  @Override public void onRequestPermissionsResult(int code, String[] p, int[] r) {
    if (code == 2 && asked != null) { asked.run(); asked = null; }
    if (code == 3) { Place.watch(this); askPlaces(); }
  }
  @Override protected void onNewIntent(Intent i) { super.onNewIntent(i); String r = route(i); if (!r.isEmpty()) web.loadUrl(APP + r); }
  @Override protected void onSaveInstanceState(Bundle b) { super.onSaveInstanceState(b); web.saveState(b); }
  @Override public void onBackPressed() { back(); }
  private void back() { if (web.canGoBack()) web.goBack(); else moveTaskToBack(true); }

  /** Shared text and shortcuts travel in the fragment, which never leaves the phone. */
  static String route(Intent i) {
    if (Intent.ACTION_SEND.equals(i.getAction())) {
      String t = i.getStringExtra(Intent.EXTRA_TEXT), s = i.getStringExtra(Intent.EXTRA_SUBJECT);
      String all = ((s == null ? "" : s + " ") + (t == null ? "" : t)).trim();
      return all.isEmpty() ? "" : "#add=" + Uri.encode(all);
    }
    return i.getData() != null && "bearing".equals(i.getData().getScheme()) ? "#" + Uri.encode(i.getData().getHost()) : "";
  }

  class Bridge {
    /** The open tasks that wait for a place: [{id, title, name, lat, lon}]. */
    @JavascriptInterface public void places(String json) {
      runOnUiThread(() -> { try { Place.set(Main.this, json); askPlaces(); } catch (org.json.JSONException e) { } });
    }
    /** Rings when a focus session is up; 0 cancels. */
    @JavascriptInterface public void timer(String at, String title) {
      long t; try { t = Long.parseLong(at); } catch (NumberFormatException e) { return; }
      AlarmManager am = getSystemService(AlarmManager.class);
      PendingIntent p = PendingIntent.getBroadcast(Main.this, 1, new Intent(Main.this, TimerDone.class).putExtra("title", title), PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
      am.cancel(p);
      if (t <= System.currentTimeMillis()) return;
      if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission("android.permission.POST_NOTIFICATIONS") != 0) runOnUiThread(() -> requestPermissions(new String[] { "android.permission.POST_NOTIFICATIONS" }, 1));
      if (Build.VERSION.SDK_INT < 31 || am.canScheduleExactAlarms()) am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, t, p);
      else am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, t, p);
    }
  }
}
