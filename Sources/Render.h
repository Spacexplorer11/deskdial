#pragma once
#include <CoreAudio/CoreAudio.h>
#include <stdint.h>

// The audio callback and the state it shares with the app. Written in C so nothing on the
// real-time thread can allocate, lock or call into the Swift runtime.
typedef struct RenderState RenderState;

RenderState *_Nonnull RenderCreate(void);
/// Call only while no callback is running.
void RenderConfigure(RenderState *_Nonnull state, double sampleRate);
/// Safe from any thread. The callback ramps to the new gain.
void RenderSetGain(RenderState *_Nonnull state, float gain);
uint64_t RenderCallbackCount(RenderState *_Nonnull state);
/// Host time of the last buffer that contained sound, or of the last RenderConfigure.
uint64_t RenderLastSound(RenderState *_Nonnull state);

OSStatus RenderIOProc(AudioObjectID device, const AudioTimeStamp *_Nonnull now,
                      const AudioBufferList *_Nonnull input, const AudioTimeStamp *_Nonnull inputTime,
                      AudioBufferList *_Nonnull output, const AudioTimeStamp *_Nonnull outputTime,
                      void *_Nullable clientData);
