/* whisper_capture - see whisper_capture.h. miniaudio is compiled into this
   file with everything but device I/O switched off. */
#define MA_NO_DECODING
#define MA_NO_ENCODING
#define MA_NO_GENERATION
#define MA_NO_RESOURCE_MANAGER
#define MA_NO_NODE_GRAPH
#define MA_NO_ENGINE
#define MINIAUDIO_IMPLEMENTATION
#include "miniaudio.h"

#include <string.h>
#include "whisper_capture.h"

/* Most devices kept by wcap_devices. */
#define WCAP_MAX_DEVICES 64

struct wcap_capture {
    ma_device device;
    ma_pcm_rb buffer;
    volatile long long dropped;
};

/* The device list and the context it came from (one thread at a time). */
static ma_context g_context;
static int g_context_ready = 0;
static ma_device_info g_devices[WCAP_MAX_DEVICES];
static int g_device_count = 0;

/* The shared context, made on first use. */
static ma_result context(void)
{
    ma_result r;
    if (g_context_ready)
        return MA_SUCCESS;
    r = ma_context_init(NULL, 0, NULL, &g_context);
    if (r == MA_SUCCESS)
        g_context_ready = 1;
    return r;
}

WCAP_API int wcap_api_version(void)
{
    return WCAP_API_VERSION;
}

WCAP_API const char* wcap_miniaudio_version(void)
{
    return ma_version_string();
}

WCAP_API const char* wcap_result_text(int result)
{
    return ma_result_description((ma_result)result);
}

WCAP_API int wcap_devices(void)
{
    ma_device_info* playback;
    ma_device_info* capture;
    ma_uint32 nplayback, ncapture;
    ma_result r = context();
    if (r != MA_SUCCESS)
        return (int)r;
    r = ma_context_get_devices(&g_context, &playback, &nplayback, &capture, &ncapture);
    if (r != MA_SUCCESS)
        return (int)r;
    if (ncapture > WCAP_MAX_DEVICES)
        ncapture = WCAP_MAX_DEVICES;
    memcpy(g_devices, capture, ncapture * sizeof(ma_device_info));
    g_device_count = (int)ncapture;
    return g_device_count;
}

WCAP_API int wcap_device_name(int index, char* buffer, int size)
{
    size_t n;
    if (index < 0 || index >= g_device_count)
        return (int)MA_INVALID_ARGS;
    n = strlen(g_devices[index].name);
    if (buffer != NULL && size > 0) {
        size_t c = n < (size_t)(size - 1) ? n : (size_t)(size - 1);
        memcpy(buffer, g_devices[index].name, c);
        buffer[c] = 0;
    }
    return (int)n;
}

WCAP_API int wcap_device_is_default(int index)
{
    if (index < 0 || index >= g_device_count)
        return (int)MA_INVALID_ARGS;
    return g_devices[index].isDefault ? 1 : 0;
}

WCAP_API const char* wcap_backend_name(void)
{
    if (!g_context_ready)
        return "";
    return ma_get_backend_name(g_context.backend);
}

/* miniaudio's capture thread: the samples into the ring buffer; what does
   not fit is counted as dropped. */
static void data_callback(ma_device* device, void* output, const void* input, ma_uint32 frames)
{
    wcap_capture* cap = (wcap_capture*)device->pUserData;
    const float* src = (const float*)input;
    int pass;
    (void)output;
    /* a ring buffer gives at most its end at once: two passes */
    for (pass = 0; pass < 2 && frames > 0; pass++) {
        ma_uint32 n = frames;
        void* dst;
        if (ma_pcm_rb_acquire_write(&cap->buffer, &n, &dst) != MA_SUCCESS || n == 0)
            break;
        memcpy(dst, src, n * sizeof(float));
        ma_pcm_rb_commit_write(&cap->buffer, n);
        src += n;
        frames -= n;
    }
    if (frames > 0)
        cap->dropped += frames;
}

WCAP_API wcap_capture* wcap_open(int index, int sample_rate, int buffer_seconds, int* result)
{
    ma_device_config config;
    wcap_capture* cap;
    ma_result r = context();
    if (r == MA_SUCCESS && (index < -1 || index >= g_device_count || sample_rate <= 0 || buffer_seconds <= 0))
        r = MA_INVALID_ARGS;
    if (r != MA_SUCCESS) {
        if (result != NULL)
            *result = (int)r;
        return NULL;
    }
    cap = (wcap_capture*)ma_malloc(sizeof(wcap_capture), NULL);
    if (cap == NULL) {
        if (result != NULL)
            *result = (int)MA_OUT_OF_MEMORY;
        return NULL;
    }
    memset(cap, 0, sizeof(wcap_capture));
    r = ma_pcm_rb_init(ma_format_f32, 1, (ma_uint32)sample_rate * (ma_uint32)buffer_seconds, NULL, NULL,
        &cap->buffer);
    if (r == MA_SUCCESS) {
        config = ma_device_config_init(ma_device_type_capture);
        config.capture.format = ma_format_f32;
        config.capture.channels = 1;
        config.capture.pDeviceID = index >= 0 ? &g_devices[index].id : NULL;
        config.sampleRate = (ma_uint32)sample_rate;
        config.dataCallback = data_callback;
        config.pUserData = cap;
        r = ma_device_init(&g_context, &config, &cap->device);
        if (r != MA_SUCCESS)
            ma_pcm_rb_uninit(&cap->buffer);
    }
    if (r != MA_SUCCESS) {
        ma_free(cap, NULL);
        cap = NULL;
    }
    if (result != NULL)
        *result = (int)r;
    return cap;
}

WCAP_API int wcap_start(wcap_capture* capture)
{
    if (capture == NULL)
        return (int)MA_INVALID_ARGS;
    return (int)ma_device_start(&capture->device);
}

WCAP_API int wcap_stop(wcap_capture* capture)
{
    if (capture == NULL)
        return (int)MA_INVALID_ARGS;
    return (int)ma_device_stop(&capture->device);
}

WCAP_API int wcap_available(wcap_capture* capture)
{
    if (capture == NULL)
        return 0;
    return (int)ma_pcm_rb_available_read(&capture->buffer);
}

WCAP_API int wcap_read(wcap_capture* capture, float* dest, int max_samples)
{
    int done = 0;
    int pass;
    if (capture == NULL || dest == NULL || max_samples <= 0)
        return 0;
    for (pass = 0; pass < 2 && done < max_samples; pass++) {
        ma_uint32 n = (ma_uint32)(max_samples - done);
        void* src;
        if (ma_pcm_rb_acquire_read(&capture->buffer, &n, &src) != MA_SUCCESS || n == 0)
            break;
        memcpy(dest + done, src, n * sizeof(float));
        ma_pcm_rb_commit_read(&capture->buffer, n);
        done += (int)n;
    }
    return done;
}

WCAP_API long long wcap_dropped(wcap_capture* capture)
{
    if (capture == NULL)
        return 0;
    return capture->dropped;
}

WCAP_API int wcap_device_rate(wcap_capture* capture)
{
    if (capture == NULL)
        return 0;
    return (int)capture->device.capture.internalSampleRate;
}

WCAP_API void wcap_close(wcap_capture* capture)
{
    if (capture == NULL)
        return;
    ma_device_uninit(&capture->device);
    ma_pcm_rb_uninit(&capture->buffer);
    ma_free(capture, NULL);
}
