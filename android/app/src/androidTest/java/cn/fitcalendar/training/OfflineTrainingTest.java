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
        if (expression.contains("#camera-record") || expression.contains("rackState()")) {
            android.util.Log.e("TestRunner","Framing before timeout "+js("window.cameraSteps"));
        }
        fail(expression + " timed out " + js("window.rackState?.() || document.querySelector('.clip-count')?.innerText || document.body.innerText.slice(-550)+' '+window.testError"));
    }
    void tap(String selector) throws Exception {
        String el = "document.querySelector('" + selector + "')";
        waitFor(el + " && !" + el + ".disabled && !" + el + ".hidden", 40);
        js(el + ".click()");
    }

    // A fresh emulator can still be configuring Pixel Launcher after boot.
    // Wait only on that specific system dialog, never on an app error.
    void waitForLauncher() {
        android.view.accessibility.AccessibilityNodeInfo root = test.getUiAutomation().getRootInActiveWindow();
        if (root == null || !"android".contentEquals(String.valueOf(root.getPackageName()))) return;
        boolean launcher = root.findAccessibilityNodeInfosByText("Pixel Launcher").stream()
            .anyMatch(n -> "Pixel Launcher isn't responding".equals(String.valueOf(n.getText()).replace('’', (char)39)));
        if (!launcher) return;
        for (android.view.accessibility.AccessibilityNodeInfo n : root.findAccessibilityNodeInfosByText("Wait")) {
            if (!"Wait".contentEquals(String.valueOf(n.getText()))) continue;
            for (; n != null; n=n.getParent()) if (n.isClickable()) {
                n.performAction(android.view.accessibility.AccessibilityNodeInfo.ACTION_CLICK);
                android.util.Log.i("TestRunner","Waiting for emulator home screen");
                return;
            }
        }
    }

    void screenshot(String name) throws IOException {
        SystemClock.sleep(400);
        // WebView.evaluateJavascript can succeed behind another app's system dialog.
        // Only count a screenshot as evidence when our window has focus.
        long deadline = SystemClock.elapsedRealtime() + 12000L;
        boolean[] focused = {false};
        do {
            test.runOnMainSync(() -> focused[0] = page.isShown() && page.hasWindowFocus());
            if (focused[0]) break;
            waitForLauncher();
            SystemClock.sleep(250);
        } while (SystemClock.elapsedRealtime() < deadline);
        assertTrue("Application obscured while capturing " + name, focused[0]);
        android.graphics.Bitmap screen = test.getUiAutomation().takeScreenshot();
        assertNotNull(screen);
        try (OutputStream file = test.getTargetContext().openFileOutput(name + ".png", 0)) {
            assertTrue(screen.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, file));
        } finally { screen.recycle(); }
    }

    // Approximate opening positions from the original emulator runs, in ms.
    static int recordingStart(String file) {
        switch (file) {
            case "squat-recorded": return 66;
            case "squat-session": return 107;
            case "squat-opening": return 30;
            case "squat-unfinished": case "squat-one-top": return 110;
            case "squat-terminal": case "squat-held": return 120;
            case "squat-sparse": return 115;
            case "squat-thigh": return 85;
            case "squat-turn": return 119;
            case "squat-first-rise": return 110;
            case "squat-regular": return 107;
            default: return 0;
        }
    }

    void loadMovie(String name) throws Exception {
        String ext=recordingStart(name)>0?"webm":"mp4";
        try (InputStream in = test.getContext().getAssets().open(name + "."+ext)) {
            js("window.sample=''");
            byte[] block = new byte[24576];
            ByteArrayOutputStream all = new ByteArrayOutputStream();
            for (int n; (n = in.read(block)) != -1;) all.write(block,0,n);
            String data = Base64.encodeToString(all.toByteArray(), Base64.NO_WRAP);
            for (int i=0;i<data.length();i+=32000)
                js("void(window.sample+='" + data.substring(i,Math.min(i+32000, data.length())) + "')");
        }
        js("window.movie=new Blob([Uint8Array.from(atob(sample),c=>c.charCodeAt(0))],{type:'video/"+ext+"'})");
    }

    void awaitCueFrame(String tag) throws Exception {
        String state="((v,s)=>[v.currentTime,v.duration,v.readyState,v.seeking,v.paused,v.controls,s?.value,"
            + "document.querySelector('.count-note').innerText])(document.querySelector('dialog video'),"
            + "document.querySelector('.cue-transport input'))";
        try {
            waitFor("((v,s)=>s && !v.controls && v.paused && !v.seeking && v.readyState>=2 "
                + "&& v.currentTime>0 && Math.abs(v.currentTime-Number(s.value)/1000)<.031 "
                + "&& document.querySelector('.count-note').innerText.startsWith('已停在第 '))"
                + "(document.querySelector('dialog video'),document.querySelector('.cue-transport input'))", 8);
            // Only these coloured gym fixtures are checked. A gray WebView
            // poster or an empty canvas must not pass as a decoded frame.
            assertEquals("Decoded frame missing: "+tag,"true",js("(()=>{const c=document.createElement('canvas');"
                +"c.width=48;c.height=27;const ctx=c.getContext('2d');"
                +"ctx.drawImage(document.querySelector('dialog video'),0,0,48,27);"
                +"const rgb=ctx.getImageData(0,0,48,27).data;let color=0;"
                +"for(let i=0;i<rgb.length;i+=4)if(Math.abs(rgb[i]-rgb[i+2])>12)color++;return color>40})()"));
        } finally {
            android.util.Log.i("TestRunner","focus "+tag+" "+js(state));
        }
    }

    void extraReview(String file, String movement, String tag) throws Exception {
        extraReview(file, movement, tag, false);
    }

    void extraReview(String file, String movement, String tag, boolean keepOpen) throws Exception {
        js("FitnessWorkout.start('自由训练','" + movement + "')");
        waitFor("document.querySelector('#workout-camera')", 12);
        loadMovie(file);
        if("firstRise".equals(tag))inspectRiseDecoder();
        boolean timing="turn".equals(tag) || "held".equals(tag) || "sparse".equals(tag) || "regular".equals(tag);
        if(timing){
            js("window.repeated=0;window.samples=0;window.rechecks=0;window.stopInfo=[];window.originalWorker=window.Worker;"
                +"window.Worker=class extends originalWorker{constructor(path,...args){super(path,...args);"
                +"if(String(path).includes('review-worker'))this.addEventListener('message',({data})=>{"
                +"if(data.held)repeated++;if(data.ok)samples++;if(data.verifiedResume)rechecks++;if(data.stop || data.reason || data.retry)stopInfo.push([samples,data.reason,data.detected])})}}");
        }
        if ("terminal".equals(tag) || "oneTop".equals(tag)) {
            js("window.tailTrace=[];const originalReader=window.trainingSequence;"
                +"window.trainingSequence=(...args)=>{let read=originalReader(...args);"
                +"tailTrace.push([args[2],args[4].type,args[5],!!read?.terminal]);if(!read?.terminal)return read;"
                +"const wrap=async t=>{let f=await read(t);if(t>args[2]-.3)tailTrace.push([t,args[0].duration,!!f]);return f};"
                +"wrap.stamp=read.stamp;wrap.terminal=async t=>{let f=await read.terminal(t);tailTrace.push([t,f?.time]);return f};return wrap}");
        }
        int start=recordingStart(file);
        boolean moved="displacedOpening".equals(tag);
        String x=moved?".17":".52";
        String box="thigh".equals(tag)?"x:.512,y:.202,width:.156,height:.353":"x:"+x+",y:.3,width:.18,height:.3";
        String params=start>0
            ? "'webm',false,{owner:FitnessWorkout.id(),subjectHintMs:"+start+",subjectHint:{"+box+"}}"
            : "'mp4',true";
        js("FitnessClips.save(movie,FitnessWorkout.id(),'" + movement + "',"+params+")"
            + ".then(()=>window.dispatchEvent(new Event('fitness-clip-ready'))).catch(e=>window.testError=e.message)");
        tap("#workout-video-only");
        String analyze = "Array.from(document.querySelectorAll('#workout-clip button')).find(e=>e.textContent.trim()==='分析动作')";
        waitFor(analyze,20);
        js("if(!document.querySelector('dialog[open]')) "+analyze+".click()");
        waitFor("document.querySelector('#count-confirm')",45);
        if (moved) {
            // Same video and real detector as recordedReplay, but the earlier
            // camera selection was in another lane. A single body cannot win.
            assertEquals("1",js("document.querySelectorAll('[data-person]').length"));
            assertEquals("true",js("document.querySelector('#count-confirm').disabled && "
                +"!document.querySelector('[data-person][aria-pressed=true]') && "
                +"document.querySelector('.count-note').innerText.includes('请点自己的编号')"));
            js("document.querySelector('#count-confirm').click()");
            assertEquals("\"pick\"",js("document.querySelector('.clip-count').dataset.state"));
            tap("[data-person]");
            assertEquals("true",js("!document.querySelector('#count-confirm').disabled && "
                +"document.querySelector('.count-note').innerText.includes('已选 1 号')"));
        }
        if ("lanes".equals(tag)) {
            assertEquals("true",js("document.querySelector('#count-confirm').disabled"));
            assertTrue(Integer.parseInt(js("document.querySelectorAll('[data-person]').length"))>=2);
            screenshot(tag);
            for (int lane = 0; lane < 2; lane++) {
                if (lane == 1) { tap("#count-start"); waitFor("document.querySelector('#count-confirm')?.disabled",45); }
                js("Array.from(document.querySelectorAll('[data-person]')).sort((a,b)=>parseFloat(a.style.left)-parseFloat(b.style.left))[" + lane + "].click()");
                tap("#count-confirm");
                waitFor("['done','idle'].includes(document.querySelector('.clip-count')?.dataset.state)",225);
                android.util.Log.i("TestRunner","lane "+lane+" "+js("document.querySelector('.clip-count').innerText"));
                js("document.querySelector('.clip-count').scrollIntoView({block:'center'})");
                screenshot(lane == 0 ? "left" : "right");
                String marks = "Array.from(document.querySelectorAll('.count-times button'),b=>Number(b.textContent.split(':').pop()))";
                String expected = lane == 0 ? "[3.25,6.25]" : "[5.25]";
                assertEquals("Lane "+lane+" must finish and find all annotated returns", "true",
                    js("!document.querySelector('#count-break') && "+marks+".length==="+expected+".length"));
                assertEquals("true",js(marks+".every((t,i)=>Math.abs(t-"+expected+"[i])<=.32)"));
                assertEquals(lane == 0 ? "true" : "false", js("!!document.querySelector('#count-apply')"));
            }
        } else {
            if(start>0) {
                String clock=String.format(java.util.Locale.ROOT,"0:00.%02d",start/10);
                assertEquals("true",js("document.querySelector('.count-note').innerText.includes('"+clock+"')"));
            }
            tap("#count-confirm");
            waitFor("['done','idle'].includes(document.querySelector('.clip-count')?.dataset.state)",225);
            if ("true".equals(js("!!document.querySelector('.clip-count .coach-found')"))) {
                awaitCueFrame(tag);
            }
            js("document.querySelector('.clip-count').scrollIntoView({block:'center'})");
            screenshot(tag);
            android.util.Log.i("TestRunner",tag+" "+js("document.querySelector('.clip-count').innerText"));
            if ("crossing".equals(tag)) {
                assertEquals("true", js("!!document.querySelector('#count-break') && !document.querySelector('#count-apply')"
                     + " && document.querySelectorAll('.count-times button').length<=1"));
            } else if (tag.startsWith("bench")) {
                String marks="Array.from(document.querySelectorAll('.count-times button'),b=>Number(b.textContent.split(':').pop()))";
                if ("benchCovered".equals(tag)){
                    assertEquals("true", js("!!document.querySelector('#count-break') && !document.querySelector('#count-apply') && "
                        +marks+".length===1 && Math.abs("+marks+"[0]-2.38)<=.25"));
                } else {
                    String times="benchFront".equals(tag)?"[1.5,3.33,5,6.67]":"[2.38,4.25,6.12]";
                    assertEquals("true",js("!!document.querySelector('#count-apply') && !document.querySelector('#count-break') && "
                        +"document.querySelector('.coach-found').innerText.includes('推起') && "
                        +marks+".length==="+times+".length && "+marks+".every((t,i)=>Math.abs(t-"+times+"[i])<=.25)"));
                }
            } else if ("pulldown".equals(tag)) {
                assertEquals("true",js("!!document.querySelector('#count-apply') && !document.querySelector('#count-break') && "
                    +"(([a,b,...rest])=>!rest.length && a>=3.9 && a<=4.55 && b>=7.35 && b<=7.95)"
                    +"(Array.from(document.querySelectorAll('.count-times button'),b=>Number(b.textContent.split(':').pop())))"));
            } else if (start>0) {
                android.util.Log.i("TestRunner","sample timing "+js("window.tailTrace"));
                String marks="Array.from(document.querySelectorAll('.count-times button'),b=>Number(b.textContent.split(':').pop()))";
                if(timing){
                    android.util.Log.i("TestRunner",tag+" samples and holds "+js("[samples,repeated,rechecks,stopInfo]"));
                    assertTrue(Integer.parseInt(js("samples"))>50);
                    if(!"regular".equals(tag) && !"turn".equals(tag))assertTrue(Integer.parseInt(js("repeated"))>0);
                }
                String expected=switch (tag) {
                    case "held" -> "[5,7.87]";
                    case "sparse" -> "[5.24,8.36,11.36]";
                    case "regular" -> "[4.98,7.98,11.1]";
                    case "session" -> "[5,8,11]";
                    case "opening" -> "[4.65,7.65]";
                    case "unfinished" -> "[4.75]";
                    case "oneTop" -> "[5.48]";
                    case "terminal" -> "[4.74,7.87]";
                    case "thigh" -> "[4.94,7.94]";
                    case "turn" -> "[5.61,8.74,11.74]";
                    case "firstRise" -> "[5.602,8.602,11.603]";
                    default -> "[4.7,7.7,10.7]";
                };
                assertEquals("Expected full replay and correct return times for "+tag,"true",
                    js("!document.querySelector('#count-break') && "+marks+".length==="+expected+".length && "
                      +marks+".every((t,i)=>Math.abs(t-"+expected+"[i])<=.32)"));
                if ("unfinished".equals(tag) || "oneTop".equals(tag)) {
                    assertEquals("true",js("!document.querySelector('#count-apply') && document.querySelector('.clip-count').innerText.includes('未计入')"));
                    tap("#count-pending");
                    String target="oneTop".equals(tag)?"7.98":"6.71";
                    waitFor("Array.from(document.querySelectorAll('video')).some(v=>v.paused && Math.abs(v.currentTime-"+target+")<.71)",5);
                } else {
                    assertEquals(("opening".equals(tag) || "terminal".equals(tag) || "held".equals(tag) || "thigh".equals(tag))?"\"保存这组 · 2 次\"":"\"保存这组 · 3 次\"", js("document.querySelector('#count-save')?.textContent"));
                }
            } else {
                assertEquals("\"采用 3 次\"", js("document.querySelector('#count-apply')?.textContent"));
            }
        }
        assertEquals("0",js("JSON.parse(localStorage.getItem(storageKey)).logs[0].sets"));
        if (!keepOpen) js("document.querySelector('dialog[open]').close()");
    }

    @Test public void scopedOrigin() {
        String home = TrainingActivity.HOME;
        String code = "/#pair/12345678-1111-1111-1111-123456789abc/22345678-1111-1111-1111-123456789abc/airsquat";
        assertEquals(home + code, TrainingActivity.startUrl(Uri.parse(home + code)));
        assertEquals(home + "/", TrainingActivity.startUrl(Uri.parse(home + ".example.org" + code)));
        assertEquals(home + "/", TrainingActivity.startUrl(Uri.parse(home + code + "/other")));
        assertFalse(TrainingActivity.trusted(Uri.parse(home + "@example.org")));
    }
    void openPage() throws Exception {
        waitForLauncher();
        TrainingActivity activity = (TrainingActivity)test.startActivitySync(
            new Intent(test.getTargetContext(), TrainingActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
        test.runOnMainSync(() -> page = activity.trainingPage());
        waitFor("document.querySelector('#nav a, #nav button') && typeof FitnessWorkout !== 'undefined'", 30);
        assertEquals("true", js("isSecureContext && !!navigator.mediaDevices && !!window.indexedDB"));
        // WebView's navigator.onLine can stay true after the OS loses its network.
        // Probe the uncached service path, which never receives an offline resource.
        js("fetch('/api/community/offline-probe',{cache:'no-store'}).then(()=>window.network='reachable',()=>window.network='offline')");
        waitFor("window.network==='offline'", 20);
    }
    @Test public void liveSquatFrames() throws Exception {
        openPage();
        loadMovie("squat-observed");
        js("void(window.cleanSet=movie)");
        loadMovie("squat-crossing");
        js("void(window.crossingSet=movie)");
        loadMovie("squat-two-lanes");
        js("void(window.sameOutfit=movie)");
        try (BufferedReader file=new BufferedReader(new InputStreamReader(
                test.getContext().getAssets().open("live-reps.js"), "UTF-8"))) {
            StringBuilder script=new StringBuilder();
            for(String line;(line=file.readLine())!=null;)script.append(line).append((char)10);
            js(script.toString());
        }
        waitFor("window.voiceCheck", 330);
        String result=js("voiceCheck");
        android.util.Log.i("TestRunner","Live squat replay "+result);
        assertEquals(result,"true",js("voiceCheck.ok"));
    }

    // Both methods run against isolated test installations on a disposable emulator.
    // Run them in separate processes with adb install -r between the two.
    private void checkTrialVersion(boolean fixture) throws Exception {
        android.content.Context context=test.getTargetContext();
        String pkg=context.getPackageName();
        assertEquals("cn.fitcalendar.training.trial",pkg);
        assertEquals("健身日历内测",context.getApplicationInfo().loadLabel(context.getPackageManager()).toString());
        assertEquals(0,context.getApplicationInfo().flags & android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE);
        android.content.pm.PackageInfo info=context.getPackageManager().getPackageInfo(pkg,0);
        assertEquals(fixture,"0.94.0".equals(info.versionName));
        android.util.Log.i("TestRunner","Upgrade check "+pkg+" "+info.versionName);
    }

    @Test public void saveBeforeUpgrade() throws Exception {
        checkTrialVersion(true);
        openPage();
        assertEquals("0",js("data.logs.length"));
        assertEquals("true",js("persist({...data,plan:['腿部训练','休息','上肢训练','休息','全身力量','休息','休息']})"));
        js("localStorage.setItem('fitness-eaten-meal-v1/2026-01-12/1','鸡肉饭');"
            +"FitnessWorkout.start('自由训练','徒手深蹲')");
        waitFor("document.querySelector('#workout-camera')",12);
        loadMovie("squat-observed");
        js("FitnessClips.save(movie,FitnessWorkout.id(),'徒手深蹲','mp4',true)"
            +".then(()=>window.dispatchEvent(new Event('fitness-clip-ready'))).catch(e=>window.testError=e.message)");
        tap("#workout-video-only");
        String analyze="Array.from(document.querySelectorAll('#workout-clip button')).find(e=>e.textContent.trim()==='分析动作')";
        waitFor(analyze,20);
        js(analyze+".click()");
        waitFor("document.querySelector('#count-confirm') && !document.querySelector('#count-confirm').disabled",45);
        tap("#count-confirm");
        waitFor("document.querySelector('#count-apply')?.textContent==='采用 3 次'",225);
        tap("#count-apply");
        String apply="Array.from(document.querySelectorAll('button')).find(e=>e.textContent.trim()==='保存并计入训练')";
        waitFor(apply,10);
        js(apply+".click()");
        waitFor("document.querySelector('.motion-summary') && data.logs[0]?.total===3",20);
        // Save independent expectations on the test side, not in localStorage or the app database.
        String entry=js("JSON.stringify(data.logs[0])");
        assertTrue(entry.contains("motionReview") && entry.contains("returnMarksMs"));
        android.util.Log.i("TestRunner","Before upgrade report "+digest(entry));
        js("document.querySelector('.motion-summary').scrollIntoView({block:'center'})");
        screenshot("beforeUpgrade");
        SystemClock.sleep(1800);
    }

    private String digest(String text) throws Exception {
        byte[] hash=java.security.MessageDigest.getInstance("SHA-256").digest(text.getBytes("UTF-8"));
        return Base64.encodeToString(hash,Base64.NO_WRAP);
    }

    @Test public void readAfterUpgrade() throws Exception {
        checkTrialVersion(false);
        openPage();
        assertEquals("true",js("JSON.stringify(data.plan)===JSON.stringify(['腿部训练','休息','上肢训练','休息','全身力量','休息','休息'])"));
        assertEquals("\"鸡肉饭\"",js("localStorage.getItem('fitness-eaten-meal-v1/2026-01-12/1')"));
        assertEquals("true",js("data.logs.length===1 && data.logs[0].total===3 && data.logs[0].entries.some("
            +"e=>e.videoClipID && e.motionReview && e.returnMarksMs?.length===3)"));
        android.util.Log.i("TestRunner","After upgrade report "+digest(js("JSON.stringify(data.logs[0])")));
        js("FitnessWorkout.showResult(data.logs[0])");
        waitFor("document.querySelector('.motion-summary')",25);
        loadMovie("squat-observed");
        // Read the actual linked IndexedDB blob, compare all its bytes, then decode it in the report.
        js("window.kept=false;const dbRequest=indexedDB.open('fitness-training-videos',1);"
            +"dbRequest.onsuccess=()=>{const db=dbRequest.result;const log=data.logs[0];"
            +"const q=db.transaction('clips').objectStore('clips').get(log.entries.find(e=>e.videoClipID).videoClipID);"
            +"q.onsuccess=async()=>{const r=q.result;db.close();if(!r || r.owner!==log.id)return;"
            +"const a=new Uint8Array(await r.blob.arrayBuffer()),b=new Uint8Array(await movie.arrayBuffer());"
            +"window.kept=a.length>0 && a.length===b.length && a.every((x,i)=>x===b[i]);}}");
        waitFor("window.kept",20);
        tap(".motion-summary button");
        waitFor("document.querySelector('dialog video')?.readyState>=2",25);
        js("document.querySelector('dialog video').currentTime=3.5");
        waitFor("((v)=>v.readyState>=2 && !v.seeking && Math.abs(v.currentTime-3.5)<.05 && v.videoWidth>0)(document.querySelector('dialog video'))",15);
        screenshot("afterUpgrade");
        android.util.Log.i("TestRunner","Upgrade preserved plan, meal, linked report, video bytes and playback");
    }

    @Test public void repeatedCueReplay() throws Exception {
        checkTrialVersion(false);
        openPage();
        loadMovie("squat-observed");
        try (InputStream in=test.getContext().getAssets().open("focus-fixture.js");
             BufferedReader reader=new BufferedReader(new InputStreamReader(in,"UTF-8"))) {
            StringBuilder code=new StringBuilder();
            for(String line;(line=reader.readLine())!=null;)code.append(line).append((char)10);
            js(code.toString());
        }
        waitFor("document.querySelector('.focus-title')?.innerText.includes('2 段有相同提示')",20);
        String original=js("JSON.stringify(data.logs[0])");
        for(int i=0;i<2;i++){
            String button=".focus-links button:"+(i==0?"first":"last")+"-child";
            String label=i==0?"第 1 段 · 第 1 次":"第 3 段 · 第 2 次";
            String time=i==0?"2.5":"5.5";
            waitFor("document.querySelector('"+button+"')?.textContent==='"+label+"'",20);
            js("document.querySelector('.report-focus').scrollIntoView({block:'center'})");
            if(i==0)tap(button);
            else {
                // Deliver the first close after the next player has opened.
                js("window.oldPlayer=document.querySelector('dialog video');"
                    +"document.querySelector('dialog').close();document.querySelector('"+button+"').click()");
                waitFor("!oldPlayer.hasAttribute('src') && oldPlayer!==document.querySelector('dialog video')",10);
            }
            waitFor("((v)=>v && v.readyState>=2 && !v.seeking && v.paused && Math.abs(v.currentTime-"+time+")<.04)(document.querySelector('dialog video'))",30);
            android.util.Log.i("TestRunner","Replay "+time+" "+js("((v)=>[v.currentTime,v.readyState,v.seeking,v.controls,document.querySelector('.count-note')?.textContent])(document.querySelector('dialog video'))"));
            waitFor("document.querySelector('dialog .cue-transport') && !document.querySelector('dialog video').controls",10);
            if(i==1){
                tap("dialog .move-note button");
                waitFor("document.querySelector('dialog textarea')?.value.includes('肩上的杠')",8);
                tap("dialog .note-save");
                waitFor("document.querySelector('dialog .move-note small')?.innerText.includes('已保存')",8);
            }
            if(i==1){
                js("window.lastPlayer=document.querySelector('dialog video');document.querySelector('dialog').close()");
                waitFor("!lastPlayer.hasAttribute('src') && !document.querySelector('dialog[open]') && document.querySelector('.focus-links')",15);
            }
        }
        assertEquals(original,js("JSON.stringify(data.logs[0])"));
        js("FitnessWorkout.start('自由训练','杠铃背蹲')");
        waitFor("document.querySelector('#workout-entry .move-note')?.innerText.includes('肩上的杠')",15);
        js("document.querySelector('#workout-entry .move-note').scrollIntoView({block:'center'})");
        android.util.Log.i("TestRunner","Scripted replay verified 2.50s and 5.50s, reminder restored before logging");
        // The upgrade suite shares app data across launches. End only our
        // empty practice draft so the next test cannot resume the wrong lift.
        tap("#discard-workout");
        tap("#confirm-discard");
        waitFor("!FitnessWorkout.id() && location.hash==='#today'",12);
    }

    @Test public void offlineReport() throws Exception {
        openPage();
        js("window.cover=new Image();cover.src='hero-life.webp'");
        waitFor("window.cover.naturalWidth>0 && [...document.images].some(i=>i.naturalWidth>0)",12);
        screenshot("home");
        js("FitnessWorkout.start('自由训练','徒手深蹲')");
        waitFor("document.querySelector('#workout-camera')", 10);
        tap("#workout-camera");
        tap("#camera-start");
        waitFor("document.querySelector('#live')?.videoWidth>0", 25);
        assertEquals("0",js("document.querySelector('#live').srcObject.getAudioTracks().length"));
        waitFor("document.querySelector('#live').readyState>=2 && !document.querySelector('#training-photo').hidden", 18);
        screenshot("camera");
        // The emulator has no routed headphones. It must decline speaker output
        // before loading any speech service, including when offline.
        assertFalse(HeadsetCoach.headphones(android.media.AudioDeviceInfo.TYPE_BUILTIN_SPEAKER));
        assertTrue(HeadsetCoach.headphones(android.media.AudioDeviceInfo.TYPE_WIRED_HEADPHONES));
        assertTrue(HeadsetCoach.headphones(android.media.AudioDeviceInfo.TYPE_BLUETOOTH_A2DP));
        assertNull(HeadsetCoach.prompt("untrusted"));
        waitFor("window.trainingHeadset?.available()",8);
        assertEquals("\"off\"",js("document.querySelector('#coach-mode').value"));
        js("const mode=document.querySelector('#coach-mode');mode.value='live';mode.dispatchEvent(new Event('change'))");
        waitFor("document.querySelector('#coach-control small').textContent.includes('请先连接耳机')",12);
        assertEquals("\"off\"",js("document.querySelector('#coach-mode').value"));
        assertEquals("0",js("document.querySelector('#live').srcObject.getAudioTracks().length"));
        screenshot("headsetBlocked");
        js("window.lens=document.querySelector('#live').srcObject.getVideoTracks()[0]");
        tap("#camera-start");
        waitFor("lens.readyState==='ended'", 5);
        loadMovie("squat-observed");
        AssertionError photoFailure = null;
        try {
            // Decode just the reference still independently of WebView's paused-video
            // behavior. The full MP4 below still runs through the shipping decoder.
            android.media.MediaMetadataRetriever decoder = new android.media.MediaMetadataRetriever();
            try (android.content.res.AssetFileDescriptor fd = test.getContext().getAssets().openFd("squat-observed.mp4")) {
                decoder.setDataSource(fd.getFileDescriptor(), fd.getStartOffset(), fd.getLength());
                android.graphics.Bitmap first = decoder.getFrameAtTime(0, android.media.MediaMetadataRetriever.OPTION_CLOSEST);
                assertNotNull(first);
                ByteArrayOutputStream frame = new ByteArrayOutputStream();
                first.compress(android.graphics.Bitmap.CompressFormat.JPEG, 96, frame);
                first.recycle();
                String encoded = Base64.encodeToString(frame.toByteArray(), Base64.NO_WRAP);
                js("window.jpeg=''");
                for (int i=0;i<encoded.length();i+=32000)
                    js("void(window.jpeg+='" + encoded.substring(i,Math.min(i+32000, encoded.length())) + "')");
            } finally { decoder.release(); }
            js("createImageBitmap(new Blob([Uint8Array.from(atob(jpeg),c=>c.charCodeAt(0))],{type:'image/jpeg'}))"
                + ".then(b=>window.still=b).catch(e=>window.testError=e.message)");
            waitFor("window.still",12);
            js("window.seq=0;window.source=new MediaStreamTrackGenerator({kind:'video'});"
                + "window.writer=source.writable.getWriter();"
                + "window.timer=setInterval(()=>{if(writer.desiredSize>0){"
                + "writer.write(new VideoFrame(still,{timestamp:++seq*80000,duration:80000})).catch(e=>window.testError=e.message)}},80);"
                + "navigator.mediaDevices.getUserMedia=async()=>new MediaStream([source])");
            waitFor("window.source", 4);
            tap("#camera-start");
            waitFor("document.querySelector('#live').videoWidth>0 && !document.querySelector('#training-photo').hidden",15);
            tap("#photo-action");
            waitFor("document.querySelector('#training-photo')?.dataset.mode==='confirm'",45);
            screenshot("photo");
            tap("#photo-action");
            waitFor("document.querySelector('#training-photo')?.dataset.matched==='yes'",20);
        } catch (AssertionError e) {
            screenshot("photo");
            android.util.Log.e("TestRunner","Reference frame failed",e);
            photoFailure = e;
        }
        js("clearInterval(window.timer)");
        tap("#camera-back");
        waitFor("document.querySelector('#workout-entry')",8);
        js("clearInterval(window.timer);FitnessClips.save(movie,FitnessWorkout.id(),'徒手深蹲','mp4',true)"
            + ".then(()=>window.dispatchEvent(new Event('fitness-clip-ready'))).catch(e=>window.testError=e.message)");
        tap("#workout-video-only");
        String analyze = "Array.from(document.querySelectorAll('button')).find(e=>e.textContent.trim()==='分析动作')";
        waitFor(analyze,20);
        js("window.decoded=0;if(window.VideoDecoder){const decode=VideoDecoder.prototype.decode;"
            + "VideoDecoder.prototype.decode=function(packet){window.decoded++;return decode.call(this,packet)}}");
        js("window.frameTimes=[];window.seekMs=0;const seek=window.trainingSeek;window.trainingSeek=async (video,t,signal)=>{"
            + "const start=performance.now();const pts=await seek(video,t,signal);seekMs+=performance.now()-start;frameTimes.push([t.toFixed(3),pts?.toFixed(3)]);return pts}");
        js(analyze+".click()");
        waitFor("document.querySelector('#count-confirm') && !document.querySelector('#count-confirm').disabled",45);
        screenshot("confirm");
        tap("#count-confirm");
        waitFor("['done','idle'].includes(document.querySelector('.clip-count')?.dataset.state)",225);
        js("document.querySelector('.clip-count').scrollIntoView({block:'center'})");
        awaitCueFrame("count");
        js("document.querySelector('dialog video').scrollIntoView({block:'nearest'})");
        screenshot("count");
        android.util.Log.i("TestRunner","Review decoding "+js("[typeof window.VideoDecoder,window.decoded,window.frameTimes.length]"));
        android.util.Log.i("TestRunner", "Review seek ms "+js("Math.round(window.seekMs)"));
        android.util.Log.i("TestRunner","Decode times "+js("window.frameTimes.slice(-20)"));
        android.util.Log.i("TestRunner",js("document.querySelector('.clip-count').innerText"));
        assertTrue("MP4 must use direct decode throughout the clip", Integer.parseInt(js("window.decoded"))>=200);
        assertTrue("Only preview and occasional identity retries may seek", Integer.parseInt(js("window.frameTimes.length"))<20);
        // Reopening a saved report also shows per-rep durations outside the analysis panel.
        String markButtons = "document.querySelectorAll('.clip-count .motion-columns .count-times button')";
        String readMarks = "Array.from(" + markButtons + ",b=>b.textContent).join('|')";
        assertEquals("3", js(markButtons + ".length"));
        String beforeMarks = js(readMarks);
        assertEquals(js("document.querySelector('.clip-count').innerText"), "\"采用 3 次\"",
            js("document.querySelector('#count-apply')?.textContent"));
        assertEquals("0", js("JSON.parse(localStorage.getItem(storageKey)).logs[0].sets"));
        tap("#count-apply");
        String apply = "Array.from(document.querySelectorAll('button')).find(e=>e.textContent.trim()==='保存并计入训练')";
        waitFor(apply,10);
        js(apply+".click()");
        waitFor("document.querySelector('.motion-summary')",15);
        js("location.reload()");
        SystemClock.sleep(1600);
        waitFor("document.querySelector('.motion-summary')",20);
        js("document.querySelector('.motion-summary').scrollIntoView({block:'center'})");
        screenshot("report");
        assertEquals("3", js("JSON.parse(localStorage.getItem(storageKey)).logs[0].total"));
        if (photoFailure != null) throw photoFailure;
        compareReps(false);
        // Measure the same unmodified sample using only paused seeks
        // on this device as well. The results must agree before committing.
        js("window.savedRead=window.trainingSequence;window.trainingSequence=undefined;window.seekMs=0");
        tap(".motion-summary button");
        tap("#count-start");
        tap("#count-confirm");
        waitFor("['done','idle'].includes(document.querySelector('.clip-count')?.dataset.state)",225);
        android.util.Log.i("TestRunner","fallback "+js("document.querySelector('.clip-count').innerText"));
        js("document.querySelector('.clip-count').scrollIntoView({block:'center'});window.trainingSequence=window.savedRead");
        screenshot("fallback");
        assertEquals("Return times changed between decoders", beforeMarks,
            js(readMarks));
        assertEquals("true",js("document.querySelector('.clip-count').innerText.includes('完整回位 3 次')"
            + " && !document.querySelector('#count-apply') && document.querySelector('[name=reps]').value==='3'"));
        js("document.querySelector('dialog[open]').close()");
        assertEquals("3",js("JSON.parse(localStorage.getItem(storageKey)).logs[0].total"));
    }
    void startFrozenCamera() throws Exception {
        openPage();
        js("FitnessWorkout.start('自由训练','徒手深蹲')");
        waitFor("document.querySelector('#workout-camera')", 12);
        tap("#workout-camera");
        waitFor("document.querySelector('#camera-equipment')?.value==='free'",12);
        loadMovie("squat-observed");
        try (BufferedReader file = new BufferedReader(new InputStreamReader(
                test.getContext().getAssets().open("record-camera.js"), "UTF-8"))) {
            StringBuilder script = new StringBuilder();
            for (String line; (line=file.readLine())!=null;) script.append(line).append((char)10);
            js(script.toString());
        }
        waitFor("window.performSet", 45);
        tap("#camera-start");
        waitFor("document.querySelector('#live').readyState>=2 && !document.querySelector('#training-photo').hidden", 20);
        tap("#photo-action");
        waitFor("document.querySelector('#training-photo')?.dataset.mode==='confirm'", 45);
    }
    void startLockedCamera() throws Exception {
        startFrozenCamera();
        tap("#photo-action");
        waitFor("document.querySelector('#training-photo')?.dataset.matched==='yes'", 25);
    }

    @Test public void movedDuringPhotoConfirm() throws Exception {
        checkTrialVersion(false);
        startFrozenCamera();
        String row="document.querySelector('#training-photo')";
        js("window.testShift=-85;window.wasGreen=false;new MutationObserver(()=>{"
            +"if("+row+".dataset.matched==='yes')window.wasGreen=true;})"
            +".observe("+row+",{attributes:true,attributeFilter:['data-matched']})");
        SystemClock.sleep(850);
        tap("#photo-action");
        waitFor(row+".dataset.matched==='check' && !document.querySelector('#photo-verify').hidden",25);
        assertEquals("false",js("window.wasGreen"));
        tap("#photo-verify");
        waitFor(row+".dataset.matched==='yes'",18);
        js("window.testShift=0");
        waitFor(row+".dataset.matched==='check'",25);
        SystemClock.sleep(850);
        assertEquals("\"check\"",js(row+".dataset.matched"));
        assertEquals("0",js("document.querySelectorAll('#photo-overlay canvas').length"));
        android.util.Log.i("TestRunner","Lane change required approval before and after first lock");
        tap("#camera-back");
        tap("#discard-workout");
        tap("#confirm-discard");
        waitFor("!FitnessWorkout.id() && location.hash==='#today'",12);
    }
    // Only tests using the bundled public-domain camera fixture call
    // this helper. Retain the failing VP8 sample, never a real camera stream.
    void expectCameraCount(int count) throws Exception {
        android.util.Log.i("TestRunner","Fixture delivery "+js("window.delivery"));
        String actual=js("document.querySelector('#count-save') && document.querySelector('.clip-count .coach-tip')"
            + " ? document.querySelector('.clip-count .count-head b').textContent : null");
        String expected="\"完整回位 "+count+" 次\"";
        if (!expected.equals(actual)) {
            android.util.Log.e("TestRunner","Count mismatch "+js("[document.querySelector('.clip-count')?.innerText,"
                + "FitnessCamera.videoFor(FitnessWorkout.id())?.verified,!!document.querySelector('#count-save')]"));
            try {
                js("window.failedClip=null; (async()=>{const u=document.querySelector('dialog video').currentSrc;"
                    +"if(!u.startsWith('blob:'))return;const file=await (await fetch(u)).blob();"
                    +"if(!file.size || file.size>16000000 || !file.type.startsWith('video/webm'))return;"
                    +"const r=new FileReader();r.onload=()=>window.failedClip=r.result.split(',')[1];r.readAsDataURL(file)})()");
                waitFor("window.failedClip",10);
                int size=Integer.parseInt(js("window.failedClip.length"));
                android.content.Context target=test.getTargetContext();
                boolean exportFixture=target.getPackageName().equals("cn.fitcalendar.training.trial")
                    && "1".equals(InstrumentationRegistry.getArguments().getString("fixtureExport"));
                File directory=exportFixture ? target.getExternalFilesDir(null) : target.getFilesDir();
                if(directory==null)throw new IOException("Test fixture directory unavailable");
                try(OutputStream out=new FileOutputStream(new File(directory,"fixture.webm"))){
                    for(int i=0;i<size;i+=65536){
                        String block=js("window.failedClip.slice("+i+","+(i+65536)+")");
                        out.write(Base64.decode(block.substring(1,block.length()-1),Base64.DEFAULT));
                    }
                }
            } catch(Exception | AssertionError e) {
                android.util.Log.w("TestRunner","Unable to copy test fixture",e);
            }
        }
        assertEquals(expected,actual);
    }
    @Test public void consecutiveSets() throws Exception {
        startLockedCamera();
        // One reference photo and one camera session. Use separate encoder
        // starts and different amounts so swapping the clips is detectable.
        for (int i=0;i<2;i++) {
            if (i==1) {
                js("rewindSet().catch(e=>window.testError=e.message)");
                waitFor("window.rewound",12);
                assertEquals("\"录下一组\"",js("document.querySelector('#camera-record').textContent"));
                waitFor("['yes','check'].includes(document.querySelector('#training-photo').dataset.matched)",20);
                if ("false".equals(js("document.querySelector('#photo-verify').hidden"))) tap("#photo-verify");
            }
            waitFor("document.querySelector('#training-photo')?.dataset.matched==='yes'",20);
            if ("false".equals(js("document.querySelector('#camera-confirm').checked"))) tap("#camera-confirm");
            tap("#camera-record");
            waitFor("!document.querySelector('#camera-stop').hidden",8);
            SystemClock.sleep(1600);
            js("performSet("+(i==0?"6.72":"Infinity")+").catch(e=>window.testError=e.message)");
            waitFor("document.querySelector('#camera-status').textContent.includes('等 1 秒')",5);
            waitFor("window.finishedSet",30);
            // The test camera already stayed live for 400 ms after the lift.
            SystemClock.sleep(600);
            tap("#camera-stop");
            waitFor("document.querySelector('#camera-saved').innerText.includes('"+(i==0?"已保存到本次训练":"本次已存 2 段")+"')",20);
        }
        js("document.querySelector('#camera-saved').scrollIntoView({block:'nearest'})");
        screenshot("setsSaved");
        js("endCamera()");
        tap("#camera-back");
        waitFor("document.querySelectorAll('#workout-clip strong').length===2",15);
        tap("#workout-video-only");
        waitFor("document.querySelectorAll('.clip-series button').length===2",15);
        assertEquals("false",js("!!document.querySelector('dialog[open]')"));
        screenshot("setsStart");
        js("Array.from(document.querySelectorAll('.clip-detail')[1].querySelectorAll('button')).find(b=>b.innerText==='分析动作').click()");
        String saved="JSON.parse(localStorage.getItem(storageKey)).logs[0]";
        for (int i=2;i>0;i--) {
            waitFor("document.querySelector('#dialog-title')?.innerText.includes('第 "+i+" 段')",10);
            waitFor("document.querySelector('#count-confirm')?.disabled===false",60);
            assertEquals("true",js("document.querySelector('.count-note').innerText.includes('按开录位置预选')"));
            assertEquals("\"\"",js("document.querySelector('dialog [name=reps]').value"));
            tap("#count-confirm");
            waitFor("['done','idle'].includes(document.querySelector('.clip-count')?.dataset.state)",150);
            android.util.Log.i("TestRunner","set "+i+" "+js("document.querySelector('.clip-count').innerText"));
            expectCameraCount(i+1);
            awaitCueFrame("set"+i);
            js("document.querySelector('dialog video').scrollIntoView({block:'nearest'})");
            screenshot("setCue"+i);
            assertEquals(Integer.toString(2-i),js(saved+".sets"));
            tap("#count-apply");
            if(i==2){
                assertEquals("false",js("document.querySelector('#review-next').checked"));
                tap("#review-next");
                js("document.querySelector('.clip-verification button[type=submit]').scrollIntoView({block:'end'})");
                screenshot("setsNext");
            }
            tap(".clip-verification button[type=submit]");
        }
        waitFor("document.querySelectorAll('.motion-summary').length===2",15);
        js("location.reload()");
        SystemClock.sleep(1600);
        waitFor("document.querySelectorAll('.clip-series .checked').length===2",25);
        assertEquals("[2,5,2,2,3,2]",js("((r)=>[r.sets,r.total,r.capturedClips,...r.entries.map(e=>e.amount),new Set(r.entries.map(e=>e.videoClipID)).size])("+saved+")"));
        assertEquals("false",js("!!document.querySelector('dialog[open]')"));
        screenshot("setsReport");
        js("window.firstSet=JSON.stringify("+saved+".entries[0]);"
            +"document.querySelectorAll('.clip-detail')[1].querySelector('.actions .primary').click()");
        waitFor("document.querySelector('dialog [name=reps]')?.value==='3'",10);
        js("const reps=document.querySelector('dialog [name=reps]');reps.value='4';reps.dispatchEvent(new Event('input'))");
        tap(".clip-verification button[type=submit]");
        waitFor("document.querySelectorAll('.motion-summary').length===1 && !document.querySelector('dialog[open]')",12);
        assertEquals("true",js("((r)=>r.sets===2 && r.total===6 && JSON.stringify(r.entries[0])===firstSet && !r.entries[1].motionReview)("+saved+")"));
        js("document.querySelector('.clip-series').scrollIntoView({block:'center'})");
        screenshot("setsEdit");
    }
    // Instrumentation terminates the app process as soon as each test
    // returns. Give WebView time to flush the completed workout, then
    // check a fresh page. Never abandon an earlier test's draft.
    void completedWorkout() throws Exception {
        String saved="typeof FitnessWorkout!=='undefined' && !FitnessWorkout.id() && "
            +"localStorage.getItem('fitness-workout-draft-v1')===null && document.querySelector('#nav a, #nav button')";
        waitFor(saved,12);
        js("window.oldPage=true;location.reload()");
        waitFor("!window.oldPage && "+saved,25);
        SystemClock.sleep(2000);
    }
    private void installRackCamera() throws Exception {
        try (BufferedReader file=new BufferedReader(new InputStreamReader(
                test.getContext().getAssets().open("rack-camera.js"), "UTF-8"))) {
            StringBuilder script=new StringBuilder();
            for(String line;(line=file.readLine())!=null;)script.append(line).append((char)10);
            js(script.toString().replace("function paint(){",
                "function paint(){g.setTransform(2,0,0,2,window.rackShift||0,0);"));
        }
    }

    @Test public void automaticTripodGuide() throws Exception {
        openPage();
        assertEquals("true",js("!FitnessWorkout.id()"));
        js("location.hash='camera'");
        String auto="document.querySelector('#camera-equipment')?.value==='auto'";
        waitFor(auto,12);
        installRackCamera();
        js("window.rackMode='ready';window.rackShift=96");
        tap("#camera-start");
        String side="document.querySelector('#camera-viewport')?.dataset.guide==='rackSide'";
        String shifted="rackState()[9] && rackState()[6].includes('向右') && "+side;
        waitFor(shifted,20);
        assertEquals("true",js(auto+" && !document.querySelector('#camera-confirm,#point-layer')"));
        js("window.rackShift=0");
        waitFor("!rackState()[9] && "+side,20);
        tap("#camera-record");
        waitFor("!document.querySelector('#camera-stop').hidden",10);
        SystemClock.sleep(1500);
        tap("#camera-stop");
        waitFor("document.querySelector('#camera-saved').innerText.includes('已保存')",20);
        waitFor("!rackState()[9] && rackState()[6].includes('已沿用上组取景')",12);
        screenshot("tripodReused");
        js("window.rackShift=96");
        waitFor(shifted,20);
        screenshot("tripodShifted");
        js("window.rackShift=0");
        waitFor("!rackState()[9] && "+side,20);
        assertEquals("true",js(auto+" && !rackState()[6].includes('沿用') && !FitnessWorkout.id()"));
        tap("#camera-start");
    }

    @Test public void towerOnEitherSide() throws Exception {
        openPage();
        js("location.hash='camera'");
        String auto="document.querySelector('#camera-equipment')?.value==='auto'";
        waitFor(auto,12);
        installRackCamera();
        js("window.towerSide='right'");
        tap("#camera-start");
        String view="document.querySelector('#camera-viewport').dataset";
        String machine=view+".guide==='pulldown'";
        String right=machine+" && "+view+".reverse==='true'";
        waitFor(right+" && !rackState()[9]",20);
        assertEquals("true",js(auto+" && document.querySelector('.angle-tag').innerText.includes('配重塔在右')"
            +" && !!document.querySelector('.machine-outline svg>g[transform]')"
            +" && !document.querySelector('#camera-confirm,#point-layer,.ref-marker')"));
        screenshot("towerRight");
        tap("#camera-record");
        waitFor("!document.querySelector('#camera-stop').hidden",10);
        SystemClock.sleep(1500);
        tap("#camera-stop");
        waitFor("document.querySelector('#camera-saved').innerText.includes('已保存')",20);
        waitFor(right+" && !rackState()[9] && rackState()[6].includes('沿用')",15);
        android.util.Log.i("TestRunner","Tower repeat "+js("cameraSteps"));
        // The old alignment cannot immediately unlock the opposite view.
        js("""
            window.sawNewHold=false;
            window.sideObserver=new MutationObserver(()=>{
              if(document.querySelector('#camera-viewport').dataset.reverse==='false' &&
                 rackState()[9] && rackState()[6].includes('保持手机不动'))window.sawNewHold=true;
            });
            sideObserver.observe(document.querySelector('#camera-viewport'),{attributes:true});
            window.towerSide='left';
            """);
        waitFor(machine+" && "+view+".reverse==='false' && !rackState()[9]",20);
        assertEquals("true",js("sawNewHold && "+auto+" && !rackState()[6].includes('沿用')"
            +" && !document.querySelector('.machine-outline svg>g[transform]')"
            +" && document.querySelector('.angle-tag').innerText.includes('配重塔在左')"));
        js("sideObserver.disconnect()");
        tap("#camera-start");
    }

    @Test public void rackCalibration() throws Exception {
        openPage();
        assertEquals("A previous test left an active workout","true",js("!FitnessWorkout.id()"));
        js("FitnessWorkout.start('自由训练','杠铃背蹲')");
        tap("#workout-camera");
        waitFor("document.querySelector('#camera-equipment')?.value==='rackSide'",12);
        installRackCamera();
        tap("#camera-start");
        waitFor("document.querySelector('#live')?.readyState>=2 && !document.querySelector('#live').paused && rackState()[1]>.2",15);
        js("document.querySelector('#camera-viewport').scrollIntoView({block:'start'})");
        String blocked="rackState()[5]===0 && rackState()[6].includes('右立柱没对上') && rackState()[7]==='1' && rackState()[8]===0 && rackState()[9]";
        waitFor(blocked,12);
        long until=SystemClock.elapsedRealtime()+1550;
        while(SystemClock.elapsedRealtime()<until){
            assertEquals(js("rackState()"),"true",js("document.querySelector('#camera-record').disabled"));
            SystemClock.sleep(150);
        }
        assertEquals(js("rackState()"),"true",js(blocked));
        screenshot("rackBlocked");
        js("window.rackMode='ready'");
        waitFor("!document.querySelector('#camera-record').disabled",20);
        String ready="document.querySelector('#capture-progress').value===1 && !document.querySelector('.machine-outline .miss')";
        if (!"true".equals(js(ready))) fail("Rack lost alignment "+js("[rackState(),cameraSteps]"));
        screenshot("rackReady");
        js("window.rackMode='covered'");
        waitFor("document.querySelector('#camera-record').disabled && !document.querySelector('.ref-marker.marked')",10);
        js("window.rackMode='ready'");
        waitFor("!document.querySelector('#camera-record').disabled",20);
        assertEquals("true",js("!document.querySelector('#camera-undo,#camera-reset,#point-layer')"));
        tap("#camera-record");
        waitFor("!document.querySelector('#camera-stop').hidden",10);
        SystemClock.sleep(1200);
        tap("#camera-stop");
        waitFor("document.querySelector('#camera-saved').innerText.includes('已保存到本次训练')",20);
        waitFor("!document.querySelector('#camera-record').disabled",12);
        tap("#camera-record");
        waitFor("!document.querySelector('#camera-stop').hidden",10);
        SystemClock.sleep(1200);
        tap("#camera-stop");
        waitFor("document.querySelector('#camera-saved').innerText.includes('本次已存 2 段')",20);
        tap("#camera-start");
    }

    @Test public void consecutiveWeightedReviews() throws Exception {
        checkTrialVersion(false);
        openPage();
        assertEquals("true",js("!FitnessWorkout.id()"));
        js("FitnessWorkout.start('自由训练','杠铃背蹲')");
        tap("#workout-camera");
        waitFor("document.querySelector('#camera-start')",15);
        loadMovie("squat-recorded");
        // Only the confirmed identity and camera receipt are supplied here.
        // Real WebM decode, pose tracking, reports and persistence run offline.
        js("window.sessionOwner=FitnessWorkout.id();window.photoToken=Symbol();"
            +"TrainingPhoto.lockFor=id=>id===sessionOwner?photoToken:null;"
            +"window.repeatTest=async()=>{const owner=sessionOwner,name='杠铃背蹲';"
            +"const hint={owner,subjectHintMs:66,subjectHint:{x:.52,y:.3,width:.18,height:.3}};"
            +"const id=await FitnessClips.save(movie,owner,name,'webm',false,hint);"
            +"await FitnessWorkout.reviewTake({id,owner,verified:true},()=>true,(amount,kg,label,direct)=>{"
            +"window.prev=direct && label===name && kg===42.5 ? {id,owner,name,lock:photoToken}:null;"
            +"},window.prev)}");
        String draft="JSON.parse(localStorage.getItem('fitness-workout-draft-v1'))";
        for (int i=0;i<2;i++) {
            js("repeatTest().catch(e=>window.testError=e.message)");
            waitFor("document.querySelector('dialog[open] #count-save')",235);
            assertEquals("true",js("!document.querySelector('#count-confirm') && "+draft+
                ".entries.filter(e=>e.videoClipID).length==="+i));
            assertEquals("true",js("document.querySelector('dialog [name=kg]').value===''"));
            if (i==0) {
                assertEquals("true",js("document.querySelector('#count-save').textContent==='保存这组 · 3 次'"));
                tap("#count-apply");
                js("document.querySelector('dialog [name=kg]').value='42.5'");
                tap(".clip-verification [type=submit]");
            } else {
                assertEquals("true",js("document.querySelector('#count-save').textContent==='沿用上组 42.5 kg，记 3 次'"));
                js("document.querySelector('#count-save').scrollIntoView({block:'nearest'})");
                screenshot("repeatWeight");
                tap("#count-save");
            }
            waitFor("!document.querySelector('dialog[open]') && !!window.prev && "+draft+
                ".entries.filter(e=>e.videoClipID).length==="+(i+1),15);
        }
        tap("#camera-back");
        waitFor("document.querySelector('#recorded-summary')?.textContent.includes('已记 2 组')",20);
        js("location.reload()");
        SystemClock.sleep(1500);
        waitFor("document.querySelector('#recorded-summary')?.textContent.includes('已记 2 组')",20);
        tap(".workout-actions button[type=submit].primary");
        waitFor("document.querySelectorAll('.motion-summary').length===2",25);
        assertEquals("true",js("((log)=>log.sets===2 && log.total===6 && log.entries.length===2 && "
            +"log.entries[0].videoClipID!==log.entries[1].videoClipID && log.entries.every(e=>"
            +"e.name==='杠铃背蹲' && e.kg===42.5 && e.amount===3 && e.motionReview.cycles.length===3))"
            +"(JSON.parse(localStorage.getItem(storageKey)).logs[0])"));
        screenshot("weightedHistory");
    }

    @Test public void timedTripodSet() throws Exception {
        checkTrialVersion(false);
        startFrozenCamera();
        String row="document.querySelector('#training-photo')";
        waitFor("!document.querySelector('#photo-timed').hidden",10);
        assertEquals("\"是我，已入镜 · 5 秒后录\"",js("document.querySelector('#photo-timed').textContent"));
        assertEquals("true",js("!!document.querySelector('.photo-solo') && !document.querySelector('#photo-overlay button')"
            +" && !document.querySelector('#camera-confirm').checked"));
        js("window.timerStarts=[];window.originalStart=MediaRecorder.prototype.start;"
            +"MediaRecorder.prototype.start=function(...args){timerStarts.push(performance.now()-timerTap);"
            +"return originalStart.apply(this,args)};"
            +"window.firstPreview=document.querySelector('#live').srcObject;"
            +"document.querySelector('#photo-timed').addEventListener('click',()=>window.timerTap=performance.now(),true)");
        tap("#photo-timed");
        waitFor(row+".dataset.mode==='waiting'",4);
        js("window.firstLock=TrainingPhoto.lockFor(FitnessWorkout.id())");
        tap("#photo-secondary");
        waitFor(row+".dataset.mode==='tracking' && !document.querySelector('#photo-timed').hidden",6);
        SystemClock.sleep(6000);
        assertEquals("true",js("timerStarts.length===0 && firstPreview===document.querySelector('#live').srcObject"
            +" && !!firstLock && firstLock===TrainingPhoto.lockFor(FitnessWorkout.id())"
            +" && document.querySelector('#camera-confirm').checked && !document.querySelector('#photo-timed').disabled"));
        tap("#photo-timed");
        waitFor(row+".dataset.mode==='waiting'",4);
        SystemClock.sleep(1100);
        assertEquals("0",js("timerStarts.length"));
        try {
            waitFor("document.querySelector('#camera-analyze')?.hidden===false",13);
        } catch (AssertionError e) {
            android.util.Log.e("TestRunner","Timer failed "+js("[timerStarts,"+row+".innerText,cameraSteps]"));
            throw e;
        }
        assertEquals("true",js("timerStarts.length===1 && timerStarts[0]>=5000 && timerStarts[0]<8800"));
        android.util.Log.i("TestRunner","Timer to recorder ms "+js("timerStarts[0]"));
        SystemClock.sleep(1500);
        js("performSet().catch(e=>window.testError=e.message)");
        waitFor("window.finishedSet",30);
        SystemClock.sleep(600);
        tap("#camera-analyze");
        waitFor("['pick','count','done'].includes(document.querySelector('.clip-count')?.dataset.state)",55);
        String proof=js("[FitnessCamera.videoFor(FitnessWorkout.id()).verified,!document.querySelector('#count-confirm')]");
        assertEquals("[true,true]", proof);
        waitFor("['done','idle'].includes(document.querySelector('.clip-count')?.dataset.state)",225);
        expectCameraCount(3);
        tap("#count-save");
        waitFor("!document.querySelector('dialog[open]') && !document.querySelector('#photo-timed').hidden",18);
        assertEquals("true",js("firstPreview.active && firstPreview===document.querySelector('#live').srcObject"));
        tap("#photo-timed");
        waitFor(row+".dataset.mode==='waiting'",4);
        tap("#photo-secondary");
        SystemClock.sleep(6000);
        assertEquals("1",js("timerStarts.length"));
        tap("#camera-back");
        waitFor("document.querySelector('#recorded-summary')?.textContent.includes('已记 1 组')",15);
        tap(".workout-actions button[type=submit].primary");
        waitFor("document.querySelector('.motion-summary')",20);
        assertEquals("[1,3,1]",js("((r)=>[r.sets,r.total,r.capturedClips])(JSON.parse(localStorage.getItem(storageKey)).logs[0])"));
        completedWorkout();
    }

    @Test public void reviewBeforeFinishingWorkout() throws Exception {
        startLockedCamera();
        traceFirstRise();
        tap("#camera-confirm");
        js("window.firstPreview=document.querySelector('#live').srcObject");
        tap("#camera-record");
        waitFor("document.querySelector('#camera-analyze')?.hidden===false",10);
        SystemClock.sleep(1550);
        js("performSet().catch(e=>window.testError=e.message)");
        waitFor("window.finishedSet",30);
        SystemClock.sleep(600);
        tap("#camera-analyze");
        waitFor("['pick','count','done'].includes(document.querySelector('.clip-count')?.dataset.state)",55);
        if("true".equals(js("!!document.querySelector('#count-confirm')"))) {
            assertEquals("false",js("FitnessCamera.videoFor(FitnessWorkout.id()).verified"));
            waitFor("document.querySelector('#count-confirm')?.disabled===false",10);
            tap("#count-confirm");
        }
        waitFor("['done','idle'].includes(document.querySelector('.clip-count')?.dataset.state)",225);
        android.util.Log.i("TestRunner","Recorded first rise "+js("riseTrace"));
        expectCameraCount(3);
        String draft="JSON.parse(localStorage.getItem('fitness-workout-draft-v1'))";
        assertEquals("0",js(draft+".entries.filter(e=>e.videoClipID).length"));
        js("document.querySelector('#count-save').scrollIntoView({block:'nearest'})");
        screenshot("activeSet");
        tap("#count-save");
        waitFor("!document.querySelector('dialog[open]') && document.querySelector('#camera-saved').innerText.includes('已记入本次训练')",15);
        assertEquals("true",js("firstPreview.active && firstPreview===document.querySelector('#live').srcObject"));
        assertEquals("true",js(draft+".entries.length===1 && "+draft+".entries[0].motionReview.cycles.length===3"));
        try {
            waitFor("!document.querySelector('#camera-record').disabled",18);
        } catch (AssertionError timeout) {
            android.util.Log.e("TestRunner","Resume failed "+js("[document.querySelector('#camera-status').textContent,"
                + "document.querySelector('#camera-confirm').checked,document.querySelector('#live').currentTime,"
                + "document.querySelector('#training-photo').dataset.matched]"));
            throw timeout;
        }
        screenshot("continueCamera");
        tap("#camera-back");
        waitFor("document.querySelector('#recorded-summary')?.textContent.includes('已记 1 组')",15);
        js("location.reload()");
        SystemClock.sleep(1500);
        waitFor("document.querySelector('#recorded-summary')?.textContent.includes('已记 1 组')",25);
        tap(".workout-actions button[type=submit].primary");
        waitFor("document.querySelector('.motion-summary')",20);
        assertEquals("[1,3,1]",js("((r)=>[r.sets,r.total,r.capturedClips])(JSON.parse(localStorage.getItem(storageKey)).logs[0])"));
        completedWorkout();
    }

    @Test public void recordedReport() throws Exception {
        startLockedCamera();
        tap("#camera-confirm");
        waitFor("document.querySelector('#training-photo')?.dataset.matched==='yes'", 10);
        tap("#camera-record");
        waitFor("!document.querySelector('#camera-stop').hidden", 8);
        SystemClock.sleep(1200);
        screenshot("recording");
        if ("true".equals(js("document.querySelector('#camera-stop').hidden"))) {
            js("probeFormats().catch(e=>window.testError=e.message)");
            waitFor("window.probed", 20);
            fail("Recorder stopped before the exercise");
        }
        assertEquals("true",js("window.encodedType?.includes('vp8')"));
        js("performSet().catch(e=>window.testError=e.message)");
        waitFor("document.querySelector('#camera-status').textContent.includes('等 1 秒')",5);
        waitFor("window.finishedSet", 30);
        // Like the in-workout review, follow the visible one-second finish cue.
        // The camera fixture has already sent the final pose for 400 ms.
        SystemClock.sleep(600);
        android.util.Log.i("TestRunner","Stopping recorded clip");
        tap("#camera-stop");
        waitFor("document.body.innerText.includes('录像已保存到本次训练')", 15);
        js("endCamera()");
        tap("#camera-back");
        waitFor("document.querySelector('#workout-video-only')?.disabled===false", 12);
        js("document.querySelector('#workout-video-only').scrollIntoView({block:'center'})");
        screenshot("finish");
        assertEquals("\"完成训练并分析\"",js("document.querySelector('#workout-video-only').textContent"));
        boolean verified = "true".equals(js("FitnessCamera.videoFor(FitnessWorkout.id())?.verified===true"));
        android.util.Log.i("TestRunner","Verified opening before review: "+verified);
        tap("#workout-video-only");
        waitFor("['pick','count','done'].includes(document.querySelector('.clip-count')?.dataset.state)", 50);
        screenshot("recordPick");
        assertEquals("0",js("JSON.parse(localStorage.getItem(storageKey)).logs[0].sets"));
        if (verified) {
            assertEquals("false",js("!!document.querySelector('#count-confirm')"));
        } else {
            assertEquals("true",js("document.querySelector('#count-confirm')?.disabled===false"));
            assertEquals("true",js("document.querySelector('.count-note').innerText.includes('已按开录位置预选')"));
            tap("#count-confirm");
        }
        waitFor("['done','idle'].includes(document.querySelector('.clip-count')?.dataset.state)", 225);
        js("document.querySelector('.clip-count').scrollIntoView({block:'center'})");
        android.util.Log.i("TestRunner","recorded "+js("document.querySelector('.clip-count').innerText"));
        expectCameraCount(3);
        awaitCueFrame("recordCount");
        js("document.querySelector('dialog video').scrollIntoView({block:'nearest'})");
        screenshot("recordCount");
        assertEquals("0",js("JSON.parse(localStorage.getItem(storageKey)).logs[0].sets"));
        assertEquals("true",js("!!document.querySelector('.coach-tip') && !document.querySelector('.clip-verification').offsetHeight"));
        tap("#count-save");
        waitFor("document.querySelector('.motion-summary')", 15);
        js("location.reload()");
        SystemClock.sleep(1500);
        waitFor("document.querySelector('.motion-summary')", 25);
        assertEquals("false",js("!!document.querySelector('dialog[open]')"));
        assertEquals("[1,3,1]",js("((r)=>[r.sets,r.total,r.capturedClips])(JSON.parse(localStorage.getItem(storageKey)).logs[0])"));
        js("document.querySelector('.motion-summary').scrollIntoView({block:'center'})");
        screenshot("recordReport");
        compareReps(true);
    }

    void compareReps(boolean recorded) throws Exception {
        String stored="JSON.stringify(JSON.parse(localStorage.getItem(storageKey)).logs[0])";
        String prior=js(stored);
        tap(".motion-summary .compare-open");
        String ready="document.querySelector('.rep-compare')?.dataset.state==='ready'";
        String verify="(key=>{const c=JSON.parse(localStorage.getItem(storageKey)).logs[0].entries[0].motionReview.cycles;"
            +"const rows=Array.from(document.querySelectorAll('.compare-card'));"
            +"return rows.length===2&&rows.every(row=>{const i=row.querySelector('select').selectedIndex;"
            +"const v=row.querySelector('canvas');const pts=Number(v.dataset.pts);const mark=c[i][key];"
            +"const target=mark+"+(recorded?"1000/96":"0")+";"
            +"return v.width>0&&Number(v.dataset.ms)===mark&&pts<=target+2&&pts>=mark-210})})";
        waitFor(ready,18);
        assertEquals("true",js(verify+"('bottom')"));
        assertEquals("true",js("dialog.scrollWidth<=dialog.clientWidth"));
        js("window.lowPixels=Array.from(document.querySelectorAll('.compare-card canvas'),v=>v.getContext('2d').getImageData(0,0,v.width,v.height).data)");
        if(!recorded)screenshot("compareLow");
        js("document.querySelector('.compare-anchors [data-phase=\"100\"]').click()");
        waitFor(ready,18);
        assertEquals("true",js(verify+"('end')"));
        // Both images, including the first decoded frame, must actually change.
        assertEquals("true",js("Array.from(document.querySelectorAll('.compare-card canvas')).every((v,i)=>{"
            +"const pixels=v.getContext('2d').getImageData(0,0,v.width,v.height).data;"
            +"let n=0;for(let k=1;k<pixels.length;k+=4)if(Math.abs(pixels[k]-lowPixels[i][k])>25)n++;return n>v.width*v.height*.005})"));
        js("delete window.lowPixels");
        js("document.querySelectorAll('.compare-card select').forEach((s,i)=>{s.selectedIndex=i?0:2;s.dispatchEvent(new Event('change'))});"
            +"const range=document.querySelector('.compare-track input');for(let n=0;n<=100;n++){range.value=n;range.dispatchEvent(new Event('input'))}");
        waitFor(ready,18);
        assertEquals("[2,0]",js("Array.from(document.querySelectorAll('.compare-card select'),s=>s.selectedIndex)"));
        assertEquals("true",js(verify+"('end')"));
        if(recorded)screenshot("compareReturn");
        js("dialog.close()");
        waitFor("!document.querySelector('.rep-compare canvas')",8);
        assertEquals(prior,js(stored));
    }

    @Test public void parallelLanes() throws Exception {
        openPage();
        extraReview("squat-two-lanes","徒手深蹲","lanes");
    }
    @Test public void crossing() throws Exception {
        openPage();
        extraReview("squat-crossing","杠铃背蹲","crossing");
    }
    // Only the bundled public squat test. No camera pixels or landmark
    // coordinates are recorded. Keep requested times distinct from decoder PTS.
    void inspectRiseDecoder() throws Exception {
        js("""
            (async()=>{
              const {Input,WEBM,BlobSource,VideoSampleSink}=await import(new URL('./media-decode.mjs',document.baseURI).href);
              const input=new Input({formats:[WEBM],source:new BlobSource(movie)});
              const worker=new Worker('./review-worker.js');
              const ask=(type,image)=>new Promise((resolve,reject)=>{
                worker.onmessage=({data})=>data.failed?reject(Error('failed')):resolve(data);
                worker.onerror=()=>reject(Error('worker'));
                worker.postMessage({kind:'squat',type,image,time:0},image?[image]:[]);
              });
              try {
                const track=await input.getPrimaryVideoTrack(), sink=new VideoSampleSink(track,{hardwareAcceleration:"prefer-software"});
                const results=[await track.getDecoderConfig()];
                await ask('init');
                const c=document.createElement('canvas'); c.width=720;c.height=406;
                const g=c.getContext('2d',{alpha:false,willReadFrequently:true});
                for(const t of [4.495,4.578]) {
                  const s=await sink.getSample(t), f=s.toVideoFrame();
                  try{
                    const modes=[s.timestamp,f.format,f.colorSpace.toJSON(),f.codedWidth,f.codedHeight,f.visibleRect.toJSON()];
                    results.push(modes);
                    const inspect=async()=>{
                      const p=g.getImageData(0,0,c.width,c.height).data;
                      let check=0;
                      for(let i=0;i<p.length;i++) check=(Math.imul(check,31)+p[i])>>>0;
                      return [check,(await ask('preview',await createImageBitmap(c))).options.length];
                    };
                    s.draw(g,0,0,720,406);modes.push(await inspect());
                    const buf=new Uint8Array(f.allocationSize()),layout=await f.copyTo(buf);
                    for(const [matrix,fullRange] of [['bt709',false],['smpte170m',false],['smpte170m',true]]){
                      const v=new VideoFrame(buf,{timestamp:f.timestamp,format:f.format,layout,codedWidth:720,codedHeight:406,
                        colorSpace:{matrix,primaries:'bt709',transfer:'bt709',fullRange}});
                      try{g.drawImage(v,0,0);modes.push(await inspect())}finally{v.close()}
                    }
                  } finally {f.close();s.close()}
                }
                return results;
              } finally {input.dispose();worker.terminate()}
            })().then(a=>window.riseColors=a).catch(e=>window.riseColors=String(e))
            """);
        waitFor("!!window.riseColors",30);
    }
    void traceFirstRise() throws Exception {
        js("""
            window.riseTrace=[];
            window.Worker=class extends Worker{
              constructor(path,...args){
                super(path,...args);
                if(!String(path).includes('review-worker'))return;
                const send=this.postMessage.bind(this);
                let request;
                this.postMessage=(m,...a)=>{
                  request=m.type==='sample'?[Math.round(m.time*1000),m.stamp?.pts,
                    m.stamp?.duration,!!m.prepared,!!m.retryLast]:null;
                  return send(m,...a);
                };
                this.addEventListener('message',({data:d})=>{
                  if(request && (!d.ok || (request[0]>=4150 && request[0]<4810))){
                    riseTrace.push([...request,!!d.ok,!!d.held,!!d.retry,d.reason,d.detected]);
                  }
                });
              }
            };
            """);
    }

    @Test public void firstRiseReplay() throws Exception {
        openPage();
        traceFirstRise();
        try {
            extraReview("squat-first-rise","徒手深蹲","firstRise");
        } finally {
            android.util.Log.i("TestRunner","Rise colors "+js("window.riseColors"));
            android.util.Log.i("TestRunner","First rise "+js("riseTrace"));
        }
        assertEquals("true",js("riseTrace.some(t=>t[0]===4485 && t[1]!==null)"));
    }

    @Test public void turnReplay() throws Exception {
        openPage();
        extraReview("squat-turn","徒手深蹲","turn");
        // The normal eight-Hz grid can skip the double detection at 4.693 s
        // by looking at a neighbour. Also force that exact decoded picture
        // through the final-retry path, without modifying the model output.
        js("""
            (async()=>{
              const v=document.createElement('video'),c=document.createElement('canvas');
              v.muted=true;c.width=720;c.height=406;
              const w=new originalWorker('./review-worker.js');
              const abort=new AbortController();
              const ask=msg=>new Promise(resolve=>{w.onmessage=e=>resolve(e.data);w.postMessage(msg)});
              try{
                await new Promise((ok,no)=>{v.onloadeddata=ok;v.onerror=no;v.src=URL.createObjectURL(movie)});
                await ask({type:'init'});
                const read=trainingSequence(v,c,5,abort.signal,movie,4.16);
                const frame=async time=>{
                  const image=await read(time);
                  return {time,image,stamp:read.stamp(image),kind:'squat'};
                };
                const first=await frame(4.285);
                await ask({type:'preview',...first});
                await ask({type:'select',kind:'squat',index:0});
                for(const t of [4.410,4.535]){
                  if(!(await ask({type:'sample',...await frame(t)})).ok)throw Error('setup '+t);
                }
                (await read(4.660)).close();
                const last=await frame(4.700);
                const result=await ask({type:'sample',...last,retryLast:true});
                window.checkedTurn=[Math.round(last.stamp.pts*1000),result.ok===true,result.reason??''];
              }finally{w.terminate();abort.abort();URL.revokeObjectURL(v.src)}
            })().catch(e=>window.testError=e.message);
            """);
        waitFor("window.checkedTurn",45);
        android.util.Log.i("TestRunner","turn final frame "+js("checkedTurn"));
        assertEquals("[4693,true,\"\"]",js("checkedTurn"));
    }
    @Test public void thighReplay() throws Exception {
        openPage();
        extraReview("squat-thigh","徒手深蹲","thigh");
    }
    @Test public void heldReplay() throws Exception {
        openPage();
        extraReview("squat-held","徒手深蹲","held");
    }
    @Test public void sparseReplay() throws Exception {
        openPage();
        extraReview("squat-sparse","徒手深蹲","sparse");
    }
    @Test public void regularReplay() throws Exception {
        openPage();
        extraReview("squat-regular","徒手深蹲","regular");
    }
    @Test public void sessionReplay() throws Exception {
        openPage();
        extraReview("squat-session","徒手深蹲","session");
    }
    @Test public void openingReplay() throws Exception {
        openPage();
        extraReview("squat-opening","徒手深蹲","opening");
    }
    @Test public void terminalReplay() throws Exception {
        openPage();
        extraReview("squat-terminal","徒手深蹲","terminal");
    }

    @Test public void oneTopReplay() throws Exception {
        openPage();
        extraReview("squat-one-top","徒手深蹲","oneTop");
    }

    @Test public void unfinishedReplay() throws Exception {
        openPage();
        extraReview("squat-unfinished","徒手深蹲","unfinished");
    }
    @Test public void preparedFrameReplay() throws Exception {
        checkTrialVersion(false);
        openPage();
        // Exercise the higher-memory path even on a two-core test emulator.
        // Only capability reports change. Decode, both models and tracking are real.
        js("Object.defineProperties(navigator,{hardwareConcurrency:{value:4},deviceMemory:{value:4}});"
            +"window.preparedCount=0;window.badPair=false;window.released=0;"
            +"window.Worker=class extends Worker{"
            +"constructor(path,...args){super(path,...args);this.review=String(path).includes('review-worker')}"
            +"terminate(){if(this.review)released++;super.terminate()}"
            +"postMessage(data,...args){if(data.type==='sample' && data.prepared){preparedCount++;"
            +"if(data.prepared.time!==data.time || data.prepared.w!==data.image.width || "
            +"data.prepared.h!==data.image.height || !data.stamp || "
            +"data.prepared.poses.some(p=>p.slice(0,11).some(Boolean)))badPair=true;}"
            +"super.postMessage(data,...args)}}");
        extraReview("squat-recorded","徒手深蹲","prepared",true);
        android.util.Log.i("TestRunner","Ordered prepared samples "+js("[preparedCount,badPair,released]"));
        assertEquals("true",js("preparedCount>0 && !badPair && released===2"));
        // A half-second difference on this recording changes by a full
        // sampling interval when the opening is shifted. Show spacing only.
        js("window.spacing=document.querySelector('.clip-count .coach-found').textContent");
        assertEquals("true",js("spacing.includes('回位一次') && spacing.includes('含中间休息')"));
        assertEquals("true", js("!!document.querySelector('dialog[open] #count-save')?.getClientRects().length"));
        tap("dialog[open] #count-save");
        waitFor("!document.querySelector('dialog[open]')",20);
        assertEquals("true", js("((log)=>log.sets===1 && log.entries[0].amount===3 && "
            +"log.entries[0].motionReview.cycles.length===3)(JSON.parse(localStorage.getItem(storageKey)).logs[0])"));
        waitFor("document.querySelector('.motion-summary .coach-found')?.textContent===spacing",20);
        tap(".compare-open");
        waitFor("document.querySelector('.rep-compare')?.dataset.state==='ready'",25);
        String note="document.querySelector('.compare-note').textContent";
        assertEquals("true",js("Array.from(document.querySelectorAll('.compare-card select'),"
            +"el=>el.selectedIndex).join(',')==='0,2' && document.querySelectorAll('.compare-card canvas').length===2"));
        assertEquals("true",js(note+".includes('全程约') && !"+note+".includes('慢了')"));
        android.util.Log.i("TestRunner","Rep spacing and comparison "+js("[spacing,"+note+"]"));
    }
    @Test public void displacedOpeningReplay() throws Exception {
        checkTrialVersion(false);
        openPage();
        extraReview("squat-recorded","徒手深蹲","displacedOpening");
    }
    @Test public void recordedReplay() throws Exception {
        openPage();
        extraReview("squat-recorded","徒手深蹲","replay");
    }
    @Test public void benchBar() throws Exception {
        openPage();
        extraReview("bench-observed","杠铃卧推","bench");
        completedWorkout();
    }
    @Test public void benchFront() throws Exception {
        openPage();
        extraReview("bench-front-view","杠铃卧推","benchFront");
        completedWorkout();
    }
    @Test public void benchCovered() throws Exception {
        openPage();
        extraReview("bench-occluded","杠铃卧推","benchCovered");
        completedWorkout();
    }
    @Test public void pulldown() throws Exception {
        openPage();
        extraReview("pulldown-observed","高位下拉","pulldown");
        completedWorkout();
    }
    @Test public void pulldownOcclusion() throws Exception {
        openPage();
        extraReview("pulldown-occluded","高位下拉","crossing");
        completedWorkout();
    }
    @Test public void pushup() throws Exception {
        openPage();
        extraReview("pushup-observed","俯卧撑","pushup");
    }
}
