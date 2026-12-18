package cn.fitcalendar.training;

import android.app.Instrumentation;
import android.content.Intent;
import android.net.Uri;
import android.os.SystemClock;
import android.util.Base64;
import android.webkit.WebView;
import androidx.test.platform.app.InstrumentationRegistry;
import androidx.test.ext.junit.runners.AndroidJUnit4;
import java.io.*;
import java.util.concurrent.*;
import org.junit.Test;
import org.junit.runner.RunWith;
import static org.junit.Assert.*;

@RunWith(AndroidJUnit4.class)
public class OfflineTrainingTest {
    final Instrumentation test = InstrumentationRegistry.getInstrumentation();
    WebView page;
    String js(String command) throws Exception {
        CompletableFuture<String> answer = new CompletableFuture<>();
        test.runOnMainSync(() -> page.evaluateJavascript(command, answer::complete));
        return answer.get(12, TimeUnit.SECONDS);
    }
    void waitFor(String expression, int seconds) throws Exception {
        long end = SystemClock.elapsedRealtime() + seconds * 1000L;
        while (SystemClock.elapsedRealtime() < end) {
            if ("true".equals(js("Boolean(" + expression + ")"))) return;
            SystemClock.sleep(250);
        }
        fail(expression + " timed out " + js("document.body.innerText.slice(-550)+' '+window.testError"));
    }
    void tap(String selector) throws Exception {
        String el = "document.querySelector('" + selector + "')";
        waitFor(el + " && !" + el + ".disabled && !" + el + ".hidden", 40);
        js(el + ".click()");
    }

    @Test public void scopedOrigin() {
        String home = TrainingActivity.HOME;
        String code = "/#pair/12345678-1111-1111-1111-123456789abc/22345678-1111-1111-1111-123456789abc/airsquat";
        assertEquals(home + code, TrainingActivity.startUrl(Uri.parse(home + code)));
        assertEquals(home + "/", TrainingActivity.startUrl(Uri.parse(home + ".example.org" + code)));
        assertEquals(home + "/", TrainingActivity.startUrl(Uri.parse(home + code + "/other")));
        assertFalse(TrainingActivity.trusted(Uri.parse(home + "@example.org")));
    }
    @Test public void offlineReport() throws Exception {
        TrainingActivity activity = (TrainingActivity)test.startActivitySync(
            new Intent(test.getTargetContext(), TrainingActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
        test.runOnMainSync(() -> page = activity.trainingPage());
        waitFor("document.querySelector('#nav a, #nav button') && typeof FitnessWorkout !== 'undefined'", 30);
        assertEquals("true", js("isSecureContext && !!navigator.mediaDevices && !!window.indexedDB"));
        assertEquals("false", js("navigator.onLine"));
        js("FitnessWorkout.start('自由训练','徒手深蹲')");
        waitFor("document.querySelector('#workout-camera')", 10);
        try (InputStream in = test.getContext().getAssets().open("squat-observed.mp4")) {
            js("window.sample=''");
            byte[] block = new byte[24576];
            ByteArrayOutputStream all = new ByteArrayOutputStream();
            for (int n; (n = in.read(block)) != -1;) all.write(block,0,n);
            String data = Base64.encodeToString(all.toByteArray(), Base64.NO_WRAP);
            for (int i=0;i<data.length();i+=32000)
                js("void(window.sample+='" + data.substring(i,Math.min(i+32000, data.length())) + "')");
        }
        js("window.movie=new Blob([Uint8Array.from(atob(sample),c=>c.charCodeAt(0))],{type:'video/mp4'});"
            + "FitnessClips.save(movie,FitnessWorkout.id(),'徒手深蹲','mp4',true)"
            + ".then(()=>window.dispatchEvent(new Event('fitness-clip-ready'))).catch(e=>window.testError=e.message)");
        tap("#workout-video-only");
        String analyze = "Array.from(document.querySelectorAll('button')).find(e=>e.textContent.trim()==='分析动作')";
        waitFor(analyze,20);
        js(analyze+".click()");
        tap("#count-confirm");
        waitFor("document.querySelector('#count-apply')?.textContent==='采用 3 次'",100);
        assertEquals("0", js("JSON.parse(localStorage.getItem(storageKey)).logs[0].sets"));
        tap("#count-apply");
        String apply = "Array.from(document.querySelectorAll('button')).find(e=>e.textContent.trim()==='保存并计入训练')";
        waitFor(apply,10);
        js(apply+".click()");
        waitFor("document.querySelector('.motion-summary')",15);
        js("location.reload()");
        SystemClock.sleep(1600);
        waitFor("document.querySelector('.motion-summary')",20);
        assertEquals("3", js("JSON.parse(localStorage.getItem(storageKey)).logs[0].total"));
    }
}
