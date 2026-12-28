// Feed known numerical arrays directly into the audio callbacks. No audio devices.
#include "../Windows/MixCore.c"
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include <limits.h>

typedef struct { UInt32 count; AudioBuffer data[2]; } StereoList;

int main(void) {
    PlanetMix mix = {0};
    resetMix(&mix, 65);
    mix.input = 9;
    assert(!planetMixStart(1,1,48000,100) && !planetMixStart(0,8,48000,100));
    assert(!planetMixStart(1,2,NAN,100) && !planetMixStart(3,4,0,50));
    float interleaved[512], l[256], r[256];
    for (unsigned i=0; i<256; ++i) {
        interleaved[2*i] = 0.6f; interleaved[2*i+1] = -0.75f;
    }
    StereoList input = {1,{{2, sizeof(interleaved), interleaved},{0,0,NULL}}};
    StereoList output = {2,{{1,sizeof(l),l},{1,sizeof(r),r}}};
    AudioBufferList *in = (AudioBufferList *)&input;
    AudioBufferList *out = (AudioBufferList *)&output;
    AudioUnitRenderActionFlags flags = 0;
    atomic_store(&mix.writeAt, UINT_MAX-123);
    atomic_store(&mix.readAt, UINT_MAX-123);
    for (int i=0; i<500; ++i) {
        assert(mixSource(9,NULL,in,NULL,NULL,NULL,&mix)==0);
        assert(planetMixPeak(&mix)==75);
        assert(mixSink(&mix,&flags,NULL,0,256,out)==0);
        for (int j=0; j<256; ++j) {
            assert(fabsf(l[j] - 0.39f)<0.0001f && fabsf(r[j] + 0.4875f)<0.0001f);
        }
    }
    assert(planetMixInput(&mix)==500 && planetMixOutput(&mix)==500 && !planetMixErrors(&mix));
    mixSink(&mix,&flags,NULL,0,256,out);
    assert(flags & kAudioUnitRenderAction_OutputIsSilence);
    for (int j=0; j<256; ++j) assert(l[j]==0 && r[j]==0);
    float a[256]={0}, b[256]={0};
    a[0]=NAN; b[0]=INFINITY; a[45]=4; b[45]=-3;
    StereoList split = {2,{{1,sizeof(a),a},{1,sizeof(b),b}}};
    in=(AudioBufferList *)&split;
    planetMixGain(&mix,101);
    mixSource(9,NULL,in,NULL,NULL,NULL,&mix);
    mixSink(&mix,&flags,NULL,0,256,out);
    assert(l[0]==0 && r[0]==0 && l[45]>0.8f && l[45]<1);
    mixSource(9,NULL,in,NULL,NULL,NULL,&mix);
    mixSink(&mix,&flags,NULL,0,256,out);
    assert(l[45]==1 && r[45]==-1);
    planetMixGain(&mix,-4);
    mixSource(9,NULL,in,NULL,NULL,NULL,&mix);
    mixSink(&mix,&flags,NULL,0,256,out);
    assert(l[45]==0 && r[45]==0);
    for (int i=0; i<17; ++i) mixSource(9,NULL,in,NULL,NULL,NULL,&mix);
    assert(planetMixErrors(&mix)==1);
    mixSource(8,NULL,in,NULL,NULL,NULL,&mix);
    mixSource(9,NULL,NULL,NULL,NULL,NULL,&mix);
    split.data[1].mDataByteSize=5;
    mixSource(9,NULL,in,NULL,NULL,NULL,&mix);
    assert(mixSink(&mix,&flags,NULL,0,maxSlice+1,out)!=noErr);
    assert(mixSink(&mix,&flags,NULL,0,257,out)!=noErr);
    assert(planetMixErrors(&mix)==6);
    atomic_store(&mix.closed,true);
    flags=0;
    mixSink(&mix,&flags,NULL,0,256,out);
    assert(flags & kAudioUnitRenderAction_OutputIsSilence);
    puts("PASS Mixer DSP: 128000 stereo frames, overflow, wrap, planar, mute, ramp, invalid input and shutdown");
    return 0;
}
