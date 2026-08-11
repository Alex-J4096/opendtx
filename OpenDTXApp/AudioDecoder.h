#ifndef OPENDTX_AUDIO_DECODER_H
#define OPENDTX_AUDIO_DECODER_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    void *data;
    size_t dataByteCount;
    uint64_t frameCount;
    uint32_t sampleRate;
    uint32_t channels;
} ODTXPCMBuffer;

typedef enum {
    ODTXAudioDecodeSuccess = 0,
    ODTXAudioDecodeInvalidArgument = -1,
    ODTXAudioDecodeInputTooLarge = -2,
    ODTXAudioDecodeOutOfMemory = -3,
    ODTXAudioDecodeInitializationFailed = -4,
    ODTXAudioDecodeUnsupportedFormat = -5,
    ODTXAudioDecodeFailed = -6
} ODTXAudioDecodeResult;

int32_t ODTXDecodeOGG(const void *encodedData, size_t encodedByteCount, ODTXPCMBuffer *outBuffer);
void ODTXFreePCMBuffer(ODTXPCMBuffer *buffer);

#ifdef __cplusplus
}
#endif

#endif
