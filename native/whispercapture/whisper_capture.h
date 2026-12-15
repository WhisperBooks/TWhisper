/* whisper_capture - microphone capture for TWhisper (lib/Whisper.Capture.pas).

   A small flat C API over miniaudio (https://miniaud.io, public domain or
   MIT No Attribution), built into ONE shared library: whispercapture.dll,
   libwhispercapture.so, libwhispercapture.dylib. Pascal binds only these
   functions - plain ints, floats and pointers, no miniaudio record crosses
   - so a newer miniaudio needs a rebuild of this library and no change in
   Pascal (miniaudio keeps no ABI between versions, even bug-fix releases).

   Audio comes as 32-bit float mono at the rate asked for (16000 for
   whisper.cpp), converted by miniaudio from whatever the device gives.
   miniaudio's capture thread writes into a ring buffer; the caller reads
   from it with wcap_read on any ONE thread. Device listing (wcap_devices,
   wcap_device_name, wcap_device_is_default) is for one thread at a time.

   Results: 0 = success, a negative number = a miniaudio result
   (wcap_result_text describes it). */
#ifndef WHISPER_CAPTURE_H
#define WHISPER_CAPTURE_H

#ifdef _WIN32
  #define WCAP_API __declspec(dllexport)
#else
  #define WCAP_API __attribute__((visibility("default")))
#endif

#ifdef __cplusplus
extern "C" {
#endif

/* This API's version (WCAP_API_VERSION); Pascal checks it on loading. */
#define WCAP_API_VERSION 1

/* An open capture device. */
typedef struct wcap_capture wcap_capture;

/* WCAP_API_VERSION of the library. */
WCAP_API int wcap_api_version(void);
/* miniaudio's version, e.g. "0.11.26". */
WCAP_API const char* wcap_miniaudio_version(void);
/* Text of a result code (a negative miniaudio result). */
WCAP_API const char* wcap_result_text(int result);

/* Lists the capture devices again; returns how many (0 or more), or a
   negative result. The list stays until the next call. */
WCAP_API int wcap_devices(void);
/* Name of device AIndex of the last list, UTF-8, into ABuffer of ASize
   bytes (always terminated). Returns the name's length in bytes, or a
   negative result for an index out of range. */
WCAP_API int wcap_device_name(int index, char* buffer, int size);
/* 1 when device AIndex of the last list is the system's default capture
   device, 0 when not, negative for an index out of range. */
WCAP_API int wcap_device_is_default(int index);
/* Name of the audio system in use ("WASAPI", "Core Audio", "PulseAudio",
   "ALSA", "AAudio", ...) once a list or a device was made, else "". */
WCAP_API const char* wcap_backend_name(void);

/* Opens capture device INDEX of the last list (-1 = the system default),
   delivering mono float at SAMPLE_RATE, buffering up to BUFFER_SECONDS
   not yet read. Not started. NULL on failure, *RESULT set (RESULT may be
   NULL). */
WCAP_API wcap_capture* wcap_open(int index, int sample_rate, int buffer_seconds, int* result);
/* Starts capturing. */
WCAP_API int wcap_start(wcap_capture* capture);
/* Stops capturing; what was captured stays readable. */
WCAP_API int wcap_stop(wcap_capture* capture);
/* Samples waiting to be read. */
WCAP_API int wcap_available(wcap_capture* capture);
/* Reads up to MAX_SAMPLES waiting samples into DEST; returns how many. */
WCAP_API int wcap_read(wcap_capture* capture, float* dest, int max_samples);
/* Samples lost because the buffer was full (not read in time), since open. */
WCAP_API long long wcap_dropped(wcap_capture* capture);
/* The sample rate the device itself runs at (before conversion). */
WCAP_API int wcap_device_rate(wcap_capture* capture);
/* Stops and closes the device; CAPTURE is invalid afterwards. */
WCAP_API void wcap_close(wcap_capture* capture);

#ifdef __cplusplus
}
#endif

#endif
