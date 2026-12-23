#ifndef CDISKSMART_H
#define CDISKSMART_H

#include <IOKit/IOKitLib.h>
#include <stdbool.h>
#include <stdint.h>

/// Reads how many bytes an NVMe disk has taken in its lifetime, from its SMART health log.
///
/// Swift can't import the COM-style interface this needs, so it is wrapped here.
///
/// @param media The disk's entry in the I/O Registry. The caller keeps ownership.
/// @param bytes Set to the bytes written, only on success.
/// @return Whether the disk answered.
bool disk_smart_bytes_written(io_registry_entry_t media, uint64_t *bytes);

#endif
