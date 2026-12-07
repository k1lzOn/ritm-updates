package kz.ritm.app;

import android.Manifest;
import android.app.Activity;
import android.content.*;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.*;
import android.provider.MediaStore;
import android.provider.Settings;
import android.webkit.*;
import org.json.JSONObject;
import java.io.InputStream;
import java.util.*;

public class MainActivity extends Activity {
 private static final String HOME="https://appassets.androidplatform.net/assets/index.html";
 private WebView web; private ValueCallback<Uri[]> fileCallback; private Uri cameraUri; private String pendingExport; private volatile boolean verifiedUpdate=false; private static final java.util.concurrent.atomic.AtomicBoolean updating=new java.util.concurrent.atomic.AtomicBoolean(false);
 private UpdateInstaller updateInstaller;
 private boolean activityForeground=false;
 private float insetTop, insetBottom, insetLeft, insetRight;
 private void pushSystemInsets(){
  if(web==null)return;
  String script=String.format(Locale.ROOT,
   "(function(){var r=document.documentElement;if(!r)return;r.dataset.ritmInsets='native';r.style.setProperty('--sat','%.3fpx');r.style.setProperty('--sab','%.3fpx');r.style.setProperty('--sal','%.3fpx');r.style.setProperty('--sar','%.3fpx');})();",
   insetTop,insetBottom,insetLeft,insetRight);
  web.evaluateJavascript(script,null);
 }
 // Rebuild WebView's InputConnection after initial page load or an explicit
 // screen transition. restartInput does not ask Android to show the keyboard.
 private void refreshTextInputConnection(){
  if(web==null)return;
  web.post(()->{
   if(web==null||isFinishing())return;
   android.view.inputmethod.InputMethodManager imm=(android.view.inputmethod.InputMethodManager)getSystemService(INPUT_METHOD_SERVICE);
   if(imm!=null)imm.restartInput(web);
  });
 }
 @Override public void onCreate(Bundle saved){
  super.onCreate(saved);
  getWindow().getDecorView().setBackgroundColor(android.graphics.Color.rgb(16,9,29));
  getWindow().setStatusBarColor(android.graphics.Color.TRANSPARENT);
  getWindow().setNavigationBarColor(android.graphics.Color.TRANSPARENT);
  if(Build.VERSION.SDK_INT>=29)getWindow().setNavigationBarContrastEnforced(false);
  if(Build.VERSION.SDK_INT>=35)getWindow().setDecorFitsSystemWindows(false);
  web=new WebView(this);
  web.setFocusable(true);
  web.setFocusableInTouchMode(true);
  web.setBackgroundColor(android.graphics.Color.TRANSPARENT);
  setContentView(web);
  if(Build.VERSION.SDK_INT>=35){
   web.setOnApplyWindowInsetsListener((view,insets)->{
    android.graphics.Insets bars=insets.getInsets(android.view.WindowInsets.Type.systemBars()|android.view.WindowInsets.Type.displayCutout());
    float density=getResources().getDisplayMetrics().density;
    if(density<=0)density=1;
    insetTop=bars.top/density; insetBottom=bars.bottom/density;
    insetLeft=bars.left/density; insetRight=bars.right/density;
    pushSystemInsets();
    return insets;
   });
   web.requestApplyInsets();
  }
  WebSettings ws=web.getSettings();CookieManager.getInstance().setAcceptCookie(true);CookieManager.getInstance().setAcceptThirdPartyCookies(web,true);ws.setJavaScriptEnabled(true);ws.setDomStorageEnabled(true);ws.setAllowFileAccess(false);ws.setAllowContentAccess(true);ws.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);updateInstaller=new UpdateInstaller(this,web,updating);web.addJavascriptInterface(new Bridge(),"RitmAndroid");
  web.setWebViewClient(new WebViewClient(){
   @Override public void onPageFinished(WebView view,String url){super.onPageFinished(view,url);if(HOME.equals(url)){pushSystemInsets();refreshTextInputConnection();notifyUpdateForeground();if(updateInstaller!=null)updateInstaller.syncUi();}}
   @Override public WebResourceResponse shouldInterceptRequest(WebView view,WebResourceRequest req){Uri u=req.getUrl();if("https".equals(u.getScheme())&&"appassets.androidplatform.net".equals(u.getHost())&&"/assets/index.html".equals(u.getPath()))try{InputStream in=getAssets().open("index.html");Map<String,String> headers=new HashMap<>();headers.put("Cache-Control","no-store");return new WebResourceResponse("text/html","UTF-8",200,"OK",headers,in);}catch(Exception ignored){}return null;}
   @Override public boolean shouldOverrideUrlLoading(WebView view,WebResourceRequest req){Uri u=req.getUrl();if(HOME.equals(u.toString()))return false;if("https".equals(u.getScheme())||"http".equals(u.getScheme()))try{startActivity(new Intent(Intent.ACTION_VIEW,u));}catch(Exception ignored){}return true;}
  });
  web.setWebChromeClient(new WebChromeClient(){@Override public boolean onShowFileChooser(WebView v,ValueCallback<Uri[]> callback,FileChooserParams params){if(fileCallback!=null)fileCallback.onReceiveValue(null);fileCallback=callback;cameraUri=null;try{Intent content=new Intent(Intent.ACTION_GET_CONTENT);StringBuilder accepted=new StringBuilder();for(String type:params.getAcceptTypes())if(type!=null)accepted.append(type.toLowerCase(Locale.ROOT)).append(",");String types=accepted.toString();boolean json=types.contains("json")&&!types.contains("image/")&&!types.contains(".txt");boolean images=types.contains("image/");boolean mixed=images&&(types.contains(".txt")||types.contains("text/"));content.setType(json?"application/json":mixed?"*/*":"image/*");content.putExtra(Intent.EXTRA_ALLOW_MULTIPLE,params.getMode()==FileChooserParams.MODE_OPEN_MULTIPLE);content.addCategory(Intent.CATEGORY_OPENABLE);Intent chooser=Intent.createChooser(content,json?"Выбери копию Ritm":mixed?"Выбери фото или текстовый документ":"Выбери фото");if(images&&Build.VERSION.SDK_INT>=29){Intent camera=new Intent(MediaStore.ACTION_IMAGE_CAPTURE);if(camera.resolveActivity(getPackageManager())!=null){ContentValues values=new ContentValues();values.put(MediaStore.Images.Media.DISPLAY_NAME,"Ritm_"+System.currentTimeMillis()+".jpg");values.put(MediaStore.Images.Media.MIME_TYPE,"image/jpeg");cameraUri=getContentResolver().insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI,values);if(cameraUri!=null){camera.putExtra(MediaStore.EXTRA_OUTPUT,cameraUri);camera.addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION|Intent.FLAG_GRANT_READ_URI_PERMISSION);chooser.putExtra(Intent.EXTRA_INITIAL_INTENTS,new Intent[]{camera});}}}startActivityForResult(chooser,91);return true;}catch(Exception ex){fileCallback.onReceiveValue(null);fileCallback=null;return false;}}});
  web.loadUrl(HOME);Alarms.schedule(this);
 }
 @Override protected void onActivityResult(int request,int result,Intent data){super.onActivityResult(request,result,data);if(request==91&&fileCallback!=null){Uri[] values=null;if(result==RESULT_OK){if(data!=null&&data.getClipData()!=null){int n=data.getClipData().getItemCount();values=new Uri[n];for(int i=0;i<n;i++)values[i]=data.getClipData().getItemAt(i).getUri();}else if(data!=null&&data.getData()!=null)values=new Uri[]{data.getData()};else if(cameraUri!=null)values=new Uri[]{cameraUri};}fileCallback.onReceiveValue(values);fileCallback=null;cameraUri=null;}else if(request==92){Alarms.schedule(this);notifyWebStatus();}else if(request==95){if(verifiedUpdate&&Build.VERSION.SDK_INT>=26&&getPackageManager().canRequestPackageInstalls())openUpdateInstaller();}else if(request==94){if(result==RESULT_OK&&data!=null&&data.getData()!=null&&pendingExport!=null)try(java.io.OutputStream out=getContentResolver().openOutputStream(data.getData())){if(out!=null)out.write(pendingExport.getBytes(java.nio.charset.StandardCharsets.UTF_8));}catch(Exception ignored){}pendingExport=null;}}
 @Override public void onRequestPermissionsResult(int request,String[] perms,int[] results){super.onRequestPermissionsResult(request,perms,results);if(request==93){Alarms.schedule(this);notifyWebStatus();}}
 @Override protected void onResume(){super.onResume();activityForeground=true;if(web!=null){Alarms.schedule(this);notifyWebStatus();notifyUpdateForeground();}if(updateInstaller!=null)updateInstaller.onResume();}
 @Override protected void onPause(){activityForeground=false;notifyUpdateForeground();if(updateInstaller!=null)updateInstaller.onPause();super.onPause();}
 private void notifyUpdateForeground(){if(web!=null)web.evaluateJavascript("window.ritmUpdateSetForeground&&window.ritmUpdateSetForeground("+(activityForeground?"true":"false")+")",null);}
 @Override protected void onDestroy(){if(updateInstaller!=null)updateInstaller.onDestroy();super.onDestroy();}
 private void notifyWebStatus(){if(web!=null)web.post(()->web.evaluateJavascript("window.dispatchEvent(new Event('focus'))",null));}
 @Override public void onBackPressed(){web.evaluateJavascript("(()=>{let u=document.getElementById('r2UpdateDialog');if(u&&u.classList.contains('open')){let later=document.getElementById('r2UpdateLater');if(later&&!later.hidden)later.click();return true}if(window.ritmAiBack&&window.ritmAiBack())return true;let a=document.getElementById('aiOverlay');if(a&&a.classList.contains('open')){document.getElementById('aiClose').click();return true}let m=document.getElementById('modal');if(m&&m.classList.contains('open')){document.getElementById('cancelEdit').click();return true}let v=document.querySelector('.view.active');if(v&&v.id!=='homeView'){document.querySelector('.mobile-nav [data-view=home]').click();return true}return false})()",value->{if(!"true".equals(value))finish();});}
 private void updateStatus(String message){if(web!=null)web.post(()->web.evaluateJavascript("window.ritmUpdateStatus&&window.ritmUpdateStatus("+JSONObject.quote(message)+")",null));}
 private static String hex(byte[] b){StringBuilder out=new StringBuilder();for(byte x:b)out.append(String.format(java.util.Locale.ROOT,"%02x",x&255));return out.toString();}
 private android.content.pm.Signature[] signatures(android.content.pm.PackageInfo p){if(Build.VERSION.SDK_INT>=28)return p.signingInfo==null?null:p.signingInfo.getApkContentsSigners();return p.signatures;}
 private void downloadUpdate(String location,String sha,int code){java.io.File tmp=null;verifiedUpdate=false;try{
  if(location==null||sha==null||!sha.matches("[0-9a-fA-F]{64}")||code<1)throw new Exception("Неверные данные обновления.");java.net.URL url=new java.net.URL(location);if(!"https".equalsIgnoreCase(url.getProtocol()))throw new Exception("Для обновлений требуется HTTPS.");
  boolean github=UpdateRedirects.githubAsset(url);java.net.HttpURLConnection connection=null;int redirects=0;
  while(true){connection=(java.net.HttpURLConnection)url.openConnection();connection.setInstanceFollowRedirects(false);connection.setConnectTimeout(15000);connection.setReadTimeout(30000);int status=connection.getResponseCode();if(status==200)break;if(github&&(status==301||status==302||status==303||status==307||status==308)){String locationHeader=connection.getHeaderField("Location");connection.disconnect();url=UpdateRedirects.next(url,locationHeader,redirects++);continue;}connection.disconnect();throw new Exception("Не удалось скачать APK (HTTP "+status+").");}
  long declared=connection.getContentLengthLong();if(declared>104857600L)throw new Exception("APK слишком большой.");java.io.File dir=new java.io.File(getCacheDir(),"updates");if(!dir.exists()&&!dir.mkdirs())throw new Exception("Нет места для файла.");tmp=new java.io.File(dir,"download.apk");java.security.MessageDigest hash=java.security.MessageDigest.getInstance("SHA-256");long size=0;updateStatus("Скачивание обновления…");try(java.io.InputStream in=connection.getInputStream();java.io.OutputStream out=new java.io.FileOutputStream(tmp)){byte[] buf=new byte[65536];int n;while((n=in.read(buf))!=-1){size+=n;if(size>104857600L)throw new Exception("APK слишком большой.");hash.update(buf,0,n);out.write(buf,0,n);}}finally{connection.disconnect();}
  if(!hex(hash.digest()).equalsIgnoreCase(sha))throw new Exception("Контрольная сумма APK не совпадает.");int flags=Build.VERSION.SDK_INT>=28?android.content.pm.PackageManager.GET_SIGNING_CERTIFICATES:android.content.pm.PackageManager.GET_SIGNATURES;android.content.pm.PackageInfo update=getPackageManager().getPackageArchiveInfo(tmp.getAbsolutePath(),flags),installed=getPackageManager().getPackageInfo(getPackageName(),flags);if(update==null||!getPackageName().equals(update.packageName))throw new Exception("Несовместимый пакет APK.");long next=Build.VERSION.SDK_INT>=28?update.getLongVersionCode():update.versionCode,now=Build.VERSION.SDK_INT>=28?installed.getLongVersionCode():installed.versionCode;if(next!=code||next<=now)throw new Exception("Версия APK не новее установленной.");android.content.pm.Signature[] a=signatures(update),b=signatures(installed);if(a==null||b==null||a.length!=1||b.length!=1||!a[0].equals(b[0]))throw new Exception("Сертификат APK не совпадает с установленным.");java.io.File target=new java.io.File(dir,"update.apk");if(target.exists()&&!target.delete())throw new Exception("Не удалось заменить файл.");if(!tmp.renameTo(target))throw new Exception("Не удалось сохранить APK.");verifiedUpdate=true;updateStatus("APK проверен. Android запросит подтверждение установки.");runOnUiThread(()->{if(Build.VERSION.SDK_INT>=26&&!getPackageManager().canRequestPackageInstalls()){try{startActivityForResult(new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,Uri.parse("package:"+getPackageName())),95);}catch(Exception e){updateStatus("Разреши установку обновлений для Ritm в настройках Android.");}}else openUpdateInstaller();});
 }catch(Exception e){if(tmp!=null)tmp.delete();updateStatus(e.getMessage()==null?"Ошибка проверки APK.":e.getMessage());}}
 private void openUpdateInstaller(){if(!verifiedUpdate)return;try{Uri uri=Uri.parse("content://"+getPackageName()+".updates/update.apk");Intent intent=new Intent(Intent.ACTION_VIEW).setDataAndType(uri,"application/vnd.android.package-archive").addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);startActivity(intent);}catch(Exception e){updateStatus("Не удалось открыть системный установщик Android.");}}
 final class Bridge {
  @JavascriptInterface public void refreshTextInput(){refreshTextInputConnection();}
  @JavascriptInterface public void setThemeBars(String hex,boolean light){
   if(hex==null||!hex.matches("#[0-9a-fA-F]{6}"))return;
   runOnUiThread(()->{
    int flags=getWindow().getDecorView().getSystemUiVisibility();
    int mask=android.view.View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR|android.view.View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
    flags=light?(flags|mask):(flags&~mask);
    getWindow().getDecorView().setSystemUiVisibility(flags);
   });
  }
  @JavascriptInterface public String getVersionName(){try{return getPackageManager().getPackageInfo(getPackageName(),0).versionName;}catch(Exception e){return "";}}
  @JavascriptInterface public void openExternal(String url){try{Uri uri=Uri.parse(url);String scheme=uri.getScheme();if(!"https".equalsIgnoreCase(scheme)&&!"http".equalsIgnoreCase(scheme))return;runOnUiThread(()->{try{startActivity(new Intent(Intent.ACTION_VIEW,uri));}catch(Exception ignored){}});}catch(Exception ignored){}}
  @JavascriptInterface public int getVersionCode(){try{return getPackageManager().getPackageInfo(getPackageName(),0).versionCode;}catch(Exception e){return 0;}}
  @JavascriptInterface public void setUpdateDigest(String url,String sha){updateInstaller.setExpectedDigest(url,sha);}
  @JavascriptInterface public void downloadAndInstall(String url,String versionName){runOnUiThread(()->updateInstaller.begin(url,versionName));}
  @JavascriptInterface public void installUpdate(String url,String sha,int code){if(!updating.compareAndSet(false,true)){updateStatus("Обновление уже загружается.");return;}new Thread(()->{try{downloadUpdate(url,sha,code);}finally{updating.set(false);}}).start();}
  @JavascriptInterface public void syncPlan(String raw){if(raw==null||raw.length()>2500000)return;try{JSONObject p=new JSONObject(raw);if(p.optJSONArray("lessons")==null||p.optJSONObject("bells")==null||p.optJSONObject("noticeSettings")==null)return;Alarms.prefs(MainActivity.this).edit().putString(Alarms.PLAN,p.toString()).commit();Alarms.schedule(MainActivity.this);}catch(Exception ignored){}}
  @JavascriptInterface public String getStatus(){try{return new JSONObject().put("allowed",Alarms.allowed(MainActivity.this)).put("exact",Alarms.exact(MainActivity.this)).toString();}catch(Exception e){return "{}";}}
  @JavascriptInterface public void requestNotificationPermission(){runOnUiThread(()->{if(Build.VERSION.SDK_INT>=33&&checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)!=PackageManager.PERMISSION_GRANTED)requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS},93);else if(!Alarms.allowed(MainActivity.this)){Intent i=new Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE,getPackageName());try{startActivity(i);}catch(Exception ignored){}}else notifyWebStatus();});}
  @JavascriptInterface public void requestExactAlarms(){runOnUiThread(()->{if(Build.VERSION.SDK_INT>=31&&!Alarms.exact(MainActivity.this)){try{Intent i=new Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,Uri.parse("package:"+getPackageName()));startActivityForResult(i,92);}catch(Exception ignored){}}else notifyWebStatus();});}
  @JavascriptInterface public void exportBackup(String raw){if(raw==null||raw.length()>12000000)return;runOnUiThread(()->{pendingExport=raw;try{Intent i=new Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("application/json").putExtra(Intent.EXTRA_TITLE,"ritm-backup.json");startActivityForResult(i,94);}catch(Exception ignored){pendingExport=null;}});}
  @JavascriptInterface public void testNotification(boolean sound,boolean vibration){runOnUiThread(()->Alarms.show(MainActivity.this,"ritm-test","Ritm · проверка","Проверь звук и вибрацию уведомления.",sound,vibration));}
 }
}
