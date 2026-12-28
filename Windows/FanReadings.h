#pragma once
#include <IOKit/IOKitLib.h>
#include <stdint.h>
#include <string.h>
#include <math.h>

// Read-only, optional, local telemetry in YSKlanet Windows. The AppleSMC
// layout isn't a stable public sensor API. Reject unknown layouts. Never
// open a privileged connection, enumerate keys or send a write request.
typedef struct {
    uint32_t key;
    uint8_t reserved[24];
    uint32_t length;
    uint32_t format;
    uint8_t attributes[4];
    uint8_t result;
    uint8_t state;
    uint8_t operation;
    uint8_t pad[5];
    uint8_t value[32];
} YSKFanPacket;
_Static_assert(sizeof(YSKFanPacket)==80, "Unknown packet size");
_Static_assert(offsetof(YSKFanPacket,operation)==42 && offsetof(YSKFanPacket,value)==48, "Unknown packet offsets");

static inline int planetRPMValue(const uint8_t *raw, uint32_t size, uint32_t format, int32_t *rpm) {
    if (!raw || !rpm) return 0;
    float value = 0;
    if (size==4 && (format==0x666c7420u || format==0x666c7400u)) { // flt
        memcpy(&value,raw,4);
    } else if (size==2 && format==0x66706532u) { // fpe2
        value=(float)((uint16_t)raw[0]*256u+(uint16_t)raw[1])/4.0f;
    } else return 0;
    if (!isfinite(value) || value<0 || value>16000) return 0;
    *rpm=(int32_t)(value+0.5f);
    return 1;
}

// Fixed sensor addresses. slot 0 = installed count, 1...6 = readings
// of the two fan assemblies. No names or binary payloads accepted.
static inline int planetFanSample(io_connect_t channel, unsigned slot, int32_t *answer) {
    static const uint32_t allowed[]={
        0x464e756du,                         // FNum
        0x46304163u,0x46304d6eu,0x46304d78u, // F0Ac F0Mn F0Mx
        0x46314163u,0x46314d6eu,0x46314d78u  // F1Ac F1Mn F1Mx
    };
    if (!answer || slot>=sizeof(allowed)/sizeof(allowed[0]) || !channel) return 0;
    YSKFanPacket request={0}, meta={0}, reply={0};
    request.key=allowed[slot];
    request.operation=9; // description only
    size_t bytes=sizeof(meta);
    if (IOConnectCallStructMethod(channel,2,&request,sizeof(request),&meta,&bytes)!=KERN_SUCCESS ||
        bytes!=sizeof(meta) || meta.result!=0 || meta.state!=0) return 0;
    if (slot==0) {
        if (meta.length!=1 || (meta.format!=0x75693820u && meta.format!=0x75693800u)) return 0;
    } else {
        const int fixed=meta.length==2 && meta.format==0x66706532u;
        const int floating=meta.length==4 && (meta.format==0x666c7420u || meta.format==0x666c7400u);
        if (!fixed && !floating) return 0;
    }
    request.length=meta.length;
    request.operation=5; // read bytes only
    bytes=sizeof(reply);
    if (IOConnectCallStructMethod(channel,2,&request,sizeof(request),&reply,&bytes)!=KERN_SUCCESS ||
        bytes!=sizeof(reply) || reply.result!=0 || reply.state!=0) return 0;
    if (slot==0) {
        if (reply.value[0]>2) return 0;
        *answer=reply.value[0];
        return 1;
    }
    return planetRPMValue(reply.value,meta.length,meta.format,answer);
}

static inline int planetFanReadings(int32_t *values, unsigned capacity) {
    if (!values || capacity!=6) return -1;
    for (unsigned i=0;i<6;i++) values[i]=-1;
    io_service_t service=IOServiceGetMatchingService(kIOMainPortDefault,IOServiceMatching("AppleSMC"));
    if (!service) return -2;
    io_connect_t channel=IO_OBJECT_NULL;
    kern_return_t rc=IOServiceOpen(service,mach_task_self(),0,&channel);
    IOObjectRelease(service);
    if (rc!=KERN_SUCCESS || !channel) return -3;
    int32_t count=0;
    if (!planetFanSample(channel,0,&count)) count=-4;
    for (int32_t i=0;i<count*3;i++) {
        planetFanSample(channel,(unsigned)i+1,&values[i]);
    }
    IOServiceClose(channel);
    return count;
}
