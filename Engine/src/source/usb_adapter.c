/* Register values come from the BSD-licensed Linux usbtv driver; see the notices in the two
 * register headers. https://github.com/torvalds/linux/tree/master/drivers/media/usb/usbtv */
#include "source/usb_adapter.h"
#include <libusb.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "source/field_assembler.h"
#include "source/sound_registers.h"
#include "source/video_registers.h"

enum {
    VIDEO_ENDPOINT = 0x81,
    SOUND_ENDPOINT = 0x83,
    VIDEO_TRANSFERS = 16, /* enough in flight to ride out about 60 ms of delay */
    PACKETS_PER_TRANSFER = 32,
    SOUND_BUFFER = 20480,
    RECORD_STEP = 256, /* records start on 256-byte boundaries */
    SOUND_HEADER = 4,
    SOUND_BYTES = 240,
    REGISTER_TIMEOUT_MS = 1500
};
#define COUNT(array) (sizeof(array) / sizeof((array)[0]))

typedef struct {
    Source source;
    Sink sink;
    FieldAssembler assembler;
    libusb_context *usb;
    libusb_device_handle *handle;
    struct libusb_transfer *video[VIDEO_TRANSFERS], *sound;
    int packet_size, in_flight;
    bool claimed, streaming, lost;
} UsbAdapter;

static bool is_supported(const struct libusb_device_descriptor *d) {
    return (d->idVendor == 0x1b71 && d->idProduct == 0x3002) ||
           (d->idVendor == 0x1f71 && (d->idProduct == 0x3301 || d->idProduct == 0x3306));
}

static void device_key(libusb_device *device, char *key, size_t size) {
    uint8_t ports[8];
    int count = libusb_get_port_numbers(device, ports, sizeof(ports));
    int used = snprintf(key, size, "b%u-p", libusb_get_bus_number(device));
    for (int i = 0; i < count && (size_t)used < size; i++)
        used += snprintf(key + used, size - (size_t)used, "%s%u", i ? "." : "", ports[i]);
}

static bool succeeded(int result, const char *step) {
    if (result < 0) fprintf(stderr, "%s: %s\n", step, libusb_error_name(result));
    return result >= 0;
}

static bool write_registers(UsbAdapter *a, const uint16_t values[][2], size_t count) {
    for (size_t i = 0; i < count; i++) {
        int result = libusb_control_transfer(a->handle, LIBUSB_REQUEST_TYPE_VENDOR, 12, values[i][1], values[i][0], NULL, 0, REGISTER_TIMEOUT_MS);
        if (!succeeded(result, "Setting up the adapter")) return false;
    }
    return true;
}

static bool configure(UsbAdapter *a, bool pal, bool svideo) {
    const uint16_t standard[][2] = {{USBTV_BASE + 0x016f, pal ? 0x00ee : 0x00b8}};
    return succeeded(libusb_set_interface_alt_setting(a->handle, 0, 0), "Stopping old video") &&
           write_registers(a, setup_regs, COUNT(setup_regs)) &&
           (pal ? write_registers(a, pal_regs, COUNT(pal_regs)) : write_registers(a, ntsc_regs, COUNT(ntsc_regs))) &&
           write_registers(a, standard, COUNT(standard)) &&
           (svideo ? write_registers(a, svideo_regs, COUNT(svideo_regs)) : write_registers(a, composite_regs, COUNT(composite_regs))) &&
           succeeded(libusb_set_interface_alt_setting(a->handle, 0, 1), "Starting video") &&
           write_registers(a, audio_start_regs, COUNT(audio_start_regs));
}

/* Hands a finished transfer back to USB, or retires it when the stream is ending. */
static void reuse(UsbAdapter *a, struct libusb_transfer *transfer) {
    if (transfer->status == LIBUSB_TRANSFER_NO_DEVICE) a->lost = true;
    if (a->streaming && !a->lost) {
        if (succeeded(libusb_submit_transfer(transfer), "Continuing the stream")) return;
        a->lost = true;
    }
    a->in_flight--;
}

