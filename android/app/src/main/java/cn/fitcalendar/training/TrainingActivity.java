package cn.fitcalendar.training;

import android.Manifest;
import android.app.Activity;
import android.content.*;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.*;
import android.view.*;
import android.webkit.*;
import android.widget.FrameLayout;
import android.widget.Toast;
import java.io.*;
import java.util.*;
import java.util.regex.Pattern;

public final class TrainingActivity extends Activity {
    static final String HOME = "https://fitness-calendar-training.zhw445611.chatgpt.site";
    static final int LENS = 11, PICK = 12, SAVE = 13;
    private static final Pattern PAIR = Pattern.compile(
        "pair/[a-f0-9-]{36}/[a-f0-9-]{36}(/(airsquat|squat|bench|legpress|pulldown|pushup))?");
    private WebView page;
    WebView trainingPage() { return page; }
    private PermissionRequest pending;
    private ValueCallback<Uri[]> picker;
    private String media;
    private VideoExport export;
    private HeadsetCoach coach;
    private boolean foreground;

    static boolean trusted(Uri uri) {
        return uri != null && "https".equals(uri.getScheme())
            && Uri.parse(HOME).getEncodedAuthority().equals(uri.getEncodedAuthority());
    }

    static String startUrl(Uri uri) {
        if (trusted(uri) && "/".equals(uri.getEncodedPath()) && uri.getEncodedFragment() != null
                && PAIR.matcher(uri.getEncodedFragment()).matches()) return HOME + "/#" + uri.getEncodedFragment();
        return HOME + "/";
    }

