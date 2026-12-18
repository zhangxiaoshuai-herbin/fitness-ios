package cn.fitcalendar.training;

import android.graphics.Bitmap;
import android.os.Handler;
import android.os.Looper;
import android.webkit.WebView;

import androidx.webkit.JavaScriptReplyProxy;
import androidx.webkit.WebMessageCompat;
import androidx.webkit.WebViewCompat;
import androidx.webkit.WebViewFeature;

import com.google.mediapipe.framework.image.BitmapImageBuilder;
import com.google.mediapipe.framework.image.MPImage;
import com.google.mediapipe.tasks.components.containers.NormalizedLandmark;
import com.google.mediapipe.tasks.core.BaseOptions;
import com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarker;

import org.json.JSONArray;
import org.json.JSONException;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

// One frame at a time, in memory. The page cannot supply paths, URLs or model options.
final class PoseProcessor {
    private final TrainingActivity activity;
    private final Handler ui = new Handler(Looper.getMainLooper());
    private final ExecutorService executor = Executors.newSingleThreadExecutor();
    private boolean active, busy, closed;
    private int generation;
    private PoseLandmarker detector;
    private Bitmap buffer;

    PoseProcessor(TrainingActivity owner, WebView page) {
        activity = owner;
        if (!WebViewFeature.isFeatureSupported(WebViewFeature.WEB_MESSAGE_LISTENER)
                || !WebViewFeature.isFeatureSupported(WebViewFeature.WEB_MESSAGE_ARRAY_BUFFER)) return;
        WebViewCompat.addWebMessageListener(page, "TrainingPose",
            Collections.singleton(TrainingActivity.HOME), (view, message, origin, mainFrame, reply) -> {
                if (!mainFrame || !TrainingActivity.trusted(origin) || closed) return;
                if (message.getType() == WebMessageCompat.TYPE_STRING) {
                    if ("release".equals(message.getData())) release();
                    return;
                }
                if (message.getType() != WebMessageCompat.TYPE_ARRAY_BUFFER) return;
                submit(message.getArrayBuffer(), reply);
            });
    }

    static boolean valid(int width, int height, int bytes) {
        return width >= 1 && width <= 720 && height >= 1 && height <= 720
            && bytes == 12 + width * height * 4;
    }

    private void submit(byte[] bytes, JavaScriptReplyProxy reply) {
        if (bytes == null || bytes.length < 12) return;
        ByteBuffer input = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN);
        int id = input.getInt(), width = input.getInt(), height = input.getInt();
        if (id <= 0 || !valid(width, height, bytes.length) || !active || busy) {
            reply.postMessage("[" + id + ",null]");
            return;
        }
        int epoch = generation;
        busy = true;
        executor.execute(() -> {
            String result;
            try {
                result = detect(width, height, input.slice());
            } catch (RuntimeException | LinkageError | JSONException e) {
                android.util.Log.w("TrainingPose", "Using local fallback: " + e.getClass().getSimpleName());
                disposeModel();
                result = "null";
            } finally {
                Arrays.fill(bytes, (byte)0);
            }
            String answer = "[" + id + "," + result + "]";
            ui.post(() -> {
                busy = false;
                if (!closed && active && generation == epoch) reply.postMessage(answer);
            });
        });
    }

    private String detect(int width, int height, ByteBuffer pixels) throws JSONException {
        if (detector == null) {
            BaseOptions base = BaseOptions.builder().setModelAssetPath("pose/pose_landmarker_lite.task").build();
            PoseLandmarker.PoseLandmarkerOptions options = PoseLandmarker.PoseLandmarkerOptions.builder()
                .setBaseOptions(base).setNumPoses(5).setMinPoseDetectionConfidence(0.5f)
                .setMinPosePresenceConfidence(0.45f).build();
            detector = PoseLandmarker.createFromOptions(activity.getApplicationContext(), options);
        }
        if (buffer == null || buffer.getWidth() != width || buffer.getHeight() != height) {
            if (buffer != null) buffer.recycle();
            buffer = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888);
        }
        buffer.copyPixelsFromBuffer(pixels);
        MPImage image = new BitmapImageBuilder(buffer).build();
        try {
            JSONArray people = new JSONArray();
            for (List<NormalizedLandmark> pose : detector.detect(image).landmarks()) {
                if (pose.size() != 33) throw new IllegalStateException();
                JSONArray joints = new JSONArray();
                // Send only shoulder-to-foot points. Face landmarks never leave the detector.
                for (int i=11; i<33; i++) {
                    NormalizedLandmark p = pose.get(i);
                    joints.put(p.x()).put(p.y()).put(p.visibility().orElse(0f)).put(p.presence().orElse(1f));
                }
                people.put(joints);
            }
            return people.toString();
        } finally {
            image.close();
            if (buffer.isRecycled()) buffer = null;
            else buffer.eraseColor(0);
        }
    }

    void resume() { active = true; }
    void stop() { active = false; release(); }
    void close() { closed = true; stop(); executor.shutdown(); }
    private void release() {
        generation++;
        executor.execute(this::disposeModel);
    }
    private void disposeModel() {
        if (detector != null) { detector.close(); detector = null; }
        if (buffer != null) { buffer.recycle(); buffer = null; }
    }
}