static void video_arrived(struct libusb_transfer *transfer) {
    UsbAdapter *a = transfer->user_data;
    for (int i = 0; i < transfer->num_iso_packets; i++) {
        const struct libusb_iso_packet_descriptor *packet = &transfer->iso_packet_desc[i];
        if (packet->status != LIBUSB_TRANSFER_COMPLETED) {
            if (a->streaming && transfer->status == LIBUSB_TRANSFER_COMPLETED) a->source.stats.usb_errors++;
            continue;
        }
        const uint8_t *data = libusb_get_iso_packet_buffer_simple(transfer, (unsigned)i);
        for (unsigned at = 0; at + FRAGMENT_BYTES <= packet->actual_length; at += RECORD_STEP)
            if (data[at] == FRAGMENT_MARKER) {
                field_assembler_add(&a->assembler, data + at);
                at += 1024 - RECORD_STEP;
            }
    }
    a->source.stats.incomplete_fields = a->assembler.incomplete_fields;
    reuse(a, transfer);
}

static void sound_arrived(struct libusb_transfer *transfer) {
    UsbAdapter *a = transfer->user_data;
    if (transfer->status == LIBUSB_TRANSFER_COMPLETED || transfer->status == LIBUSB_TRANSFER_TIMED_OUT) {
        for (int at = 0; at + SOUND_HEADER + SOUND_BYTES <= transfer->actual_length; at += RECORD_STEP) {
            int16_t samples[SOUND_BYTES / 2]; /* little-endian, like every Mac */
            memcpy(samples, transfer->buffer + at + SOUND_HEADER, SOUND_BYTES);
            a->sink.sound(a->sink.context, samples, SOUND_BYTES / 4);
        }
    } else if (transfer->status != LIBUSB_TRANSFER_CANCELLED) a->source.stats.usb_errors++;
    reuse(a, transfer);
}

static bool submit(UsbAdapter *a, struct libusb_transfer *transfer) {
    if (!succeeded(libusb_submit_transfer(transfer), "Starting the stream")) return false;
    a->in_flight++;
    return true;
}

static bool start_streaming(UsbAdapter *a) {
    a->streaming = true;
    libusb_clear_halt(a->handle, SOUND_ENDPOINT);
    uint8_t *buffer = malloc(SOUND_BUFFER);
    a->sound = libusb_alloc_transfer(0);
    if (!a->sound || !buffer) { free(buffer); return false; }
    libusb_fill_bulk_transfer(a->sound, a->handle, SOUND_ENDPOINT, buffer, SOUND_BUFFER, sound_arrived, a, 2500);
    a->sound->flags = LIBUSB_TRANSFER_FREE_BUFFER;
    if (!submit(a, a->sound)) return false;
    for (int i = 0; i < VIDEO_TRANSFERS; i++) {
        int size = PACKETS_PER_TRANSFER * a->packet_size;
        struct libusb_transfer *transfer = a->video[i] = libusb_alloc_transfer(PACKETS_PER_TRANSFER);
        buffer = malloc((size_t)size);
        if (!transfer || !buffer) { free(buffer); return false; }
        libusb_fill_iso_transfer(transfer, a->handle, VIDEO_ENDPOINT, buffer, size, PACKETS_PER_TRANSFER, video_arrived, a, 4000);
        transfer->flags = LIBUSB_TRANSFER_FREE_BUFFER;
        libusb_set_iso_packet_lengths(transfer, (unsigned)a->packet_size);
        if (!submit(a, transfer)) return false;
    }
    return true;
}

static int adapter_poll(Source *source) {
    UsbAdapter *a = (UsbAdapter *)source;
    struct timeval wait = {0, 100000};
    int result = libusb_handle_events_timeout(a->usb, &wait);
    if (result < 0 && result != LIBUSB_ERROR_INTERRUPTED) a->lost = true;
    return a->lost ? -1 : 0;
}

static void adapter_close(Source *source) {
    UsbAdapter *a = (UsbAdapter *)source;
    a->streaming = false;
    if (a->sound) libusb_cancel_transfer(a->sound);
    for (int i = 0; i < VIDEO_TRANSFERS; i++)
        if (a->video[i]) libusb_cancel_transfer(a->video[i]);
    while (a->in_flight > 0 && libusb_handle_events_timeout(a->usb, &(struct timeval){0, 100000}) >= 0) {}
    /* If USB failed so badly that transfers never came back, leaking them is safer than freeing them. */
    if (a->in_flight == 0) {
        if (a->sound) libusb_free_transfer(a->sound);
        for (int i = 0; i < VIDEO_TRANSFERS; i++)
            if (a->video[i]) libusb_free_transfer(a->video[i]);
    }
    if (a->claimed && !a->lost) {
        write_registers(a, audio_stop_regs, COUNT(audio_stop_regs));
        libusb_set_interface_alt_setting(a->handle, 0, 0);
        libusb_release_interface(a->handle, 0);
    }
    if (a->handle) libusb_close(a->handle);
    if (a->usb) libusb_exit(a->usb);
    field_assembler_free(&a->assembler);
    free(a);
}

