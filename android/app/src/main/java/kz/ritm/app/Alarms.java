package kz.ritm.app;

import android.Manifest;
import android.app.*;
import android.content.*;
import android.content.pm.PackageManager;
import android.os.Build;
import org.json.JSONObject;
import java.util.*;

final class Alarms {
 static final String STORE="ritm_alarm_store", PLAN="plan", SCHEDULED="scheduled";
 static SharedPreferences prefs(Context c){return c.getSharedPreferences(STORE,Context.MODE_PRIVATE);}
 static PendingIntent alarmIntent(Context c){return PendingIntent.getBroadcast(c,42,new Intent(c,AlarmReceiver.class),PendingIntent.FLAG_UPDATE_CURRENT|PendingIntent.FLAG_IMMUTABLE);}
 static boolean exact(Context c){return Build.VERSION.SDK_INT<31||((AlarmManager)c.getSystemService(Context.ALARM_SERVICE)).canScheduleExactAlarms();}
 static boolean allowed(Context c){return (Build.VERSION.SDK_INT<33||c.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)==PackageManager.PERMISSION_GRANTED)&&((NotificationManager)c.getSystemService(Context.NOTIFICATION_SERVICE)).areNotificationsEnabled();}
 static JSONObject plan(Context c){try{return new JSONObject(prefs(c).getString(PLAN,"{}"));}catch(Exception e){return new JSONObject();}}
 static void schedule(Context c){AlarmManager alarm=(AlarmManager)c.getSystemService(Context.ALARM_SERVICE);alarm.cancel(alarmIntent(c));long now=System.currentTimeMillis();JSONObject plan=plan(c);List<Events.Event> events=Events.build(plan,now+1000,now+50L*366*86400000L);if(events.isEmpty()){prefs(c).edit().remove(SCHEDULED).apply();return;}long when=events.get(0).at;prefs(c).edit().putLong(SCHEDULED,when).commit();try{if(exact(c))alarm.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP,when,alarmIntent(c));else alarm.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP,when,alarmIntent(c));}catch(SecurityException ex){alarm.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP,when,alarmIntent(c));}}
 static String channelId(boolean sound,boolean vibration){return "ritm_v2_"+(sound?"sound":"silent")+"_"+(vibration?"vibrate":"still");}
 static void channels(Context c){NotificationManager nm=(NotificationManager)c.getSystemService(Context.NOTIFICATION_SERVICE);for(boolean sound:new boolean[]{false,true})for(boolean vibration:new boolean[]{false,true}){String label="Ritm — "+(sound?"звук":"без звука")+(vibration?", вибрация":", без вибрации");NotificationChannel ch=new NotificationChannel(channelId(sound,vibration),label,(sound||vibration)?NotificationManager.IMPORTANCE_DEFAULT:NotificationManager.IMPORTANCE_LOW);ch.setDescription("Напоминания об уроках, заданиях и событиях");if(!sound)ch.setSound(null,null);ch.enableVibration(vibration);if(vibration)ch.setVibrationPattern(new long[]{0,200,100,200});nm.createNotificationChannel(ch);}}
 static void show(Context c,String id,String title,String body,boolean sound,boolean vibration){if(!allowed(c))return;channels(c);Intent launch=new Intent(c,MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP|Intent.FLAG_ACTIVITY_SINGLE_TOP);PendingIntent open=PendingIntent.getActivity(c,0,launch,PendingIntent.FLAG_UPDATE_CURRENT|PendingIntent.FLAG_IMMUTABLE);Notification.Builder builder=new Notification.Builder(c,channelId(sound,vibration)).setSmallIcon(c.getResources().getIdentifier("ic_ritm","drawable",c.getPackageName())).setContentTitle(title).setContentText(body).setStyle(new Notification.BigTextStyle().bigText(body)).setContentIntent(open).setAutoCancel(true);((NotificationManager)c.getSystemService(Context.NOTIFICATION_SERVICE)).notify(id.hashCode(),builder.build());}
 static void fire(Context c){long now=System.currentTimeMillis(),scheduled=prefs(c).getLong(SCHEDULED,now);JSONObject plan=plan(c),opt=plan.optJSONObject("noticeSettings");if(opt==null||!opt.optBoolean("enabled",false)){schedule(c);return;}
  // Recompute against the newest plan, so completed/deleted homework is never emitted.
  if(!Events.quiet(opt,now)){long earliest=Math.max(scheduled-1000,now-3600000);for(Events.Event e:Events.build(plan,earliest,now+500)){String key="fired_"+Integer.toHexString(e.id.hashCode());if(prefs(c).contains(key))continue;prefs(c).edit().putLong(key,now).commit();show(c,e.id,e.title,e.body,opt.optBoolean("sound",true),opt.optBoolean("vibration",false));}}
  SharedPreferences.Editor edit=prefs(c).edit();for(Map.Entry<String,?> x:prefs(c).getAll().entrySet())if(x.getKey().startsWith("fired_")&&x.getValue() instanceof Long&&(Long)x.getValue()<now-14L*86400000L)edit.remove(x.getKey());edit.apply();schedule(c);
 }
}
