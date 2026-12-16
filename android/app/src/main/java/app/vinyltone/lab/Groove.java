package app.vinyltone.lab;

/** Stereo surface at 48 kHz. No allocation or input audio in the render loop. */
public final class Groove {
    private static final int REVOLUTION = 86400; // 33 1/3 rpm
    private static final float[] WEAR = { .37f, .65f, 1f };
    private int seed, position, lead = 2400, gap;
    private float hiss, rumble, scratch, tick, pan, impact, level;
    private float hum, quadrature = 1;
    public Groove(int seed) { this.seed = seed | 1; }

    private float random() {
        seed ^= seed << 13;
        seed ^= seed >>> 17;
        seed ^= seed << 5;
        return seed * 0x1p-31f;
    }

    // A negative RMS means the optional meter has no usable signal.
    public void render(float[] pcm, float noise, int profile, float rms, boolean transition) {
        if (transition) gap = 21600;
        float wear = WEAR[profile];
        float follow = rms < 0 ? 1 : .45f + .75f * Math.min(1, rms * 7);
        float target = noise * wear * follow;
        for (int i=0; i<pcm.length; i+=2) {
            level += .002f * (target - level);
            float white = random();
            hiss += .61f * (white - hiss);
            rumble += .012f * (white - rumble);
            // Stable, coupled 50 Hz oscillator.
            hum += .006545f * quadrature;
            quadrature -= .006545f * hum;
            if (lead > 0 && --lead == 0) impact = .24f;
            if (position == 16700) scratch = .078f;
            if (++position == REVOLUTION) position = 0;
            if (white > 1 - (.00012f + .00055f * wear)) {
                tick = random() * .11f;
                pan = random() * .55f;
            }
            float bed = .015f * hiss + .029f * rumble + .0028f * hum;
            if (gap > 0) {
                bed *= 1 + .85f * Math.min(1, Math.min(gap, 21600-gap) / 2400f);
                gap--;
            }
            float shared = bed + impact * (.5f * hum + hiss);
            float grit = scratch * white;
            pcm[i] = level * (shared + grit + tick * (1 + pan));
            pcm[i+1] = level * (shared + .72f * grit + tick * (1 - pan) + .002f * random());
            tick *= .983f;
            scratch *= .993f;
            impact *= .997f;
        }
    }
}
