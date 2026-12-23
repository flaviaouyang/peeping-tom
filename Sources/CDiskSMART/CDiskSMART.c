#include "CDiskSMART.h"

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/storage/nvme/NVMeSMARTLibExternal.h>

// One NVMe data unit is a thousand 512-byte blocks.
static const uint64_t data_unit_bytes = 512000;

/// Finds the nearest entry at or above `entry` that offers SMART data. The caller releases it.
static io_registry_entry_t copy_smart_service(io_registry_entry_t entry) {
    IOObjectRetain(entry);
    while (entry != IO_OBJECT_NULL) {
        CFTypeRef capable =
            IORegistryEntryCreateCFProperty(entry, CFSTR(kIOPropertyNVMeSMARTCapableKey), kCFAllocatorDefault, 0);
        if (capable != NULL) {
            bool found = CFEqual(capable, kCFBooleanTrue);
            CFRelease(capable);
            if (found) return entry;
        }
        io_registry_entry_t parent = IO_OBJECT_NULL;
        if (IORegistryEntryGetParentEntry(entry, kIOServicePlane, &parent) != KERN_SUCCESS) parent = IO_OBJECT_NULL;
        IOObjectRelease(entry);
        entry = parent;
    }
    return IO_OBJECT_NULL;
}

bool disk_smart_bytes_written(io_registry_entry_t media, uint64_t *bytes) {
    if (bytes == NULL) return false;
    io_registry_entry_t service = copy_smart_service(media);
    if (service == IO_OBJECT_NULL) return false;

    IOCFPlugInInterface **plugin = NULL;
    SInt32 score = 0;
    kern_return_t opened = IOCreatePlugInInterfaceForService(
        service, kIONVMeSMARTUserClientTypeID, kIOCFPlugInInterfaceID, &plugin, &score);
    IOObjectRelease(service);
    if (opened != KERN_SUCCESS || plugin == NULL) return false;

    bool success = false;
    IONVMeSMARTInterface **smart = NULL;
    HRESULT found = (*plugin)->QueryInterface(plugin, CFUUIDGetUUIDBytes(kIONVMeSMARTInterfaceID), (LPVOID *)&smart);
    if (found == S_OK && smart != NULL) {
        NVMeSMARTData data = {0};
        // The count is 128 bits wide; the high half is zero on any real disk.
        success = (*smart)->SMARTReadData(smart, &data) == kIOReturnSuccess && data.DATA_UNITS_WRITTEN[1] == 0
            && !__builtin_mul_overflow(data.DATA_UNITS_WRITTEN[0], data_unit_bytes, bytes);
        (*smart)->Release(smart);
    }
    IODestroyPlugInInterface(plugin);
    return success;
}
