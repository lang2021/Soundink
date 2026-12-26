#include "WhisperBridge.h"
#include <whisper.h>
#include <ggml-backend.h>
#include <dispatch/dispatch.h>

struct whisper_context *sc_load(const char *path) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        ggml_backend_load_all();
    });
    if (ggml_backend_dev_by_type(GGML_BACKEND_DEVICE_TYPE_CPU) == NULL) return NULL;
    struct whisper_context_params params = whisper_context_default_params();
    return whisper_init_from_file_with_params(path, params);
}

void sc_free(struct whisper_context *context) {
    whisper_free(context);
}

int sc_decode(struct whisper_context *context, const float *samples, int count) {
    struct whisper_full_params params = whisper_full_default_params(WHISPER_SAMPLING_GREEDY);
    params.language = "zh";
    params.initial_prompt = "今天我想记录一下我的工作和生活。";
    params.no_context = true;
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

int64_t sc_end_sample(struct whisper_context *context, int segment) {
    return whisper_full_get_segment_t1(context, segment) * (WHISPER_SAMPLE_RATE / 100);
}
