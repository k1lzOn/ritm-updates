package kz.ritm.app;

import android.app.Activity;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.content.pm.Signature;
import android.net.Uri;
import android.os.Build;
import android.provider.Settings;
import android.webkit.WebView;

import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.security.MessageDigest;
import java.util.concurrent.atomic.AtomicBoolean;

/** Downloads only the application's own public releases and asks Android to install them. */
final class UpdateInstaller {
    private static final long MAX_APK = 100L * 1024 * 1024;
    private static final String PENDING = "ritm_pending_update";
    private final Activity activity;
    private final WebView web;
    private final AtomicBoolean updating; // Shared with the existing legacy updater.
    private final AtomicBoolean ownsGuard = new AtomicBoolean(false);
    private final SharedPreferences pending;
    private volatile boolean destroyed;
    private volatile boolean resumed;
    private volatile boolean ready;
    private volatile boolean running;
    private volatile boolean failed;
    private volatile boolean downloading;
    private volatile int progress = -1;
    private volatile String expectedUrl;
    private volatile String expectedDigest;
    private volatile HttpURLConnection activeConnection;

    UpdateInstaller(Activity activity, WebView web, AtomicBoolean updating) {
        this.activity = activity;
        this.web = web;
        this.updating = updating;
        this.pending = activity.getSharedPreferences(PENDING, Activity.MODE_PRIVATE);
    }

    // Called on the WebView bridge thread before downloadAndInstall.
    void setExpectedDigest(String url, String digest) {
        if (url == null || digest == null || !digest.matches("(?i)[0-9a-f]{64}")) {
            expectedUrl = null;
            expectedDigest = null;
            return;
        }
        expectedUrl = url;
        expectedDigest = digest;
    }

