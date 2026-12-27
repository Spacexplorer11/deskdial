#include "Render.h"
#include <mach/mach_time.h>
#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

static const float kSoundThreshold = 0.0001f;

struct RenderState {
    _Atomic float target;
    _Atomic uint64_t callbacks;
    _Atomic uint64_t lastSound;
    // Owned by the callback while it runs.
    float gain;
    float rampCoefficient;
};

RenderState *RenderCreate(void) {
    RenderState *state = calloc(1, sizeof(RenderState));
    if (!state) abort();
    RenderConfigure(state, 48000);
    return state;
}

void RenderConfigure(RenderState *state, double sampleRate) {
    if (!(sampleRate > 0)) sampleRate = 48000;
    // 20 ms smoothing, so volume changes don't click.
    state->rampCoefficient = (float)(1 - exp(-1 / (sampleRate * 0.020)));
    state->gain = atomic_load(&state->target);
    atomic_store(&state->lastSound, mach_absolute_time());
}

void RenderSetGain(RenderState *state, float gain) {
    atomic_store_explicit(&state->target, gain, memory_order_relaxed);
}

uint64_t RenderCallbackCount(RenderState *state) {
    return atomic_load_explicit(&state->callbacks, memory_order_relaxed);
}

uint64_t RenderLastSound(RenderState *state) {
    return atomic_load_explicit(&state->lastSound, memory_order_relaxed);
}

OSStatus RenderIOProc(AudioObjectID device, const AudioTimeStamp *now, const AudioBufferList *input,
                      const AudioTimeStamp *inputTime, AudioBufferList *output,
                      const AudioTimeStamp *outputTime, void *clientData) {
    RenderState *state = clientData;
    atomic_fetch_add_explicit(&state->callbacks, 1, memory_order_relaxed);
    for (UInt32 b = 0; b < output->mNumberBuffers; b++) {
        if (output->mBuffers[b].mData) memset(output->mBuffers[b].mData, 0, output->mBuffers[b].mDataByteSize);
    }
    if (input->mNumberBuffers == 0) return noErr;

    // The tap is the last input; any earlier ones are the device's own inputs.
    const AudioBuffer *source = &input->mBuffers[input->mNumberBuffers - 1];
    const float *in = source->mData;
    const UInt32 inChannels = source->mNumberChannels;
    if (!in || inChannels == 0) return noErr;
    const UInt32 inFrames = source->mDataByteSize / sizeof(float) / inChannels;

    const float target = atomic_load_explicit(&state->target, memory_order_relaxed);
    const float startGain = state->gain;
    float endGain = startGain;
    float peak = 0;
    for (UInt32 i = 0; i < inFrames * inChannels; i++) {
        const float level = fabsf(in[i]);
        if (level > peak) peak = level;
    }

    UInt32 firstChannel = 0;
    for (UInt32 b = 0; b < output->mNumberBuffers; b++) {
        float *out = output->mBuffers[b].mData;
        const UInt32 channels = output->mBuffers[b].mNumberChannels;
        if (out && channels > 0) {
            UInt32 frames = output->mBuffers[b].mDataByteSize / sizeof(float) / channels;
            if (frames > inFrames) frames = inFrames;
            // Every buffer replays the same ramp, so left and right never drift apart.
            float gain = startGain;
            for (UInt32 f = 0; f < frames; f++) {
                const float next = gain + (target - gain) * state->rampCoefficient;
                gain = (next == gain || fabsf(target - next) < 1e-6f) ? target : next;
                for (UInt32 c = 0; c < channels; c++) {
                    const UInt32 channel = firstChannel + c;
                    if (channel < inChannels) out[f * channels + c] = in[f * inChannels + channel] * gain;
                }
            }
            endGain = gain;
        }
        firstChannel += channels;
    }
    state->gain = endGain;
    if (peak > kSoundThreshold) {
        atomic_store_explicit(&state->lastSound, mach_absolute_time(), memory_order_relaxed);
    }
    return noErr;
}
