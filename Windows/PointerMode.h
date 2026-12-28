#pragma once
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/hidsystem/IOHIDLib.h>
#include <IOKit/hidsystem/IOHIDShared.h>
#include <IOKit/hid/IOHIDEventServiceKeys.h>

// Only the documented switch for mouse tracking. No device discovery or input.
static inline int planetReadScaling(io_connect_t connection, int *kind) {
    CFTypeRef flag = NULL;
    int32_t result = -1;
    kern_return_t rc = IOHIDCopyCFTypeParameter(connection, CFSTR(kIOHIDUseLinearScalingMouseAccelerationKey), &flag);
    if (rc == KERN_SUCCESS && flag) {
        if (CFGetTypeID(flag) == CFBooleanGetTypeID()) {
            *kind = 0;
            result = CFBooleanGetValue(flag) ? 1 : 0;
        } else if (CFGetTypeID(flag) == CFNumberGetTypeID() && !CFNumberIsFloatType(flag)) {
            *kind = (int)CFNumberGetType(flag);
            if (!CFNumberGetValue(flag, kCFNumberSInt32Type, &result)) result = -1;
        }
    }
    if (flag) CFRelease(flag);
    return result == 0 || result == 1 ? result : -1;
}

// Negative pair is read-only. Compare on the same connection before setting.
// The two permitted states are 0 (system acceleration) and 1 (linear tracking).
static inline int planetScaling(int expected, int next) {
    io_service_t hid = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(kIOHIDSystemClass));
    if (!hid) return -1;
    io_connect_t handle = IO_OBJECT_NULL;
    kern_return_t rc = IOServiceOpen(hid, mach_task_self(), kIOHIDParamConnectType, &handle);
    IOObjectRelease(hid);
    if (rc || !handle) return -1;
    int kind = -1;
    int current = planetReadScaling(handle, &kind);
    if (current >= 0 && current == expected && next != expected && (next == 0 || next == 1)) {
        int32_t value = next;
        CFNumberRef number = kind > 0 ? CFNumberCreate(kCFAllocatorDefault,kCFNumberSInt32Type,&value) : NULL;
        CFTypeRef choice = kind == 0 ? (CFTypeRef)(next ? kCFBooleanTrue : kCFBooleanFalse) : (CFTypeRef)number;
        if (choice && IOHIDSetCFTypeParameter(handle, CFSTR(kIOHIDUseLinearScalingMouseAccelerationKey), choice) == KERN_SUCCESS)
            current = planetReadScaling(handle, &kind);
        else current = -1;
        if (number) CFRelease(number);
    }
    IOServiceClose(handle);
    return current;
}