    // Must be called on the UI thread. The caller may come from a JS bridge thread.
    void begin(String url, String version) {
        if (destroyed) return;
        if (updating.get()) {
            if (running) syncUi();
            else sendJs("window.ritmUpdateError&&window.ritmUpdateError()");
            return;
        }
        try {
            checkInitialUrl(url, version);
        } catch (Exception e) {
            fail();
            return;
        }
        if (!updating.compareAndSet(false, true)) {
            sendJs("window.ritmUpdateError&&window.ritmUpdateError()");
            return;
        }
        ownsGuard.set(true);
        String digest = url.equals(expectedUrl) ? expectedDigest : null;
        expectedUrl = null;
        expectedDigest = null;
        failed = false;
        progress = -1;
        running = true;
        sendProgress(-1);
        if (Build.VERSION.SDK_INT >= 26 && !activity.getPackageManager().canRequestPackageInstalls()) {
            // Keep the request across activity/process recreation while settings is open.
            boolean saved = pending.edit().putString("url", url).putString("version", version)
                    .putString("digest", digest).commit();
            if (!saved) { fail(); return; }
            try {
                Intent intent = new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                        Uri.parse("package:" + activity.getPackageName()));
                activity.startActivity(intent);
            } catch (Exception e) {
                clearPending();
                fail();
            }
            return;
        }
        startDownload(url, version, digest);
    }

    // Called by MainActivity.onResume, after returning from the permission settings.
    void onResume() {
        resumed = true;
        String url = pending.getString("url", null);
        if (url != null) {
            String version = pending.getString("version", null);
            String digest = pending.getString("digest", null);
            clearPending();
            if (Build.VERSION.SDK_INT >= 26 && !activity.getPackageManager().canRequestPackageInstalls()) {
                fail();
                return;
            }
            try {
                checkInitialUrl(url, version);
            } catch (Exception e) {
                fail();
                return;
            }
            // If this is a new Activity after recreation, reacquire the shared guard.
            if (!running) {
                if (!updating.compareAndSet(false, true)) {
                    sendJs("window.ritmUpdateError&&window.ritmUpdateError()");
                    return;
                }
                ownsGuard.set(true);
            }
            failed = false;
            running = true;
            startDownload(url, version, digest);
        } else if (ready) {
            openInstaller();
        }
    }

    void onPause() { resumed = false; }

    void onDestroy() {
        destroyed = true;
        resumed = false;
        HttpURLConnection c = activeConnection;
        if (c != null) c.disconnect();
        // A saved permission request remains available for the recreated activity.
        if (running && !downloading) releaseGuard();
    }

    // Call after the HTML finishes loading, so callbacks lost during a reload are restored.
    void syncUi() {
        if (destroyed) return;
        if (failed) sendJs("window.ritmUpdateError&&window.ritmUpdateError()");
        else if (running || pending.contains("url") || ready) sendProgress(progress);
    }

    private void clearPending() { pending.edit().clear().apply(); }

    private static void checkInitialUrl(String location, String version) throws Exception {
        if (location == null || location.length() > 2048 || version == null ||
                !version.matches("(?:0|[1-9][0-9]*)\\.(?:0|[1-9][0-9]*)\\.(?:0|[1-9][0-9]*)"))
            throw new Exception("invalid release");
        URL u = new URL(location);
        if (!UpdateRedirects.githubAsset(u)) throw new Exception("untrusted URL");
        String prefix = "/k1lzOn/ritm-updates/releases/download/";
        String rest = u.getPath().substring(prefix.length());
        String[] parts = rest.split("/", -1);
        if (parts.length != 2 || !(parts[0].equals(version) || parts[0].equalsIgnoreCase("v" + version)) ||
                !parts[1].equalsIgnoreCase("ritm.apk")) throw new Exception("wrong release asset");
    }

    private void startDownload(String location, String version, String digest) {
        downloading = true;
        new Thread(() -> download(location, version, digest), "ritm-update-download").start();
    }

    private void download(String location, String version, String expectedSha256) {
        File part = null;
        HttpURLConnection c = null;
        try {
            checkInitialUrl(location, version);
            if (expectedSha256 != null && !expectedSha256.matches("(?i)[0-9a-f]{64}"))
                throw new Exception("invalid digest");
            File dir = new File(activity.getCacheDir(), "updates");
            if (!dir.exists() && !dir.mkdirs()) throw new Exception("cannot create cache");
            File target = new File(dir, "update.apk");
            if (target.exists() && !target.delete()) throw new Exception("cannot remove old APK");
            File[] leftovers = dir.listFiles((parent, name) ->
                    name.equals("download.apk") || (name.startsWith("download-") && name.endsWith(".apk")));
            if (leftovers != null) for (File file : leftovers) file.delete();
            part = File.createTempFile("download-", ".apk", dir);

            URL url = new URL(location);
            int redirects = 0;
            while (true) {
                if (destroyed) throw new Exception("cancelled");
                c = (HttpURLConnection) url.openConnection();
                activeConnection = c;
                c.setInstanceFollowRedirects(false);
                c.setConnectTimeout(15000);
                c.setReadTimeout(30000);
                c.setRequestProperty("Accept", "application/octet-stream");
                int status = c.getResponseCode();
                if (status == HttpURLConnection.HTTP_OK) break;
                if (status == 301 || status == 302 || status == 303 || status == 307 || status == 308) {
                    String next = c.getHeaderField("Location");
                    c.disconnect();
                    activeConnection = null;
                    c = null;
                    url = UpdateRedirects.next(url, next, redirects++);
                    continue;
                }
                throw new Exception("HTTP " + status);
            }

            long declared = c.getContentLengthLong();
            if (declared == 0 || declared > MAX_APK) throw new Exception("bad length");
            MessageDigest sha = MessageDigest.getInstance("SHA-256");
            long count = 0;
            int last = -2;
            try (InputStream in = c.getInputStream(); FileOutputStream out = new FileOutputStream(part)) {
                byte[] buffer = new byte[65536];
                int n;
                while ((n = in.read(buffer)) != -1) {
                    if (destroyed) throw new Exception("cancelled");
                    count += n;
                    if (count > MAX_APK) throw new Exception("too large");
                    out.write(buffer, 0, n);
                    sha.update(buffer, 0, n);
                    int value = declared > 0 ? (int) Math.min(99, count * 100 / declared) : -1;
                    if (value != last) { last = value; sendProgress(value); }
                }
                out.flush();
                out.getFD().sync();
            }
            if (count == 0 || (declared > 0 && count != declared)) throw new Exception("truncated APK");
            if (expectedSha256 != null && !hex(sha.digest()).equalsIgnoreCase(expectedSha256))
                throw new Exception("checksum mismatch");
            verifyPackage(part, version);
            if (destroyed || !part.renameTo(target)) throw new Exception("cannot save APK");
            part = null;
            sendProgress(100);
            ready = true;
            activity.runOnUiThread(() -> { if (!destroyed && resumed && ready) openInstaller(); });
        } catch (Exception e) {
            if (!destroyed) fail();
        } finally {
            if (c != null) c.disconnect();
            activeConnection = null;
            if (part != null && part.exists()) part.delete();
            downloading = false;
            if (destroyed) releaseGuard();
        }
    }

    private void verifyPackage(File apk, String expectedVersion) throws Exception {
        PackageManager pm = activity.getPackageManager();
        int flags = Build.VERSION.SDK_INT >= 28 ? PackageManager.GET_SIGNING_CERTIFICATES : PackageManager.GET_SIGNATURES;
        PackageInfo archive = pm.getPackageArchiveInfo(apk.getAbsolutePath(), flags);
        PackageInfo current = pm.getPackageInfo(activity.getPackageName(), flags);
        if (archive == null || !activity.getPackageName().equals(archive.packageName) ||
                !expectedVersion.equals(archive.versionName)) throw new Exception("wrong package or version");
        long next = Build.VERSION.SDK_INT >= 28 ? archive.getLongVersionCode() : archive.versionCode;
        long now = Build.VERSION.SDK_INT >= 28 ? current.getLongVersionCode() : current.versionCode;
        if (next <= now) throw new Exception("not a newer version");
        Signature[] a = signatures(archive), b = signatures(current);
        if (a == null || b == null || a.length != 1 || b.length != 1 || !a[0].equals(b[0]))
            throw new Exception("signature mismatch");
    }

    private static Signature[] signatures(PackageInfo p) {
        if (Build.VERSION.SDK_INT >= 28) return p.signingInfo == null ? null : p.signingInfo.getApkContentsSigners();
        return p.signatures;
    }

    private void openInstaller() {
        if (destroyed || !resumed || !ready) return;
        try {
            if (Build.VERSION.SDK_INT >= 26 && !activity.getPackageManager().canRequestPackageInstalls())
                throw new Exception("permission revoked");
            File apk = new File(activity.getCacheDir(), "updates/update.apk");
            if (!apk.isFile() || apk.length() <= 0) throw new Exception("missing APK");
            Uri uri = Uri.parse("content://" + activity.getPackageName() + ".updates/update.apk");
            Intent intent = new Intent(Intent.ACTION_VIEW).setDataAndType(uri, "application/vnd.android.package-archive")
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_ACTIVITY_NEW_TASK);
            activity.startActivity(intent);
            ready = false;
            running = false;
            releaseGuard();
            sendJs("window.ritmUpdateReady&&window.ritmUpdateReady()");
        } catch (Exception e) {
            fail();
        }
    }

    private void sendProgress(int value) {
        progress = value;
        sendJs("window.ritmUpdateProgress&&window.ritmUpdateProgress(" + value + ")");
    }

    private void fail() {
        ready = false;
        running = false;
        failed = true;
        releaseGuard();
        sendJs("window.ritmUpdateError&&window.ritmUpdateError()");
    }

    private void releaseGuard() {
        if (ownsGuard.compareAndSet(true, false)) updating.set(false);
    }

    private void sendJs(String script) {
        if (!destroyed) web.post(() -> { if (!destroyed) web.evaluateJavascript(script, null); });
    }

    private static String hex(byte[] bytes) {
        StringBuilder out = new StringBuilder(bytes.length * 2);
        for (byte b : bytes) out.append(String.format(java.util.Locale.ROOT, "%02x", b & 255));
        return out.toString();
    }
}
