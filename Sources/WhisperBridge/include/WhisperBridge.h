#pragma once
#include <stdint.h>

struct whisper_context;
struct whisper_context *sc_load(const char *path);
void sc_free(struct whisper_context *context);
int sc_decode(struct whisper_context *context, const float *samples, int count, const char *language);
const char *sc_language(struct whisper_context *context);
float sc_first_token_confidence(struct whisper_context *context);
struct whisper_vad_context;
struct whisper_vad_context *sc_vad_load(const char *path);
void sc_vad_free(struct whisper_vad_context *vad);
float sc_vad_score(struct whisper_vad_context *vad, const float *samples, int count);
const char *sc_text(struct whisper_context *context, int segment);
