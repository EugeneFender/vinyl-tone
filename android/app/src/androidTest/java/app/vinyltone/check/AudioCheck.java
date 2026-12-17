package app.vinyltone.check;

import android.app.*;
import android.content.Intent;
import android.os.*;
import android.view.*;
import android.widget.TextView;
import app.vinyltone.lab.*;
import java.util.concurrent.atomic.AtomicReference;

public class AudioCheck extends Instrumentation {
    private Activity lab;
    private boolean preview, dynamics, surface, queue;
    @Override public void onCreate(Bundle args) {
        super.onCreate(args);
        queue=args!=null && "yes".equals(args.getString("queue"));
        preview=args!=null && "yes".equals(args.getString("preview"));
        dynamics=args!=null && "yes".equals(args.getString("dynamics"));
        surface=args!=null && "yes".equals(args.getString("surface"));
        start();
    }
    private TextView find(View view, String prefix) {
        if (view instanceof TextView && ((TextView)view).getText().toString().startsWith(prefix))
            return (TextView)view;
        if (view instanceof ViewGroup) {
            ViewGroup parent = (ViewGroup)view;
            for (int i=0; i<parent.getChildCount(); i++) {
                TextView found = find(parent.getChildAt(i), prefix);
                if (found != null) return found;
            }
        }
        return null;
    }
    private String control(String prefix, boolean click) {
        AtomicReference<String> result = new AtomicReference<>();
        for (int i=0; i<40; i++) {
            runOnMainSync(() -> {
                TextView v = find(lab.getWindow().getDecorView(),prefix);
                if (v != null && (!click || v.isEnabled())) {
                    result.set(v.getText().toString());
                    if (click) v.performClick();
                }
            });
            if (result.get()!=null) return result.get();
            SystemClock.sleep(100);
        }
        throw new AssertionError("Missing control " + prefix + ", " + Lab.INSTANCE.getStatus());
    }
    private void power(boolean on) {
        runOnMainSync(() -> {
            View root=lab.getWindow().getDecorView();
            View key=root.findViewWithTag("processing/"+on);
            if(key==null || !key.isEnabled()) throw new AssertionError("Power unavailable");
            key.performClick();
            if(!key.isSelected()) throw new AssertionError("Wrong power state");
            key.performClick();
            if(!key.isSelected()) throw new AssertionError("Power changed on repeated tap");
        });
    }
    private String levels(boolean bypass) {
        for (int i=0; i<50; i++) {
            SystemClock.sleep(100);
            Reading r = Lab.INSTANCE.getReading();
            if (r == null) continue;
            var rms = r.getRms();
            if (rms.get(0)>0 && rms.get(1)>0 && rms.get(2)>0 && rms.get(3)>0 &&
                rms.subList(0,2).equals(rms.subList(2,4)) == bypass) return rms.toString();
        }
        throw new AssertionError("Missing levels, " + Lab.INSTANCE.getStatus());
    }
    private void expectNoise(boolean on) {
        for(int i=0;i<60;i++) {
            SystemClock.sleep(40);
            if(SurfaceService.Companion.getFailed()) throw new AssertionError("Surface failed");
            if(SurfaceService.Companion.getAudible()==on) return;
        }
        throw new AssertionError("Expected noise " + on);
    }
    private void checkSurface() {
        var ctx=getTargetContext();
        lab=startActivitySync(new Intent(ctx,MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
        var player=new android.media.session.MediaSession(ctx,"Surface test");
        var service=new Intent(ctx,SurfaceService.class).putExtra("token",player.getSessionToken());
        Settings previous=Lab.INSTANCE.getSettings();
        try {
            Lab.INSTANCE.setSettings(new Settings(1,.65f,.08f));
            var state=new android.media.session.PlaybackState.Builder();
            player.setPlaybackState(state.setState(3,0,1f).build());
            ctx.startForegroundService(service);
            expectNoise(true);
            player.setPlaybackState(state.setState(2,0,0f).build());
            expectNoise(false);
            player.setPlaybackState(state.setState(3,0,1f).build());
            expectNoise(true);
            player.setPlaybackState(state.setState(6,0,0f).build());
            SystemClock.sleep(150);
            if(!SurfaceService.Companion.getAudible()) throw new AssertionError("Missing gap");
            expectNoise(false);
            player.setPlaybackState(state.setState(3,0,1f).build());
            expectNoise(true);
            player.release();
            expectNoise(false);
        } finally {
            ctx.stopService(service);
            player.release();
            Lab.INSTANCE.setSettings(previous);
            runOnMainSync(lab::finish);
        }
    }
    @Override public void onStart() {
        Bundle report = new Bundle();
        try {
            if (surface) {
                checkSurface();
                report.putString("surface","play, pause, resume, gap timeout, release passed");
                finish(Activity.RESULT_OK,report);
                return;
            }
            if (dynamics) {
                // Allocate a private stereo session without starting playback.
                var track = new android.media.AudioTrack.Builder()
                    .setAudioFormat(new android.media.AudioFormat.Builder()
                        .setSampleRate(48000)
                        .setChannelMask(android.media.AudioFormat.CHANNEL_OUT_STEREO)
                        .setEncoding(android.media.AudioFormat.ENCODING_PCM_16BIT).build())
                    .setBufferSizeInBytes(19200).build();
                try {
                    var dsp=SessionDynamics.INSTANCE;
                    var fx=dsp.open(track.getAudioSessionId());
                    try {
                        if(fx.getConfig().isMbcInUse() || fx.getConfig().isLimiterInUse())
                            throw new AssertionError("External dynamics enabled");
                        for(int tube=0;tube<=5;tube++){
                            var settings=new Settings(1,.65f,0f,tube,.8f,true);
                            int[] gains=ToneCurve.INSTANCE.measure(settings,dsp.getCenters());
                            float[] read=dsp.applyProfile(fx,gains);
                            for(float value:read) if(!(value>=-12 && value<=0))
                                throw new AssertionError("Gain outside safe range");
                        }
                        report.putInt("channels",fx.getChannelCount());
                        fx.setEnabled(false);
                        if(fx.getEnabled()) throw new AssertionError("Still enabled");
                    } finally { fx.release(); }
                } finally { track.release(); }
                report.putString("dynamics","passed");
                finish(Activity.RESULT_OK,report);
                return;
            }
            var info = getTargetContext().getPackageManager().getPackageInfo(
                getTargetContext().getPackageName(), android.content.pm.PackageManager.GET_PERMISSIONS);
            for(String permission:info.requestedPermissions) {
                if(permission.endsWith("RECORD_AUDIO") || permission.contains("MEDIA_PROJECTION") ||
                   permission.endsWith("MODIFY_AUDIO_ROUTING")) throw new AssertionError(permission);
            }
            if(preview){
                for(int mode=0;mode<2;mode++){
                    final int id=mode;
                    var bmp=android.graphics.Bitmap.createBitmap(mode==1?720:1600,mode==1?1600:720,android.graphics.Bitmap.Config.ARGB_8888);
                    var ref=new AtomicReference<StudioView>();
                    runOnMainSync(()->ref.set(new StudioView(getTargetContext())));
                    var v=ref.get();
                    runOnMainSync(()->{
                        v.setRoom(true);
                        v.setActive(true);
                        v.setSkin(id==0?4:1);
                        v.setModel(id==0?4:1);
                        v.setDisc(id==0?0:1);
                        v.layout(0,0,bmp.getWidth(),bmp.getHeight());
                        v.draw(new android.graphics.Canvas(bmp));
                    });
                    for(int frame=0;frame<20;frame++){
                        SystemClock.sleep(77);
                        runOnMainSync(()->v.draw(new android.graphics.Canvas(bmp)));
                    }
                    try(var f=getTargetContext().openFileOutput("room"+mode+".png",0)){
                        bmp.compress(android.graphics.Bitmap.CompressFormat.PNG,100,f);
                    }
                }
                report.putString("preview","passed");
                finish(Activity.RESULT_OK,report);
                return;
            }
            lab = startActivitySync(new Intent(getTargetContext(),MainActivity.class)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
            Settings before=Lab.INSTANCE.getSettings();
            if(queue) {
                var tree=android.provider.DocumentsContract.buildTreeDocumentUri("app.vinyltone.lab.test.queue","root");
                var source=new Intent().setData(tree).putExtra("folder",true);
                var folder=Library.INSTANCE.load(lab,source).getSongs();
                if(folder.size()!=2 || !folder.get(0).getName().equals("2.wav") ||
                    !folder.get(1).getName().equals("10.wav")) throw new AssertionError("Folder order "+folder);
                report.putString("folder","nested tracks, natural order, audio filtering passed");
                var playlist=java.io.File.createTempFile("queue",".m3u8",lab.getCacheDir());
                try(var out=new java.io.FileOutputStream(playlist)){
                    out.write("#EXTM3U\nAlbum/10.wav\nAlbum/2.wav\nmissing.wav\nAlbum/10.wav\n".getBytes("UTF-8"));
                }
                source.setClipData(android.content.ClipData.newRawUri("playlist",android.net.Uri.fromFile(playlist)));
                var mix=Library.INSTANCE.load(lab,source);
                playlist.delete();
                if(mix.getSkipped()!=1 || !mix.getSongs().equals(java.util.Arrays.asList(folder.get(1),folder.get(0),folder.get(1))))
                    throw new AssertionError("Playlist "+mix);
                report.putString("playlist","order, repeats and missing entries passed");
            } else {
                runOnMainSync(() -> {
                    StudioView v = new StudioView(lab);
                    var bitmap=android.graphics.Bitmap.createBitmap(420,320,android.graphics.Bitmap.Config.ARGB_8888);
                    var c=new android.graphics.Canvas(bitmap);
                    v.layout(0,0,420,320);
                    for(int i=0;i<17;i++){
                        v.setSkin(i%5);
                        v.setModel(1+i%5);
                        v.setDisc(i);
                        v.setRoom(i<5);
                        v.draw(c);
                    }
                });
                report.putString("studio","17 pressings, 5 finishes");
                for(int orientation:new int[]{1,0,-1}){
                    runOnMainSync(()->lab.setRequestedOrientation(orientation));
                    SystemClock.sleep(800);
                    waitForIdleSync();
                    control("Винил",true);
                    control("Винтаж",true);
                    control("Тёплый",true);
                    control("3D",true);
                    SystemClock.sleep(250);
                    control("×",true);
                }
                control("Демо", true);
                report.putString("wet",levels(false));
                power(false);
                report.putString("dry",levels(true));
                control("Стоп",true);
                for(int i=0;i<50 && Lab.INSTANCE.getDemo();i++) SystemClock.sleep(50);
            }
            Lab.INSTANCE.setSettings(new Settings());
            var file = new java.io.File(lab.getCacheDir(),"test-tone.wav");
            int samples=queue?88200:44100;
            var wav=java.nio.ByteBuffer.allocate(44+samples*2).order(java.nio.ByteOrder.LITTLE_ENDIAN);
            wav.putInt(0x46464952).putInt(36+samples*2).putInt(0x45564157).putInt(0x20746d66)
                .putInt(16).putShort((short)1).putShort((short)1).putInt(44100).putInt(88200)
                .putShort((short)2).putShort((short)16).putInt(0x61746164).putInt(samples*2);
            for(int i=0;i<samples;i++) wav.putShort((short)(1200*Math.sin(i*.09)));
            try(var stream=new java.io.FileOutputStream(file)){ stream.write(wav.array()); }
            if(queue) {
                var next=new java.io.File(lab.getCacheDir(),"second.wav");
                try(var out=new java.io.FileOutputStream(next)){ out.write(wav.array()); }
                var songs=java.util.List.of(new Song(android.net.Uri.fromFile(file),"one",0,0,0),
                    new Song(android.net.Uri.fromFile(next),"two",0,0,0));
                var pressing=Records.INSTANCE.save(lab,songs,"Fixture",1);
                try {
                    var restored=Records.INSTANCE.list(lab).stream().filter(r->r.getDir().equals(pressing.getDir())).findFirst().orElseThrow();
                    if(restored.getSplit()!=1 || !restored.side(true).get(0).getName().equals("two") ||
                       restored.side(false).get(0).getDuration()<1.99) throw new AssertionError("Record split");
                    var vinyl=new org.json.JSONObject().put("id","e12f53a3-e912-321d-bdc7-ed17ec525ec0")
                        .put("release-group",new org.json.JSONObject().put("primary-type","Single"))
                        .put("disambiguation","Limited edition 45 RPM");
                    var numbers=new org.json.JSONArray();
                    for(String n:new String[]{"A1","A2","B1"}) numbers.put(new org.json.JSONObject().put("number",n));
                    var medium=new org.json.JSONObject().put("format","7\" Vinyl").put("track-count",3).put("tracks",numbers);
                    vinyl.put("media",new org.json.JSONArray().put(medium));
                    var match=Catalogue.INSTANCE.parse(vinyl,3);
                    if(match==null || match.getSize()!=7 || match.getRpm()!=1 || !"2+1".equals(match.getLayout())
                        || Catalogue.INSTANCE.parse(vinyl,4)!=null)throw new AssertionError("Vinyl metadata");
                    var cache=new java.io.File(lab.getCacheDir(),"offline-fixture");
                    cache.mkdirs();
                    var query="release:"+org.json.JSONObject.quote("Test")+" AND tracks:3";
                    var url="https://musicbrainz.org/ws/2/release/?query="+java.net.URLEncoder.encode(query,"UTF-8")+"&fmt=json&limit=100";
                    var hash=java.security.MessageDigest.getInstance("SHA-256").digest(url.getBytes(java.nio.charset.StandardCharsets.UTF_8));
                    var fileName=String.format(java.util.Locale.ROOT,"mb-%064x",new java.math.BigInteger(1,hash));
                    var cached=new java.io.File(cache,fileName);
                    try(var writer=new java.io.FileWriter(cached)){
                        writer.write(new org.json.JSONObject().put("releases",new org.json.JSONArray().put(vinyl)).toString());
                    }
                    if(Catalogue.INSTANCE.search(cache,"Test","",3).size()!=1)throw new AssertionError("Catalogue cache");
                    cached.delete();
                    medium.put("format","CD");
                    if(Catalogue.INSTANCE.parse(vinyl,3)!=null)throw new AssertionError("Unexpected CD");
                    if(restored.getCut().resolve("3+0")!=null || restored.getCut().resolve("1+0,1+0")==null)
                        throw new AssertionError("Invalid manual split");
                    var pref=lab.getSharedPreferences(pressing.getDir().getName(),0);
                    pref.edit().putString("edition",new Edition("EP",10,1,"1+0,1+0").encode()).putInt("plays",5).apply();
                    var reopened=Records.INSTANCE.list(lab).stream().filter(r->r.getDir().equals(pressing.getDir())).findFirst().orElseThrow();
                    if(reopened.getCut().getSize()!=10 || reopened.getCut().getRpm()!=1 || reopened.side(2).size()!=1 ||
                        !reopened.side(1).isEmpty() || pref.getInt("plays",0)!=5)throw new AssertionError("Edition persistence");
                    report.putString("edition","vinyl matching, manual split, saved metadata and history passed");
                    report.putString("shelf","saved, reopened, side A and B passed");
                } finally {
                    for(var f:pressing.getDir().listFiles())f.delete();
                    lab.deleteSharedPreferences(pressing.getDir().getName());
                    pressing.getDir().delete();
                }
                var clip=android.content.ClipData.newRawUri("first",android.net.Uri.fromFile(file));
                clip.addItem(new android.content.ClipData.Item(android.net.Uri.fromFile(next)));
                var start=new Intent(lab,PlaybackService.class).setData(android.net.Uri.fromFile(file));
                start.setClipData(clip);
                runOnMainSync(()->lab.startForegroundService(start));
                report.putString("first",levels(false));
                control("▶Ι",true);
                control("second.wav",false);
                control("Ι◀",true);
                control("test-tone.wav",false);
                runOnMainSync(()->lab.startService(new Intent(lab,PlaybackService.class).setAction("toggle")));
                SystemClock.sleep(1300);
                if(!LocalAudio.INSTANCE.getPaused() || LocalAudio.INSTANCE.getPosition()!=0)
                    throw new AssertionError("Queue advanced on pause");
                runOnMainSync(()->lab.startService(new Intent(lab,PlaybackService.class).setAction("toggle")));
                control("second.wav",false);
                report.putString("second",levels(false));
                for(int i=0;i<60 && Lab.INSTANCE.getDemo();i++) SystemClock.sleep(50);
                if(LocalAudio.INSTANCE.getPlaying() || !LocalAudio.INSTANCE.getQueue().isEmpty())
                    throw new AssertionError("Queue did not end");
                Lab.INSTANCE.setSettings(before);
                file.delete(); next.delete();
                report.putString("queue","next, previous, pause, resume, auto advance, end passed");
                finish(Activity.RESULT_OK,report);
                return;
            }
            runOnMainSync(()->lab.startForegroundService(new Intent(lab,PlaybackService.class)
                .setData(android.net.Uri.fromFile(file))));
            report.putString("local_pcm",levels(false));
            runOnMainSync(()->lab.startService(new Intent(lab,PlaybackService.class).setAction("toggle")));
            SystemClock.sleep(200);
            if(!LocalAudio.INSTANCE.getPaused()) throw new AssertionError("Local pause");
            runOnMainSync(()->lab.startService(new Intent(lab,PlaybackService.class).setAction("stop")));
            for(int i=0;i<50 && Lab.INSTANCE.getDemo();i++) SystemClock.sleep(50);
            file.delete();
            runOnMainSync(() -> lab.startActivity(new Intent()
                .setClassName("app.vinyltone.source","app.vinyltone.source.SourceActivity")));
            report.putString("session",control("app.vinyltone.source  ·",false));
            control("Проверить EQ",true);
            View root = lab.getWindow().getDecorView();
            runOnMainSync(() -> {
                TextView error = find(root,"EQ недоступен");
                if (error!=null) report.putString("eq",error.getText().toString());
            });
            if (!report.containsKey("eq")) {
                report.putString("eq",control("app.vinyltone.source  ·",false));
                control("Вернуть исходный EQ",true);
                control("Проверить EQ",false);
                power(true);
                boolean applied = false;
                for (int i=0; i<60; i++) {
                    SystemClock.sleep(100);
                    String state = control("app.vinyltone.source  ·",false);
                    if (state.contains("EQ включён")) { applied=true; break; }
                }
                if (!applied) throw new AssertionError("Session profile failed");
                report.putString("profile",control("app.vinyltone.source  ·",false));
                power(false);
                if(control("app.vinyltone.source  ·",false).contains("EQ включён")) throw new AssertionError("EQ still enabled");
            }
            report.putString("audio_check","passed");
            finish(Activity.RESULT_OK,report);
        } catch (Throwable t) {
            report.putString("failure",android.util.Log.getStackTraceString(t));
            finish(Activity.RESULT_CANCELED,report);
        }
    }
}
