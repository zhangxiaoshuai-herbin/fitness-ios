package cn.fitcalendar.training;

import android.app.Activity;
import android.content.*;
import android.media.*;
import android.net.Uri;
import android.os.*;
import android.speech.tts.*;
import android.webkit.*;
import java.util.Locale;

// Only the packaged, top-level origin receives a transferable port.
// The page can request fixed coaching cues, never arbitrary speech.
final class HeadsetCoach {
    private final Activity activity;
    private final AudioManager audio;
    private final Handler main = new Handler(Looper.getMainLooper());
    private WebMessagePort port;
    private AudioTrack probe;
    private TextToSpeech speech;
    private AudioFocusRequest focus;
    private boolean active, registered, ready;
    private int generation, routeId, sequence;
    private String utterance;
    private final AudioAttributes attrs = new AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build();

    HeadsetCoach(Activity owner) {
        activity = owner;
        audio = owner.getSystemService(AudioManager.class);
    }

    static String prompt(String id) {
        return switch (id) {
            case "preview" -> "耳机已连接，准备好再开始。";
            case "squat" -> "脚掌踩稳，胸口和臀部一起起。";
            case "bar" -> "稳住上身，肩上的杠和臀部一起起。";
            case "push" -> "收紧腹部，胸口和髋部一起动。";
            case "hipsFirst" -> "刚才臀部先抬了。下一次，胸口一起起。";
            case "hipsLow" -> "刚才髋部低了。收紧腹部，胸髋一起起。";
            case "hipsHigh" -> "刚才臀部抬高了。肩、髋、脚踝排成一线。";
            case "last_hipsFirst" -> "上次臀部先抬了。这组让肩和臀一起起。";
            case "last_hipsLow" -> "上次髋部下沉了。这组收紧腹部，胸髋一起起。";
            case "last_hipsHigh" -> "上次臀部偏高。这组留意肩、髋和脚踝成一线。";
            default -> null;
        };
    }
    static boolean headphones(int type) {
        return type == AudioDeviceInfo.TYPE_WIRED_HEADSET || type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES ||
            type == AudioDeviceInfo.TYPE_USB_HEADSET || type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
            type == AudioDeviceInfo.TYPE_BLE_HEADSET || type == AudioDeviceInfo.TYPE_HEARING_AID;
    }
    private final BroadcastReceiver noisy = new BroadcastReceiver() {
        @Override public void onReceive(Context c, Intent intent) {
            if (AudioManager.ACTION_AUDIO_BECOMING_NOISY.equals(intent.getAction())) stop("stopped");
        }
    };
    void connect(WebView view) {
        release();
        WebMessagePort[] pair = view.createWebMessageChannel();
        WebMessagePort bound = port = pair[0];
        port.setWebMessageCallback(new WebMessagePort.WebMessageCallback() {
            @Override public void onMessage(WebMessagePort sender, WebMessage message) {
                if (bound != port || message.getData() == null) return;
                String id = message.getData();
                if ("off".equals(id)) { stop(null); return; }
                if ("quiet".equals(id)) { quiet(); return; }
                if (!activity.hasWindowFocus() || view.getUrl()==null ||
                    !TrainingActivity.trusted(Uri.parse(view.getUrl()))) { stop("stopped"); return; }
                try {
                    if ("on".equals(id)) { if (!active) start(); }
                    else if (active && ready && prompt(id)!=null) speak(id);
                } catch (RuntimeException ex) { stop("error"); }
            }
        },main);
        view.postWebMessage(new WebMessage("training-headset",new WebMessagePort[]{pair[1]}),
            Uri.parse(TrainingActivity.HOME));
    }
    private void tell(String status) {
        if (port != null && status != null) {
            try { port.postMessage(new WebMessage(status)); } catch (IllegalStateException ignored) { }
        }
    }
    private boolean sameOutput() {
        AudioDeviceInfo device=probe!=null ? probe.getRoutedDevice() : null;
        return device!=null && headphones(device.getType()) && device.getId()==routeId;
    }
    private void start() {
        if (audio==null || audio.getMode()!=AudioManager.MODE_NORMAL) { tell("stopped");return; }
        active=true;
        int current=++generation;
        IntentFilter filter = new IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY);
        if (Build.VERSION.SDK_INT>=33) activity.registerReceiver(noisy,filter,Context.RECEIVER_NOT_EXPORTED);
        else activity.registerReceiver(noisy,filter);
        registered=true;
        // A connected device is not necessarily the selected output. Probe
        // the active media route with silence before starting the TTS engine.
        AudioFormat format=new AudioFormat.Builder().setSampleRate(24000)
            .setChannelMask(AudioFormat.CHANNEL_OUT_MONO).setEncoding(AudioFormat.ENCODING_PCM_16BIT).build();
        probe=new AudioTrack.Builder().setAudioAttributes(attrs).setAudioFormat(format)
            .setTransferMode(AudioTrack.MODE_STATIC).setBufferSizeInBytes(48000).build();
        if(probe.write(new byte[48000],0,48000)!=48000 || probe.setLoopPoints(0,24000,-1)!=AudioTrack.SUCCESS){
            stop("error");return;
        }
        probe.addOnRoutingChangedListener((AudioRouting.OnRoutingChangedListener) route->{
            if(active && generation==current && routeId!=0 && !sameOutput())stop("stopped");
        },main);
        probe.play();
        main.postDelayed(()->{
            if(!active || generation!=current)return;
            try {
                AudioDeviceInfo device=probe.getRoutedDevice();
                if(device==null || !headphones(device.getType())){stop("headset");return;}
                routeId=device.getId();
                speech=new TextToSpeech(activity,status->main.post(()->init(current,status)));
            } catch(RuntimeException e){stop("error");}
        },350);
        main.postDelayed(()->{if(active && generation==current && !ready)stop("language");},6000);
    }
    private void init(int current,int status) {
        if(!active || generation!=current)return;
        try {
            if(status!=TextToSpeech.SUCCESS || speech.getVoices()==null){stop("language");return;}
            Voice selected=null;
            for(Voice v:speech.getVoices()){
                Locale locale=v.getLocale();
                if(!"zh".equals(locale.getLanguage()) || !"CN".equals(locale.getCountry()) ||
                    v.isNetworkConnectionRequired() ||
                    (v.getFeatures()!=null && v.getFeatures().contains(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED)))continue;
                if(selected==null || selected.getQuality()<v.getQuality())selected=v;
            }
            if(selected==null || speech.setVoice(selected)!=TextToSpeech.SUCCESS ||
                speech.setAudioAttributes(attrs)!=TextToSpeech.SUCCESS){stop("language");return;}
            speech.setOnUtteranceProgressListener(new UtteranceProgressListener(){
                @Override public void onStart(String id){}
                @Override public void onDone(String id){main.post(()->finish(id,true));}
                @Override public void onError(String id){main.post(()->finish(id,false));}
            });
            if(!sameOutput()){stop("stopped");return;}
            ready=true;tell("ready");
        } catch(RuntimeException e){stop("language");}
    }
    private void finish(String id,boolean ok){
        if(!id.equals(utterance))return;
        if(!ok){stop("error");return;}
        utterance=null;abandon();tell("done");
    }
    private void speak(String id) {
        if(!sameOutput() || audio.getMode()!=AudioManager.MODE_NORMAL){stop("stopped");return;}
        quiet();
        String key=utterance=Integer.toString(++sequence);
        focus=new AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
            .setAudioAttributes(attrs).setOnAudioFocusChangeListener(change->{
                if(change<0 && key.equals(utterance))stop("stopped");
            },main).build();
        if(audio.requestAudioFocus(focus)!=AudioManager.AUDIOFOCUS_REQUEST_GRANTED || !sameOutput()){
            stop("stopped");return;
        }
        if(speech.speak(prompt(id),TextToSpeech.QUEUE_FLUSH,null,key)!=TextToSpeech.SUCCESS){stop("error");return;}
        main.postDelayed(()->{if(key.equals(utterance))stop("error");},9000);
    }
    private void abandon(){
        if(focus!=null){audio.abandonAudioFocusRequest(focus);focus=null;}
    }
    private void quiet(){
        utterance=null;
        if(speech!=null)speech.stop();
        abandon();
    }
    void pause(){if(active)stop("stopped");}
    private void stop(String status){
        generation++;active=ready=false;routeId=0;
        quiet();
        if(speech!=null){speech.shutdown();speech=null;}
        if(probe!=null){probe.release();probe=null;}
        if(registered){activity.unregisterReceiver(noisy);registered=false;}
        tell(status);
    }
    void release(){
        stop(null);
        if(port!=null){port.close();port=null;}
    }
}
