#include "audio.h"
#include <pipewire/pipewire.h>
#include <spa/param/audio/format-utils.h>
#include <stdatomic.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>

struct Audio {
    struct pw_thread_loop *loop;
    struct pw_context *context;
    struct pw_core *core;
    struct pw_stream *sink, *output;
    struct spa_hook sink_hook, output_hook, core_hook;
    VinylDSP *dsp;
    atomic_bool enabled, failed;
    atomic_int input_state, output_state;
    _Atomic float peaks[4];
    bool started;
};

static void capture(void *data) {
    Audio *a = data;
    pw_stream_trigger_process(a->output);
}

static void report_peak(Audio *a, unsigned i, float peak) {
    if (peak > atomic_load(&a->peaks[i])) atomic_store(&a->peaks[i], peak);
}

// Both streams negotiate interleaved stereo. No allocation, locks or IPC here.
static void play(void *data) {
    Audio *a = data;
    struct pw_buffer *in = pw_stream_dequeue_buffer(a->sink);
    struct pw_buffer *out = pw_stream_dequeue_buffer(a->output);
    if (out && out->buffer->n_datas) {
        struct spa_data *dst = out->buffer->datas;
        const unsigned stride = 2 * sizeof(float);
        unsigned frames = 0;
        if (in && in->buffer->n_datas && dst->data) {
            const struct spa_data *src = in->buffer->datas;
            unsigned offset = SPA_MIN(src->chunk->offset, src->maxsize);
            unsigned bytes = SPA_MIN(src->maxsize - offset, src->chunk->size);
            frames = SPA_MIN(bytes, dst->maxsize) / stride;
            if (!src->data || (src->chunk->flags & SPA_CHUNK_FLAG_EMPTY))
                memset(dst->data, 0, frames * stride);
            else
                memcpy(dst->data, (char *)src->data + offset, frames * stride);
            float *pcm = dst->data;
            bool wet = atomic_load(&a->enabled);
            for (int pass = 0; pass < 2; pass++) {
                if (pass && wet) vinyl_process_stereo(a->dsp, pcm, frames);
                float l = 0, r = 0;
                for (unsigned i = 0; i < frames; i++) {
                    l = fmaxf(l, fabsf(pcm[i*2]));
                    r = fmaxf(r, fabsf(pcm[i*2+1]));
                }
                report_peak(a, pass*2, l);
                report_peak(a, pass*2+1, r);
            }
        }
        *dst->chunk = (struct spa_chunk){ .size = frames * stride, .stride = stride };
        out->size = frames;
    }
    if (in) pw_stream_queue_buffer(a->sink, in);
    if (out) pw_stream_queue_buffer(a->output, out);
}

static void state(atomic_int *slot, enum pw_stream_state old, enum pw_stream_state current) {
    if (old >= PW_STREAM_STATE_PAUSED && current == PW_STREAM_STATE_UNCONNECTED)
        current = PW_STREAM_STATE_ERROR;
    atomic_store(slot, current);
}
static void sink_state(void *data, enum pw_stream_state old, enum pw_stream_state now, const char *error) {
    state(&((Audio *)data)->input_state, old, now);
}
static void output_state(void *data, enum pw_stream_state old, enum pw_stream_state now, const char *error) {
    state(&((Audio *)data)->output_state, old, now);
}
static void core_error(void *data, uint32_t id, int seq, int res, const char *message) {
    if (id == PW_ID_CORE && res < 0) atomic_store(&((Audio *)data)->failed, true);
}
static const struct pw_core_events core_events = {
    PW_VERSION_CORE_EVENTS, .error = core_error
};
static const struct pw_stream_events sink_events = {
    PW_VERSION_STREAM_EVENTS, .state_changed = sink_state, .process = capture
};
static const struct pw_stream_events output_events = {
    PW_VERSION_STREAM_EVENTS, .state_changed = output_state, .process = play
};

static struct pw_properties *properties(const char *name) {
    return pw_properties_new(PW_KEY_NODE_NAME, name,
        PW_KEY_NODE_DESCRIPTION, "Vinyl Tone",
        PW_KEY_NODE_GROUP, "vinyl-tone.stereo",
        PW_KEY_NODE_LINK_GROUP, "vinyl-tone.stereo",
        PW_KEY_NODE_VIRTUAL, "true",
        PW_KEY_MEDIA_TYPE, "Audio", PW_KEY_MEDIA_ROLE, "Music",
        "audio.position", "[ FL FR ]", NULL);
}

