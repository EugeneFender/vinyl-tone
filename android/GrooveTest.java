import app.vinyltone.lab.Groove;

/** Run with javac -d build/groove app/src/main/java/app/vinyltone/lab/Groove.java GrooveTest.java
 *  and java -cp build/groove GrooveTest. */
public class GrooveTest {
    static double rms(float[] a, int start, int end) {
        double sum=0;
        for(int i=start;i<end;i++) sum+=a[i]*a[i];
        return Math.sqrt(sum/(end-start));
    }
    static void check(boolean pass, String message) {
        if(!pass) throw new AssertionError(message);
    }
    static float[] render(int profile,float noise,float rms,boolean gap) {
        Groove surface=new Groove(12345);
        float[] a=new float[48000*2*6];
        surface.render(a,noise,profile,rms,gap);
        for(float v:a) check(Float.isFinite(v) && Math.abs(v)<.6f,"Peak");
        return a;
    }
    public static void main(String[] args) {
        float[] a=render(1,1,-1,false);
        double normal=rms(a,0,a.length);
        check(normal>.001 && normal<.03,"Bed");
        check(rms(render(1,0,-1,false),0,a.length)==0,"Mute");
        check(rms(render(0,1,-1,false),0,a.length)<normal,"Clean pressing");
        check(rms(render(2,1,-1,false),0,a.length)>normal,"Worn pressing");
        check(rms(render(1,1,0,false),0,a.length)<normal*.5,"Quiet signal");
        check(rms(render(1,1,.25f,false),0,a.length)>normal,"Loud signal");
        // Compare only the change in the noise bed, excluding identical random clicks.
        float[] gap=render(1,1,-1,true);
        for(int i=0;i<a.length;i++) gap[i]-=a[i];
        check(rms(gap,9000,26000)>.002 && rms(gap,43200,a.length)==0,"Gap");
        check(rms(a,4800,5200)>normal*3,"Needle");
        for(int i=16700*2;i<a.length;i+=86400*2)
            check(rms(a,i,i+140)>normal*2,"Revolution");
        System.out.println("Groove checks passed");
    }
}