    @Override public void onCreate(Bundle saved) {
        super.onCreate(saved);
        FrameLayout frame = new FrameLayout(this);
        frame.setBackgroundColor(0xff111310);
        if (Build.VERSION.SDK_INT >= 30) {
            getWindow().setDecorFitsSystemWindows(false);
            frame.setOnApplyWindowInsetsListener((v, i) -> {
                android.graphics.Insets safe = i.getInsets(WindowInsets.Type.systemBars()
                    | WindowInsets.Type.displayCutout() | WindowInsets.Type.ime());
                v.setPadding(safe.left, safe.top, safe.right, safe.bottom);
                return WindowInsets.CONSUMED;
            });
        }
        page = new WebView(this);
        page.setBackgroundColor(0xff111310);
        frame.addView(page);
        setContentView(frame);
        WebSettings settings = page.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        settings.setMediaPlaybackRequiresUserGesture(false);
        settings.setAllowFileAccess(false);
        settings.setAllowContentAccess(false);
        settings.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
        CookieManager.getInstance().setAcceptThirdPartyCookies(page, false);
        export = new VideoExport(this, page);
        coach = new HeadsetCoach(this);
        page.setWebViewClient(new WebViewClient() {
            @Override public void onPageStarted(WebView view,String url,android.graphics.Bitmap icon) {
                coach.release();
            }
            @Override public void onPageFinished(WebView view,String url) {
                if (url!=null && trusted(Uri.parse(url)) && !isDestroyed()) coach.connect(view);
            }
            @Override public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest request) {
                return resource(request.getUrl(), request.getMethod(), request.isForMainFrame());
            }
            @Override public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest r) {
                Uri u = r.getUrl();
                if (trusted(u) && "/".equals(u.getEncodedPath())) return false;
                if (r.hasGesture() && r.isForMainFrame() && "https".equals(u.getScheme()) && !trusted(u)) {
                    try { startActivity(new Intent(Intent.ACTION_VIEW, u).addCategory(Intent.CATEGORY_BROWSABLE)); }
                    catch (ActivityNotFoundException e) { message("请先安装浏览器"); }
                }
                return true;
            }
        });
        page.setWebChromeClient(new WebChromeClient() {
            @Override public void onPermissionRequest(PermissionRequest r) {
                if (!foreground || !trusted(r.getOrigin()) || pending != null ||
                        !Arrays.equals(r.getResources(), new String[]{PermissionRequest.RESOURCE_VIDEO_CAPTURE})) {
                    r.deny();
                    return;
                }
                if (checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED)
                    r.grant(new String[]{PermissionRequest.RESOURCE_VIDEO_CAPTURE});
                else {
                    pending = r;
                    requestPermissions(new String[]{Manifest.permission.CAMERA}, LENS);
                }
            }
            @Override public void onPermissionRequestCanceled(PermissionRequest r) {
                if (r == pending) pending = null;
            }
            @Override public boolean onShowFileChooser(WebView v, ValueCallback<Uri[]> reply, FileChooserParams params) {
                if (!foreground || picker != null || !trusted(Uri.parse(v.getUrl()))) return false;
                picker = reply;
                media = String.join(",", params.getAcceptTypes()).contains("video/") ? "video/" : "image/";
                Intent i = new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                    .setType(media + "*");
                try { startActivityForResult(i, PICK); }
                catch (ActivityNotFoundException e) { finishPick(null); message("未找到系统文件选择器"); }
                return true;
            }
        });
        if (Build.VERSION.SDK_INT >= 33) {
            getOnBackInvokedDispatcher().registerOnBackInvokedCallback(
                android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT, this::navigateBack);
        }
        page.loadUrl(startUrl(getIntent().getData()));
    }

    // No remote HTML, scripts, frames or model fallback. Only the two JSON APIs can reach the network.
    WebResourceResponse resource(Uri u, String method, boolean top) {
        String path = u.getEncodedPath();
        if (trusted(u) && path != null && !top && path.matches("/api/(community|station)/.*")) return null;
        if (trusted(u) && path != null && "GET".equals(method)) {
            if (path.equals("/")) path = "/index.html";
            if ((!top || path.equals("/index.html")) && path.matches("/(pose/)?[a-zA-Z0-9_-]+\\.[a-z]+")) {
                String mime = switch (path.substring(path.lastIndexOf('.') + 1)) {
                    case "html" -> "text/html";
                    case "js", "mjs" -> "text/javascript";
                    case "wasm" -> "application/wasm";
                    case "task" -> "application/octet-stream";
                    case "webp" -> "image/webp";
                    case "css" -> "text/css";
                    case "txt" -> "text/plain";
                    default -> null;
                };
                if (mime != null) try {
                    HashMap<String,String> headers = new HashMap<>();
                    headers.put("X-Content-Type-Options", "nosniff");
                    headers.put("Content-Security-Policy", "default-src 'self'; script-src 'self' 'wasm-unsafe-eval'; "
                        + "style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; media-src 'self' blob:; "
                        + "connect-src 'self' blob:; worker-src 'self' blob:; frame-src 'none'; object-src 'none'; base-uri 'none'");
                    return new WebResourceResponse(mime, mime.startsWith("text/") ? "UTF-8" : null,
                        200, "OK", headers, getAssets().open(path.substring(1)));
                } catch (IOException ignored) { }
            }
        }
        return new WebResourceResponse("text/plain", "UTF-8", 404, "Not Found", Collections.emptyMap(),
            new ByteArrayInputStream(new byte[0]));
    }

    private void finishPick(Uri uri) {
        ValueCallback<Uri[]> reply = picker;
        picker = null;
        if (reply == null) return;
        if (uri != null && "content".equals(uri.getScheme())) {
            try {
                String mime = getContentResolver().getType(uri);
                if (mime != null && mime.startsWith(media)) { reply.onReceiveValue(new Uri[]{uri}); return; }
            } catch (SecurityException ignored) { }
        }
        reply.onReceiveValue(null);
    }
    @Override protected void onActivityResult(int code, int status, Intent data) {
        super.onActivityResult(code, status, data);
        Uri uri = status == RESULT_OK && data != null ? data.getData() : null;
        if (code == PICK) finishPick(uri);
        if (code == SAVE) export.destination(uri);
    }
    @Override public void onRequestPermissionsResult(int code, String[] names, int[] grants) {
        super.onRequestPermissionsResult(code, names, grants);
        if (code != LENS || pending == null) return;
        PermissionRequest request = pending;
        pending = null;
        if (grants.length == 1 && grants[0] == PackageManager.PERMISSION_GRANTED && !isFinishing() && !isDestroyed())
            request.grant(new String[]{PermissionRequest.RESOURCE_VIDEO_CAPTURE});
        else request.deny();
    }
    void message(String text) { Toast.makeText(this, text, Toast.LENGTH_SHORT).show(); }
    @Override public void onBackPressed() { navigateBack(); }
    private void navigateBack() {
        page.evaluateJavascript("(()=>{const d=document.querySelector('dialog[open]');if(!d)return false;"
            + "if(d.dispatchEvent(new Event('cancel',{cancelable:true})))d.close();return true})()", result -> {
                if (!"true".equals(result)) {
                    if (page.canGoBack()) page.goBack(); else moveTaskToBack(true);
                }
            });
    }
    @Override protected void onResume() { super.onResume(); foreground = true; page.onResume(); }
    @Override protected void onPause() { foreground = false; coach.pause(); page.onPause(); super.onPause(); }
    @Override protected void onStop() {
        if (pending != null) { pending.deny(); pending = null; }
        super.onStop();
    }
    @Override protected void onDestroy() {
        finishPick(null);
        coach.release();
        export.close();
        ((ViewGroup)page.getParent()).removeView(page);
        page.destroy();
        super.onDestroy();
    }
}
