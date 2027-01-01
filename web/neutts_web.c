/* A small C layer over NeuTTS's C API for JavaScript (Emscripten): plain ints and pointers only.
 * The model files, voices and the text front-end's data are files in Emscripten's in-memory file
 * system, written there by the JavaScript side before these calls. */
#include <emscripten/emscripten.h>
#include <stdint.h>
#include <stdlib.h>

#include "neutts.h"

#ifdef __cplusplus
extern "C" {   // em++ compiles this file as C++: keep the exported names plain
#endif

static neutts_model * g_model;

EMSCRIPTEN_KEEPALIVE const char * web_last_error(void) { return neutts_last_error(); }
EMSCRIPTEN_KEEPALIVE const char * web_version(void) { return neutts_version(); }

/* 0 on success, else a neutts_status (see web_last_error). */
EMSCRIPTEN_KEEPALIVE int web_open(const char * backbone, const char * decoder, const char * data_dir, int threads) {
    if (g_model) {
        neutts_model_close(g_model);
        g_model = NULL;
    }
    neutts_options o = neutts_options_default();
    o.n_threads = threads;
    o.data_dir = data_dir;
    o.neural_engine = NEUTTS_NEURAL_ENGINE_OFF;
    o.telemetry = 0;
    return (int) neutts_model_open(backbone, decoder, &o, &g_model);
}

/* A voice handle, or 0 (see web_last_error). */
EMSCRIPTEN_KEEPALIVE neutts_voice * web_voice_open(const char * path, const char * transcript, const char * lang) {
    neutts_voice * v = NULL;
    if (neutts_voice_open(g_model, path, transcript, lang, &v) != NEUTTS_OK) return NULL;
    return v;
}

EMSCRIPTEN_KEEPALIVE void web_voice_close(neutts_voice * v) { neutts_voice_close(v); }

/* An audio handle, or 0 (see web_last_error). Samples: web_audio_samples / web_audio_count. 24 kHz mono. */
EMSCRIPTEN_KEEPALIVE neutts_audio * web_synth(neutts_voice * v, const char * text, const char * lang, uint32_t seed) {
    neutts_audio * a = NULL;
    if (neutts_synthesize(g_model, v, text, lang, seed, &a) != NEUTTS_OK) return NULL;
    return a;
}

EMSCRIPTEN_KEEPALIVE const float * web_audio_samples(neutts_audio * a) {
    size_t n = 0;
    return neutts_audio_samples(a, &n);
}

EMSCRIPTEN_KEEPALIVE int web_audio_count(neutts_audio * a) {
    size_t n = 0;
    neutts_audio_samples(a, &n);
    return (int) n;
}

EMSCRIPTEN_KEEPALIVE int web_audio_cut_short(neutts_audio * a) { return neutts_audio_cut_short(a); }
EMSCRIPTEN_KEEPALIVE void web_audio_free(neutts_audio * a) { neutts_audio_free(a); }

/* Clone: writes out_path (.mtv). Returns -1 on failure (see web_last_error), else the NEUTTS_VOICE_WARN_* bits. */
EMSCRIPTEN_KEEPALIVE int web_voice_create(const char * encoder, const float * samples, int n, int sample_rate,
                                          const char * transcript, const char * lang, const char * out_path) {
    uint32_t warnings = 0;
    if (neutts_voice_create_ex(g_model, encoder, samples, (size_t) n, sample_rate, transcript, lang, out_path,
                               &warnings) != NEUTTS_OK)
        return -1;
    return (int) warnings;
}

#ifdef __cplusplus
}
#endif
