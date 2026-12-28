#define __STDC_WANT_LIB_EXT1__ 1
#include <string.h>
#include "MixCore.h"
#include <CoreAudio/CoreAudio.h>
#include <AudioToolbox/AudioToolbox.h>
#include <math.h>
#include <stdbool.h>
#include <stdatomic.h>
#include <stdlib.h>

// Single private tap as producer. Fixed output-only AUHAL as consumer. Neither
// realtime path allocates, waits on a lock or calls into Swift / Objective-C.
enum { sampleCapacity = 4096, maxSlice = 2048 };
_Static_assert(ATOMIC_INT_LOCK_FREE == 2, "Audio path requires lock-free 32-bit atomics");
struct PlanetMix {
    AudioObjectID input;
    AudioDeviceIOProcID token;
    AudioUnit output;
    bool startedInput;
    bool initialized;
    bool startedOutput;
    atomic_uint writeAt, readAt, volume, peak, inputTicks, outputTicks, errors;
    atomic_bool closed;
    float currentGain;
    float samples[sampleCapacity][2];
};

static float safeSample(float value) {
    return isfinite(value) ? fminf(1, fmaxf(-1, value)) : 0;
}
static void resetMix(PlanetMix *m, int gain) {
    atomic_init(&m->closed, false);
    atomic_init(&m->writeAt, 0);
    atomic_init(&m->readAt, 0);
    atomic_init(&m->volume, 0);
    atomic_init(&m->peak, 0);
    atomic_init(&m->inputTicks, 0);
    atomic_init(&m->outputTicks, 0);
    atomic_init(&m->errors, 0);
    planetMixGain(m, gain);
    m->currentGain = (float)atomic_load(&m->volume) / 100;
}
static void fault(PlanetMix *m) {
    atomic_fetch_add_explicit(&m->errors, 1, memory_order_relaxed);
}

static OSStatus mixSource(AudioObjectID device, const AudioTimeStamp *now, const AudioBufferList *in,
                          const AudioTimeStamp *inTime, AudioBufferList *out,
                          const AudioTimeStamp *outTime, void *client) {
    (void)now; (void)inTime; (void)out; (void)outTime;
    PlanetMix *m = client;
    if (atomic_load_explicit(&m->closed, memory_order_relaxed)) return noErr;
    if (device != m->input || !in || (in->mNumberBuffers != 1 && in->mNumberBuffers != 2)) {
        fault(m); return noErr;
    }
    const AudioBuffer *a = &in->mBuffers[0];
    const unsigned stride = in->mNumberBuffers == 1 ? 2 : 1;
    const AudioBuffer *b = stride == 1 ? &in->mBuffers[1] : a;
    if (a->mNumberChannels != stride || b->mNumberChannels != stride ||
        !a->mData || !b->mData || a->mDataByteSize != b->mDataByteSize ||
        a->mDataByteSize % (stride * sizeof(float))) { fault(m); return noErr; }
    const unsigned n = a->mDataByteSize / (stride * sizeof(float));
    const unsigned write = atomic_load_explicit(&m->writeAt, memory_order_relaxed);
    const unsigned used = write - atomic_load_explicit(&m->readAt, memory_order_acquire);
    if (!n || n > maxSlice || used > sampleCapacity - n) { fault(m); return noErr; }
    const float *left = a->mData;
    const float *right = (const float *)b->mData + (stride - 1);
    float peak = 0;
    for (unsigned i = 0; i < n; ++i) {
        float *sample = m->samples[(write + i) % sampleCapacity];
        sample[0] = safeSample(left[i*stride]);
        sample[1] = safeSample(right[i*stride]);
        peak = fmaxf(peak, fmaxf(fabsf(sample[0]), fabsf(sample[1])));
    }
    atomic_store_explicit(&m->peak, (unsigned)(100 * peak), memory_order_relaxed);
    atomic_store_explicit(&m->writeAt, write + n, memory_order_release);
    atomic_fetch_add_explicit(&m->inputTicks, 1, memory_order_relaxed);
    return noErr;
}

