/* USBTV007-family capture adapters ("EasyCAP"), driven from user space through libusb. */
#ifndef USB_ADAPTER_H
#define USB_ADAPTER_H
#include <stdbool.h>
#include "source/source.h"

typedef enum { ADAPTER_OK, ADAPTER_MISSING, ADAPTER_BUSY, ADAPTER_FAILED } AdapterError;

/* `key` is a bus and port such as "b2-p1.4", or NULL for the first adapter found. */
Source *usb_adapter_open(const char *key, bool pal, bool svideo, Sink sink, AdapterError *error);
/* Prints one line per USB device: key, vendor, product, and 1 if it is a supported adapter. */
void usb_adapter_list(void);

#endif
