#pragma once
#include <stdint.h>

struct whisper_context;
struct whisper_context *sc_load(const char *path);
void sc_free(struct whisper_context *context);
int sc_decode(struct whisper_context *context, const float *samples, int count);
const char *sc_text(struct whisper_context *context, int segment);
int64_t sc_end_sample(struct whisper_context *context, int segment);
