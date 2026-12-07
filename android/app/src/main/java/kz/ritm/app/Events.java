package kz.ritm.app;

import org.json.JSONArray;
import org.json.JSONObject;
import java.time.*;
import java.time.format.DateTimeFormatter;
import java.util.*;

/** Computes upcoming events in the device's current time zone from the saved school plan. */
final class Events {
 static final class Event { final long at; final String id,title,body; Event(long a,String i,String t,String b){at=a;id=i;title=t;body=b;} }
 static LocalTime time(String value){try{return LocalTime.parse(value);}catch(Exception e){return null;}}
 static long epoch(LocalDate day,LocalTime t){return day.atTime(t).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli();}
 static boolean quiet(JSONObject o,long at){if(!o.optBoolean("quiet",false))return false;LocalTime a=time(o.optString("quietStart","22:00")),b=time(o.optString("quietEnd","07:00"));if(a==null||b==null||a.equals(b))return false;LocalTime t=Instant.ofEpochMilli(at).atZone(ZoneId.systemDefault()).toLocalTime();return a.isBefore(b)?!t.isBefore(a)&&t.isBefore(b):!t.isBefore(a)||t.isBefore(b);}
 static void add(List<Event> out,JSONObject o,String kind,String identity,long at,String title,String body,long from,long to){if(at<from||at>to||quiet(o,at))return;out.add(new Event(at,kind+"|"+identity+"|"+at,title,body));}
 static List<Event> build(JSONObject plan,long from,long to){
  List<Event> out=new ArrayList<>();JSONObject o=plan.optJSONObject("noticeSettings");if(o==null||!o.optBoolean("enabled",false))return out;JSONArray all=plan.optJSONArray("lessons");JSONObject bells=plan.optJSONObject("bells");
  if(all!=null&&bells!=null){LocalDate begin=Instant.ofEpochMilli(from).atZone(ZoneId.systemDefault()).toLocalDate().minusDays(1), end=Instant.ofEpochMilli(Math.min(to,from+9L*86400000L)).atZone(ZoneId.systemDefault()).toLocalDate().plusDays(1);
   for(LocalDate day=begin;!day.isAfter(end);day=day.plusDays(1)){int dow=day.getDayOfWeek().getValue();if(dow>5)continue;JSONArray lessons=all.optJSONArray(dow-1),times=bells.optJSONArray(dow==1?"mon":"other");if(lessons==null||times==null)continue;
    for(int i=0;i<lessons.length()&&i<times.length();i++){JSONObject lesson=lessons.optJSONObject(i);JSONArray pair=times.optJSONArray(i);if(lesson==null||pair==null)continue;String startText=pair.optString(0),endText=pair.optString(1);LocalTime start=time(startText),finish=time(endText);if(start==null||finish==null)continue;long st=epoch(day,start),en=epoch(day,finish);int num=dow==1?i:i+1;String name=lesson.optString("name","Урок"),room=lesson.optString("room","");String identity=day+"|"+i,body=(num==0?"Классный час":num+" урок")+" · "+name+" · "+startText+(room.isEmpty()?"":" · "+room);
     if(o.optBoolean("lessons",true)){JSONArray leads=o.optJSONArray("leads");if(leads!=null)for(int j=0;j<leads.length();j++){int lead=leads.optInt(j);if(lead!=1&&lead!=5&&lead!=10&&lead!=15&&lead!=30)continue;add(out,o,"lead-"+lead,identity,st-lead*60000L,"Скоро "+(num==0?"классный час":"урок")+" · за "+lead+" мин",body,from,to);}if(o.optBoolean("lessonEnd",true)){String next="";if(o.optBoolean("nextLesson",true)&&i+1<lessons.length()&&i+1<times.length()){JSONObject n=lessons.optJSONObject(i+1);JSONArray nt=times.optJSONArray(i+1);if(n!=null&&nt!=null)next=" · Далее: "+n.optString("name","Урок")+" в "+nt.optString(0);}add(out,o,"end",identity,en,num==0?"Классный час закончился":"Урок "+num+" закончился",name+next,from,to);}else if(o.optBoolean("nextLesson",true)&&i+1<lessons.length()&&i+1<times.length()){JSONObject n=lessons.optJSONObject(i+1);JSONArray nt=times.optJSONArray(i+1);if(n!=null&&nt!=null)add(out,o,"next",identity,en,"Следующий урок",n.optString("name","Урок")+" · "+nt.optString(0),from,to);}}
     if((o.optBoolean("lessons",true)&&o.optBoolean("lessonStart",true))||(o.optBoolean("bells",true)&&i>0))add(out,o,"start",identity,st,o.optBoolean("bells",true)&&i>0?"Перемена закончилась · начало урока":(num==0?"Начало классного часа":"Начало урока "+num),body,from,to);
    }
   }
  }
  if(o.optBoolean("homework",true)){JSONArray hw=plan.optJSONArray("homework");if(hw!=null)for(int i=0;i<hw.length();i++){JSONObject item=hw.optJSONObject(i);if(item==null||item.optBoolean("done",false))continue;try{LocalDateTime due=LocalDateTime.parse(item.optString("due"));long tomorrow=due.minusDays(1).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli();LocalDateTime today=due.toLocalDate().atTime(7,0);if(!today.isBefore(due))today=due.minusMinutes(1);long todayAt=today.atZone(ZoneId.systemDefault()).toInstant().toEpochMilli();String title=item.optString("title"),detail=item.optString("details","");String body=title+" · сдать "+due.format(DateTimeFormatter.ofPattern("yyyy-MM-dd 'в' HH:mm"))+(detail.isEmpty()?"":" · "+detail);String id=item.optString("id");add(out,o,"task-tomorrow",id,tomorrow,"Срок сдачи завтра",body,from,to);add(out,o,"task-today",id,todayAt,"Задание на сегодня",body,from,to);}catch(Exception ignored){}}}
  if(o.optBoolean("important",true)){JSONArray events=plan.optJSONArray("importantEvents");if(events!=null)for(int i=0;i<events.length();i++){JSONObject item=events.optJSONObject(i);if(item==null)continue;try{LocalDateTime due=LocalDateTime.parse(item.optString("due"));int lead=item.optInt("lead",10);if(lead!=0&&lead!=5&&lead!=10&&lead!=30&&lead!=60&&lead!=1440)continue;long at=due.atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()-lead*60000L;String body=item.optString("title")+" · "+due.format(DateTimeFormatter.ofPattern("yyyy-MM-dd 'в' HH:mm"));add(out,o,"important",item.optString("id"),at,"Важное событие",body,from,to);}catch(Exception ignored){}}}
  out.sort((a,b)->{int c=Long.compare(a.at,b.at);return c!=0?c:a.id.compareTo(b.id);});return out;
 }
}
