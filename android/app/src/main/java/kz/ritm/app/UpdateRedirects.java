package kz.ritm.app;
import java.net.URL;
import java.io.IOException;
/** Strict allowlist for GitHub release download redirects. No cookies or auth headers. */
final class UpdateRedirects {
 static boolean githubAsset(URL u){return safe(u)&&"github.com".equalsIgnoreCase(u.getHost())&&u.getPath().startsWith("/k1lzOn/ritm-updates/releases/download/")&&u.getQuery()==null&&u.getRef()==null;}
 static boolean safe(URL u){return "https".equalsIgnoreCase(u.getProtocol())&&u.getUserInfo()==null&&(u.getPort()==-1||u.getPort()==443);}
 static URL next(URL current,String location,int count)throws IOException{
  if(count>=5||location==null||location.length()>8192)throw new IOException("Слишком много перенаправлений загрузки.");
  URL next=new URL(current,location);String host=next.getHost().toLowerCase(java.util.Locale.ROOT);
  if(!safe(next)||next.getRef()!=null||!("release-assets.githubusercontent.com".equals(host)||"objects.githubusercontent.com".equals(host)||githubAsset(next)))throw new IOException("Недопустимое перенаправление загрузки.");
  return next;
 }
}