static OSStatus mixSink(void *client, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *time,
                        UInt32 bus, UInt32 n, AudioBufferList *out) {
    (void)time; (void)bus;
    PlanetMix *m = client;
    if (!out || out->mNumberBuffers != 2 || n > maxSlice) { fault(m); return kAudio_ParamError; }
    for (unsigned i = 0; i < 2; ++i) {
        const AudioBuffer *b = &out->mBuffers[i];
        if (!b->mData || b->mNumberChannels != 1 || b->mDataByteSize < n * sizeof(float)) {
            fault(m); return kAudio_ParamError;
        }
    }
    float *left = out->mBuffers[0].mData, *right = out->mBuffers[1].mData;
    const unsigned read = atomic_load_explicit(&m->readAt, memory_order_relaxed);
    const unsigned available = atomic_load_explicit(&m->writeAt, memory_order_acquire) - read;
    const bool closed = atomic_load_explicit(&m->closed, memory_order_relaxed);
    const unsigned amount = (closed || available > sampleCapacity) ? 0 : (n < available ? n : available);
    const float goal = (float)atomic_load_explicit(&m->volume, memory_order_relaxed) / 100;
    float current = goal == 0 ? 0 : m->currentGain;
    for (unsigned i = 0; i < amount; ++i) {
        float *sample = m->samples[(read + i) % sampleCapacity];
        current += fmaxf(-0.005f, fminf(0.005f, goal - current));
        left[i] = sample[0] * current;
        right[i] = sample[1] * current;
        sample[0] = sample[1] = 0;
    }
    m->currentGain = current;
    for (unsigned i = amount; i < n; ++i) left[i] = right[i] = 0;
    if (!amount && flags) *flags |= kAudioUnitRenderAction_OutputIsSilence;
    atomic_store_explicit(&m->readAt, read + amount, memory_order_release);
    atomic_fetch_add_explicit(&m->outputTicks, 1, memory_order_relaxed);
    return noErr;
}

void planetMixGain(PlanetMix *m, int percent) {
    if (m) atomic_store_explicit(&m->volume, percent < 0 ? 0 : percent > 100 ? 100 : percent, memory_order_relaxed);
}
uint32_t planetMixPeak(PlanetMix *m) { return m ? atomic_load(&m->peak) : 0; }
uint32_t planetMixInput(PlanetMix *m) { return m ? atomic_load(&m->inputTicks) : 0; }
uint32_t planetMixOutput(PlanetMix *m) { return m ? atomic_load(&m->outputTicks) : 0; }
uint32_t planetMixErrors(PlanetMix *m) { return m ? atomic_load(&m->errors) : 0; }

void planetMixStop(PlanetMix *m) {
    if (!m) return;
    atomic_store(&m->closed, true);
    if (m->startedInput) AudioDeviceStop(m->input, m->token);
    if (m->startedOutput) AudioOutputUnitStop(m->output);
    bool disposed = !m->token || AudioDeviceDestroyIOProcID(m->input, m->token) == noErr;
    if (m->initialized) AudioUnitUninitialize(m->output);
    if (m->output && AudioComponentInstanceDispose(m->output) != noErr) disposed = false;
    // A failed teardown must never leave a callback referencing freed storage.
    if (disposed) {
        memset_s(m, sizeof(*m), 0, sizeof(*m));
        free(m);
    }
}

PlanetMix *planetMixStart(uint32_t input, uint32_t output, double sampleRate, int initialPercent) {
    if (!input || !output || input == output || !isfinite(sampleRate) || sampleRate < 44100 || sampleRate > 96000)
        return NULL;
    PlanetMix *m = calloc(1, sizeof(*m));
    if (!m) return NULL;
    resetMix(m, initialPercent);
    m->input = input;
    AudioComponentDescription type = { kAudioUnitType_Output, kAudioUnitSubType_HALOutput,
        kAudioUnitManufacturer_Apple, 0, 0 };
    AudioComponent component = AudioComponentFindNext(NULL, &type);
    if (!component || AudioComponentInstanceNew(component, &m->output) != noErr) goto failed;
    UInt32 enabled = 1, disabled = 0;
    if (AudioUnitSetProperty(m->output, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, 1,
                             &disabled, sizeof(disabled)) != noErr ||
        AudioUnitSetProperty(m->output, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, 0,
                             &enabled, sizeof(enabled)) != noErr ||
        AudioUnitSetProperty(m->output, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                             &output, sizeof(output)) != noErr) goto failed;
    AudioStreamBasicDescription fmt = {
        .mSampleRate = sampleRate, .mFormatID = kAudioFormatLinearPCM,
        .mFormatFlags = kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved,
        .mBytesPerPacket = 4, .mFramesPerPacket = 1, .mBytesPerFrame = 4,
        .mChannelsPerFrame = 2, .mBitsPerChannel = 32
    };
    AURenderCallbackStruct cb = {mixSink, m};
    if (AudioUnitSetProperty(m->output, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input,
                  0, &fmt, sizeof(fmt)) != noErr ||
        AudioUnitSetProperty(m->output, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input,
                  0, &cb, sizeof(cb)) != noErr || AudioUnitInitialize(m->output) != noErr) goto failed;
    m->initialized = true;
    if (AudioDeviceCreateIOProcID(input, mixSource, m, &m->token) != noErr) goto failed;
    if (AudioOutputUnitStart(m->output) != noErr) goto failed;
    m->startedOutput = true;
    if (AudioDeviceStart(input, m->token) != noErr) goto failed;
    m->startedInput = true;
    return m;
failed:
    planetMixStop(m);
    return NULL;
}
