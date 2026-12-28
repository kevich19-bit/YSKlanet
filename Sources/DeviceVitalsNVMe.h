#ifndef YSK_DEVICE_VITALS_NVME_H
#define YSK_DEVICE_VITALS_NVME_H

#include <IOKit/IOKitLib.h>
#include <stdbool.h>
#include <stdint.h>

// Project only previously selected SMART metrics. No controller identity or raw log
// buffers cross this boundary. The 128-bit counters must be checked before narrowing.
typedef struct {
    bool valid;
    uint8_t warning;
    uint16_t kelvin;
    uint64_t cyclesLow, cyclesHigh;
    uint64_t hoursLow, hoursHigh;
} YSKNVMeReading;

#if __has_include(<IOKit/storage/nvme/NVMeSMARTLibExternal.h>)
#include <IOKit/storage/nvme/NVMeSMARTLibExternal.h>
#include <libkern/OSByteOrder.h>

_Static_assert(sizeof(NVMeSMARTData) == 512, "Unexpected NVMe SMART data layout");

static inline YSKNVMeReading YSKReadNVMeHealth(io_service_t device) {
    YSKNVMeReading reading = {0};
    IOCFPlugInInterface **plugin = NULL;
    SInt32 score = 0;
    if (device == IO_OBJECT_NULL ||
        IOCreatePlugInInterfaceForService(device, kIONVMeSMARTUserClientTypeID, kIOCFPlugInInterfaceID,
                                          &plugin, &score) != kIOReturnSuccess ||
        !plugin || !*plugin) {
        return reading;
    }

    void *result = NULL;
    if ((*plugin)->QueryInterface &&
        (*plugin)->QueryInterface(plugin, CFUUIDGetUUIDBytes(kIONVMeSMARTInterfaceID), &result) == S_OK &&
        result) {
        IONVMeSMARTInterface **smart = (IONVMeSMARTInterface **)result;
        NVMeSMARTData data = {0};
        if (*smart && (*smart)->Release) {
            if ((*smart)->SMARTReadData && (*smart)->SMARTReadData(smart, &data) == kIOReturnSuccess) {
                reading.warning = data.CRITICAL_WARNING;
                reading.kelvin = OSSwapLittleToHostInt16(data.TEMPERATURE);
                reading.cyclesLow = OSSwapLittleToHostInt64(data.POWER_CYCLES[0]);
                reading.cyclesHigh = OSSwapLittleToHostInt64(data.POWER_CYCLES[1]);
                reading.hoursLow = OSSwapLittleToHostInt64(data.POWER_ON_HOURS[0]);
                reading.hoursHigh = OSSwapLittleToHostInt64(data.POWER_ON_HOURS[1]);
                reading.valid = true;
            }
            (*smart)->Release(smart);
        }
    }
    IODestroyPlugInInterface(plugin);
    return reading;
}
#else
static inline YSKNVMeReading YSKReadNVMeHealth(io_service_t device) {
    (void)device;
    return (YSKNVMeReading){0};
}
#endif
#endif
