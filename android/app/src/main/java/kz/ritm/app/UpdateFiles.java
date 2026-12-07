package kz.ritm.app;
import android.content.ContentProvider;
import android.content.ContentValues;
import android.database.Cursor;
import android.net.Uri;
import android.os.ParcelFileDescriptor;
import java.io.File;
import java.io.FileNotFoundException;
public class UpdateFiles extends ContentProvider {
 public boolean onCreate(){return true;}
 public String getType(Uri uri){return "application/vnd.android.package-archive";}
 public ParcelFileDescriptor openFile(Uri uri,String mode)throws FileNotFoundException{if(!"r".equals(mode)||!"/update.apk".equals(uri.getPath()))throw new FileNotFoundException();return ParcelFileDescriptor.open(new File(getContext().getCacheDir(),"updates/update.apk"),ParcelFileDescriptor.MODE_READ_ONLY);}
 public Cursor query(Uri u,String[] p,String s,String[] a,String o){if(!"/update.apk".equals(u.getPath()))return null;String[] columns=p==null?new String[]{android.provider.OpenableColumns.DISPLAY_NAME,android.provider.OpenableColumns.SIZE}:p;android.database.MatrixCursor c=new android.database.MatrixCursor(columns);Object[] values=new Object[columns.length];File f=new File(getContext().getCacheDir(),"updates/update.apk");for(int i=0;i<columns.length;i++){if(android.provider.OpenableColumns.DISPLAY_NAME.equals(columns[i]))values[i]="ritm-update.apk";else if(android.provider.OpenableColumns.SIZE.equals(columns[i]))values[i]=f.length();}c.addRow(values);return c;}
 public Uri insert(Uri u,ContentValues v){throw new UnsupportedOperationException();}
 public int delete(Uri u,String s,String[] a){throw new UnsupportedOperationException();}
 public int update(Uri u,ContentValues v,String s,String[] a){throw new UnsupportedOperationException();}
}
