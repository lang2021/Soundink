#include <stdio.h>
#include "WhisperBridge.h"
#include <whisper.h>
#include <ggml-backend.h>
#include <dispatch/dispatch.h>

static void quiet_log(enum ggml_log_level level, const char *text, void *data) {
    if (level == GGML_LOG_LEVEL_ERROR) fputs(text, stderr);
}

static int prepare_backends(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        whisper_log_set(quiet_log, NULL);
        ggml_backend_load_all();
    });
    return ggml_backend_dev_by_type(GGML_BACKEND_DEVICE_TYPE_CPU) != NULL;
}

struct whisper_vad_context *sc_vad_load(const char *path) {
    if (!prepare_backends()) return NULL;
    struct whisper_vad_context_params params = whisper_vad_default_context_params();
    params.use_gpu = false;
    params.n_threads = 1;
    return whisper_vad_init_from_file_with_params(path, params);
}

void sc_vad_free(struct whisper_vad_context *vad) {
    whisper_vad_free(vad);
}

float sc_vad_score(struct whisper_vad_context *vad, const float *samples, int count) {
    if (!whisper_vad_detect_speech_no_reset(vad, samples, count)) return -1;
    return whisper_vad_probs(vad)[0];
}

struct whisper_context *sc_load(const char *path) {
    if (!prepare_backends()) return NULL;
    struct whisper_context_params params = whisper_context_default_params();
    return whisper_init_from_file_with_params(path, params);
}

void sc_free(struct whisper_context *context) {
    whisper_free(context);
}

int sc_decode(struct whisper_context *context, const float *samples, int count, const char *language) {
    struct whisper_full_params params = whisper_full_default_params(WHISPER_SAMPLING_GREEDY);
    params.language = language;
    params.no_context = true;
    params.translate = false;
    params.print_progress = false;
    params.print_timestamps = false;
    params.print_realtime = false;
    params.print_special = false;
    params.temperature_inc = 0;
    params.suppress_nst = true;
    if (whisper_full(context, params, samples, count) != 0) return -1;
    return whisper_full_n_segments(context);
}

const char *sc_text(struct whisper_context *context, int segment) {
    return whisper_full_get_segment_text(context, segment);
}

const char *sc_language(struct whisper_context *context) {
    return whisper_lang_str(whisper_full_lang_id(context));
}

float sc_first_token_confidence(struct whisper_context *context) {
    if (whisper_full_n_segments(context) == 0) return 0;
    for (int i = 0; i < whisper_full_n_tokens(context, 0); ++i) {
        if (whisper_full_get_token_id(context, 0, i) < whisper_token_eot(context)) {
            return whisper_full_get_token_p(context, 0, i);
        }
    }
    return 0;
}
