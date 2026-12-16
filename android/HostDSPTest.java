import app.vinyltone.lab.*;
import java.util.Arrays;

/** Run against the actual Gradle Kotlin classes and a host build of bridge.c. */
class HostDSPTest {
    public static void main(String[] args) {
        for (var bands:Equalization.INSTANCE.getPresets()) {
            float[] response = Engine.INSTANCE.response(Equalization.INSTANCE.pack(bands));
            if (response.length!=161)
                throw new AssertionError("Invalid EQ response");
            for(float db:response) if (!Float.isFinite(db)) throw new AssertionError("Invalid EQ value");
        }
        Lab lab = Lab.INSTANCE;
        int[] hz = {60,230,910,3600,14000};
        java.util.Set<String> curves = new java.util.HashSet<>();
        for (int i = 0; i < 18; i++) {
            for (boolean bypass : new boolean[]{false, true}) {
                lab.setSettings(new Settings(i/6, .65f, .12f, i%6, .5f, true, bypass));
                int[] curve = ToneCurve.INSTANCE.measure(lab.getSettings(),hz);
                if (Arrays.stream(curve).anyMatch(v -> v>0 || v< -1200)) throw new AssertionError("gain");
                curves.add(Arrays.toString(curve));
                float[] input = new float[960];
                for (int j = 0; j < input.length; j++) {
                    input[j] = (float)(.2 * Math.sin(j * .13));
                }
                int[] blocks = {0};
                float[][] buffer = new float[1][];
                lab.process(() -> blocks[0] < 60, pcm -> {
                    blocks[0]++;
                    buffer[0] = pcm;
                    System.arraycopy(input, 0, pcm, 0, pcm.length);
                    return pcm.length;
                }, null);
                if (Arrays.equals(buffer[0], input) != bypass) throw new AssertionError("PCM");
                var rms = lab.getReading().getRms();
                if (rms.stream().anyMatch(v -> !Float.isFinite(v) || v <= 0) ||
                    rms.subList(0, 2).equals(rms.subList(2, 4)) != bypass) throw new AssertionError(rms);
            }
        }
        System.out.println("Measured profiles: "+curves.size());
        if (curves.size() < 3) throw new AssertionError("indistinguishable curves");
        System.out.println("Kotlin + JNI: 18 DSP configurations and 18 bypass checks passed");
    }
}