/* The largest packet the video endpoint can send, or 0 if this isn't the hardware we know. */
static int video_packet_size(libusb_device *device) {
    struct libusb_config_descriptor *config;
    int size = 0;
    if (libusb_get_active_config_descriptor(device, &config) != 0) return 0;
    if (config->bNumInterfaces > 0 && config->interface[0].num_altsetting > 1) {
        const struct libusb_interface_descriptor *streaming = &config->interface[0].altsetting[1];
        for (int i = 0; i < streaming->bNumEndpoints; i++) {
            const struct libusb_endpoint_descriptor *endpoint = &streaming->endpoint[i];
            if (endpoint->bEndpointAddress == VIDEO_ENDPOINT)
                size = (endpoint->wMaxPacketSize & 0x7ff) * (1 + (endpoint->wMaxPacketSize >> 11 & 3));
        }
    }
    libusb_free_config_descriptor(config);
    return size;
}

static AdapterError connect_to(UsbAdapter *a, const char *wanted) {
    libusb_device **devices;
    ssize_t count = libusb_get_device_list(a->usb, &devices);
    AdapterError error = ADAPTER_MISSING;
    for (ssize_t i = 0; i < count && error == ADAPTER_MISSING; i++) {
        struct libusb_device_descriptor descriptor;
        char key[64];
        if (libusb_get_device_descriptor(devices[i], &descriptor) != 0 || !is_supported(&descriptor)) continue;
        device_key(devices[i], key, sizeof(key));
        if (wanted && strcmp(key, wanted)) continue;
        a->packet_size = video_packet_size(devices[i]);
        int result = a->packet_size ? libusb_open(devices[i], &a->handle) : LIBUSB_ERROR_NOT_SUPPORTED;
        if (result == 0) result = libusb_claim_interface(a->handle, 0);
        a->claimed = result == 0;
        fprintf(stderr, "Adapter %04x:%04x at %s: %s\n", descriptor.idVendor, descriptor.idProduct, key, a->claimed ? "opened" : libusb_error_name(result));
        error = a->claimed ? ADAPTER_OK : result == LIBUSB_ERROR_ACCESS || result == LIBUSB_ERROR_BUSY ? ADAPTER_BUSY : ADAPTER_FAILED;
    }
    if (count >= 0) libusb_free_device_list(devices, 1);
    return error;
}

Source *usb_adapter_open(const char *key, bool pal, bool svideo, Sink sink, AdapterError *error) {
    UsbAdapter *a = calloc(1, sizeof(*a));
    *error = ADAPTER_FAILED;
    if (!a) return NULL;
    /* The adapter pops loudly for its first half second. */
    a->source = (Source){.poll = adapter_poll, .close = adapter_close, .warm_up = 1.0};
    a->sink = sink;
    if (field_assembler_init(&a->assembler, pal, sink.picture, sink.context) && succeeded(libusb_init(&a->usb), "Starting USB")) {
        *error = connect_to(a, key);
        if (*error == ADAPTER_OK && !(configure(a, pal, svideo) && start_streaming(a))) *error = ADAPTER_FAILED;
    }
    if (*error == ADAPTER_OK) return &a->source;
    adapter_close(&a->source);
    return NULL;
}

void usb_adapter_list(void) {
    libusb_context *usb;
    libusb_device **devices;
    if (!succeeded(libusb_init(&usb), "Starting USB")) return;
    ssize_t count = libusb_get_device_list(usb, &devices);
    for (ssize_t i = 0; i < count; i++) {
        struct libusb_device_descriptor descriptor;
        char key[64];
        if (libusb_get_device_descriptor(devices[i], &descriptor) != 0) continue;
        device_key(devices[i], key, sizeof(key));
        printf("%s %04x:%04x %d\n", key, descriptor.idVendor, descriptor.idProduct, is_supported(&descriptor));
    }
    if (count >= 0) libusb_free_device_list(devices, 1);
    libusb_exit(usb);
}
