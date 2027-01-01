#ifndef SPEAKY_CLEANUP_H
#define SPEAKY_CLEANUP_H

#ifdef __cplusplus
extern "C" {
#endif

typedef struct SpeakyT5Model SpeakyT5Model;
typedef struct SpeakyMoonshineModel SpeakyMoonshineModel;

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

// Cleans English grammar/spelling using offline Harper rules.
// Caller must free returned string with speaky_cleanup_free_str().
char *speaky_harper_cleanup(const char *text);

// Cleans English grammar/spelling while preserving custom vocabulary words/names
// supplied as a newline- or comma-separated UTF-8 string.
char *speaky_harper_cleanup_with_vocab(const char *text, const char *vocab_terms);

// Returns true if word (or its lowercase form) is in Harper's curated English dictionary.
bool speaky_is_english_word(const char *word);

// Loads T5-Efficient-Tiny quantized ONNX model from a directory containing
// encoder_model_quant.onnx, init_decoder_quant.onnx, and tokenizer.json.
// Returns NULL if loading fails.
SpeakyT5Model *speaky_t5_load(const char *model_dir);

// Cleans text using the loaded T5 model.
// Caller must free returned string with speaky_cleanup_free_str().
char *speaky_t5_cleanup(const SpeakyT5Model *model, const char *text);

void speaky_t5_free(SpeakyT5Model *model);
void speaky_cleanup_free_str(char *s);

SpeakyMoonshineModel *speaky_moonshine_load(const char *model_dir);
char *speaky_moonshine_transcribe(const SpeakyMoonshineModel *model, const float *samples, size_t n_samples);
// Same as speaky_moonshine_transcribe, with beam search instead of greedy decoding.
// beam <= 1 behaves exactly like speaky_moonshine_transcribe.
char *speaky_moonshine_transcribe_beam(const SpeakyMoonshineModel *model, const float *samples, size_t n_samples, uint32_t beam);
void speaky_moonshine_free(SpeakyMoonshineModel *model);

#ifdef __cplusplus
}
#endif

#endif // SPEAKY_CLEANUP_H
