package cn.fitcalendar.training;

import android.content.*;
import android.net.Uri;
import android.util.Base64;
import android.webkit.WebView;
import org.json.JSONObject;
import java.io.*;
import java.util.concurrent.*;

// Android DownloadManager cannot read renderer-local blob: URLs.
final class VideoExport {
    private final TrainingActivity owner;
    private final WebView page;
    private final ExecutorService writer = Executors.newSingleThreadExecutor();
    private volatile boolean closed;
    private boolean busy;
    private OutputStream out;
    private long bytes;
    private int waits;

    VideoExport(TrainingActivity owner, WebView page) {
        this.owner = owner;
        this.page = page;
        page.setDownloadListener((url, agent, disposition, mime, size) -> {
            if (busy || !url.startsWith("blob:" + TrainingActivity.HOME + "/")) return;
            busy = true;
            bytes = waits = 0;
            page.evaluateJavascript("void trainingExport.prepare(" + JSONObject.quote(url) + ")", null);
            String ext = switch (mime == null ? "" : mime.split(";")[0]) {
                case "video/mp4", "video/x-m4v" -> "mp4";
                case "video/quicktime" -> "mov";
                default -> "webm";
            };
            Intent save = new Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                .setType(ext.equals("mov") ? "video/quicktime" : "video/" + ext)
                .putExtra(Intent.EXTRA_TITLE, "训练录像-" + System.currentTimeMillis() + "." + ext);
            try { owner.startActivityForResult(save, TrainingActivity.SAVE); }
            catch (ActivityNotFoundException e) { finish("未找到系统文件选择器"); }
        });
    }

    void destination(Uri uri) {
        if (!busy || closed) return;
        if (uri == null || !"content".equals(uri.getScheme())) { finish(null); return; }
        writer.execute(() -> {
            try {
                out = owner.getContentResolver().openOutputStream(uri, "wt");
                if (out == null) throw new IOException();
                page.post(this::next);
            } catch (IOException | RuntimeException e) { end(false); }
        });
    }

    private void next() {
        if (closed || !busy) return;
        page.evaluateJavascript("trainingExport.pull()", value -> {
            if (closed) return;
            if ("null".equals(value) && ++waits < 750) { page.postDelayed(this::next, 40); return; }
            waits = 0;
            writer.execute(() -> {
                if ("\"done\"".equals(value)) { end(bytes > 0); return; }
                try {
                    if (value == null || value.length() < 4 || value.length() > 131074 ||
                            !value.startsWith("\"") || "\"error\"".equals(value)) throw new IOException();
                    byte[] data = Base64.decode(value.substring(1, value.length()-1), Base64.NO_WRAP);
                    out.write(data);
                    bytes += data.length;
                    page.post(this::next);
                } catch (IOException | RuntimeException e) { end(false); }
            });
        });
    }
    private void end(boolean ok) {
        try { if (out != null) out.close(); } catch (IOException e) { ok = false; }
        out = null;
        String result = ok ? "录像已导出" : "导出失败，原录像仍在训练记录中";
        page.post(() -> finish(result));
    }
    private void finish(String message) {
        if (closed) return;
        busy = false;
        page.evaluateJavascript("trainingExport.clear()", null);
        if (message != null) owner.message(message);
    }
    void close() {
        closed = true;
        writer.execute(() -> { try { if (out != null) out.close(); } catch (IOException ignored) {} });
        writer.shutdown();
    }
}