Audio *audio_open(const char *target) {
    if (!target || !*target || !strcmp(target, "vinyl-tone")) return NULL;
    pw_init(NULL, NULL);
    Audio *a = calloc(1, sizeof(*a));
    if (!a) return NULL;
    atomic_init(&a->enabled, false);
    atomic_init(&a->failed, false);
    atomic_init(&a->input_state, 0);
    atomic_init(&a->output_state, 0);
    for (int i = 0; i < 4; i++) atomic_init(&a->peaks[i], 0);
    a->dsp = vinyl_create(48000);
    a->loop = pw_thread_loop_new("vinyl-tone", NULL);
    if (!a->loop || !a->dsp) goto fail;
    a->context = pw_context_new(pw_thread_loop_get_loop(a->loop), NULL, 0);
    if (!a->context) goto fail;
    a->core = pw_context_connect(a->context, NULL, 0);
    if (!a->core) goto fail;
    pw_core_add_listener(a->core, &a->core_hook, &core_events, a);
    struct pw_properties *p = properties("vinyl-tone.output");
    pw_properties_set(p, "target.object", target);
    pw_properties_set(p, "node.dont-fallback", "true");
    pw_properties_set(p, "node.dont-reconnect", "true");
    pw_properties_set(p, "node.passive", "true");
    pw_properties_set(p, "node.dont-move", "true");
    a->output = pw_stream_new(a->core, "Vinyl Tone Output", p);
    p = properties("vinyl-tone");
    pw_properties_set(p, PW_KEY_MEDIA_CLASS, "Audio/Sink");
    pw_properties_set(p, "priority.session", "1");
    a->sink = pw_stream_new(a->core, "Vinyl Tone", p);
    if (!a->sink || !a->output) goto fail;
    pw_stream_add_listener(a->sink, &a->sink_hook, &sink_events, a);
    pw_stream_add_listener(a->output, &a->output_hook, &output_events, a);
    uint8_t buf[1024];
    struct spa_pod_builder builder = SPA_POD_BUILDER_INIT(buf, sizeof buf);
    const struct spa_pod *fmt = spa_format_audio_raw_build(&builder, SPA_PARAM_EnumFormat,
        &SPA_AUDIO_INFO_RAW_INIT(.format=SPA_AUDIO_FORMAT_F32, .rate=48000,
                                 .channels=2, .position={SPA_AUDIO_CHANNEL_FL, SPA_AUDIO_CHANNEL_FR}));
    int flags = PW_STREAM_FLAG_AUTOCONNECT | PW_STREAM_FLAG_MAP_BUFFERS | PW_STREAM_FLAG_RT_PROCESS;
    if (pw_stream_connect(a->output, PW_DIRECTION_OUTPUT, PW_ID_ANY,
                          flags | PW_STREAM_FLAG_TRIGGER, &fmt, 1) < 0 ||
        pw_stream_connect(a->sink, PW_DIRECTION_INPUT, PW_ID_ANY, flags, &fmt, 1) < 0 ||
        pw_thread_loop_start(a->loop) < 0) goto fail;
    a->started = true;
    return a;
fail:
    audio_close(a);
    return NULL;
}

void audio_close(Audio *a) {
    if (!a) return;
    if (a->started) pw_thread_loop_stop(a->loop);
    if (a->sink) pw_stream_destroy(a->sink);
    if (a->output) pw_stream_destroy(a->output);
    if (a->core) pw_core_disconnect(a->core);
    if (a->context) pw_context_destroy(a->context);
    if (a->loop) pw_thread_loop_destroy(a->loop);
    vinyl_destroy(a->dsp);
    free(a);
    pw_deinit();
}

int audio_status(Audio *a) {
    if (!a || atomic_load(&a->failed)) return -1;
    int s = atomic_load(&a->input_state), o = atomic_load(&a->output_state);
    if (s < 0 || o < 0) return -1;
    if (s < PW_STREAM_STATE_PAUSED || o < PW_STREAM_STATE_PAUSED) return 0;
    return s == PW_STREAM_STATE_STREAMING && o == PW_STREAM_STATE_STREAMING ? 2 : 1;
}

void audio_set(Audio *a, bool enabled, int profile, float color, float noise,
               const VinylEQBand *bands, unsigned tube, float drive) {
    if (!a) return;
    vinyl_configure(a->dsp, profile, color, noise, bands, bands ? 5 : 0, tube, drive);
    atomic_store(&a->enabled, enabled);
}

void audio_peaks(Audio *a, float peaks[4]) {
    for (int i = 0; i < 4; i++) peaks[i] = a ? atomic_exchange(&a->peaks[i], 0) : 0;
}
