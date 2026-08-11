#include "AudioDecoder.h"

#include <limits.h>
#include <stdlib.h>
#include <string.h>

// miniaudio's Vorbis backend is provided by stb_vorbis. Both implementations
// live in this translation unit so Swift only sees the small C ABI above.
#include "../miniaudio/stb_vorbis.c"
#define MINIAUDIO_IMPLEMENTATION
#include "../miniaudio/miniaudio.h"

static int ODTXSizeMultiplicationWouldOverflow(size_t lhs, size_t rhs)
{
    return rhs != 0 && lhs > SIZE_MAX / rhs;
}

void ODTXFreePCMBuffer(ODTXPCMBuffer *buffer)
{
    if (buffer == NULL) {
        return;
    }

    free(buffer->data);
    memset(buffer, 0, sizeof(*buffer));
}

int32_t ODTXDecodeOGG(const void *encodedData, size_t encodedByteCount, ODTXPCMBuffer *outBuffer)
{
    ma_decoder decoder;
    ma_decoder_config config;
    ma_result result;
    ma_format format;
    ma_uint32 channels;
    ma_uint32 sampleRate;
    ma_uint64 totalFrames = 0;
    float *pcm = NULL;
    size_t capacityInFrames = 0;
    size_t sampleCount;
    size_t byteCount;
    const size_t framesPerBlock = 4096;

    if (outBuffer == NULL || encodedData == NULL || encodedByteCount == 0) {
        return ODTXAudioDecodeInvalidArgument;
    }
    if (encodedByteCount > INT_MAX) {
        return ODTXAudioDecodeInputTooLarge;
    }

    memset(outBuffer, 0, sizeof(*outBuffer));

    config = ma_decoder_config_init(ma_format_f32, 0, 0);
    config.encodingFormat = ma_encoding_format_vorbis;
    result = ma_decoder_init_memory(encodedData, encodedByteCount, &config, &decoder);
    if (result != MA_SUCCESS) {
        return ODTXAudioDecodeInitializationFailed;
    }

    result = ma_decoder_get_data_format(&decoder, &format, &channels, &sampleRate, NULL, 0);
    if (result != MA_SUCCESS || format != ma_format_f32 || channels == 0 || sampleRate == 0) {
        ma_decoder_uninit(&decoder);
        return ODTXAudioDecodeUnsupportedFormat;
    }

    for (;;) {
        ma_uint64 framesRead = 0;
        size_t requiredFrames;
        float *newPCM;

        if (totalFrames > SIZE_MAX - framesPerBlock) {
            ma_decoder_uninit(&decoder);
            free(pcm);
            return ODTXAudioDecodeInputTooLarge;
        }
        requiredFrames = (size_t)totalFrames + framesPerBlock;

        if (requiredFrames > capacityInFrames) {
            size_t newCapacity = capacityInFrames == 0 ? framesPerBlock : capacityInFrames;
            while (newCapacity < requiredFrames) {
                if (newCapacity > SIZE_MAX / 2) {
                    newCapacity = requiredFrames;
                    break;
                }
                newCapacity *= 2;
            }
            if (ODTXSizeMultiplicationWouldOverflow(newCapacity, channels) ||
                ODTXSizeMultiplicationWouldOverflow(newCapacity * channels, sizeof(float))) {
                ma_decoder_uninit(&decoder);
                free(pcm);
                return ODTXAudioDecodeInputTooLarge;
            }
            newPCM = (float *)realloc(pcm, newCapacity * channels * sizeof(float));
            if (newPCM == NULL) {
                ma_decoder_uninit(&decoder);
                free(pcm);
                return ODTXAudioDecodeOutOfMemory;
            }
            pcm = newPCM;
            capacityInFrames = newCapacity;
        }

        result = ma_decoder_read_pcm_frames(
            &decoder,
            pcm + ((size_t)totalFrames * channels),
            framesPerBlock,
            &framesRead);
        if (result != MA_SUCCESS && result != MA_AT_END) {
            ma_decoder_uninit(&decoder);
            free(pcm);
            return ODTXAudioDecodeFailed;
        }

        totalFrames += framesRead;
        if (framesRead < framesPerBlock || result == MA_AT_END) {
            break;
        }
    }

    ma_decoder_uninit(&decoder);

    if (totalFrames == 0) {
        free(pcm);
        return ODTXAudioDecodeFailed;
    }
    if (ODTXSizeMultiplicationWouldOverflow((size_t)totalFrames, channels) ||
        ODTXSizeMultiplicationWouldOverflow((size_t)totalFrames * channels, sizeof(float))) {
        free(pcm);
        return ODTXAudioDecodeInputTooLarge;
    }

    sampleCount = (size_t)totalFrames * channels;
    byteCount = sampleCount * sizeof(float);
    outBuffer->data = pcm;
    outBuffer->dataByteCount = byteCount;
    outBuffer->frameCount = totalFrames;
    outBuffer->sampleRate = sampleRate;
    outBuffer->channels = channels;
    return ODTXAudioDecodeSuccess;
}
