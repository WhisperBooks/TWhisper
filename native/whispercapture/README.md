# whispercapture - the microphone for TWhisper

A small C library that lib/Whisper.Capture.pas loads at run time, like
the whisper.cpp libraries: `whisper_capture.c` with
[miniaudio](https://miniaud.io) compiled in. Pascal binds only the flat
functions of `whisper_capture.h` (ints, floats, pointers) - miniaudio keeps
no binary compatibility between versions, so a newer miniaudio is a rebuild
here and never a change in Pascal.

miniaudio: public domain or MIT No Attribution (your choice; no notice
needed). It records through the platform's own audio system - WASAPI on
Windows, Core Audio on macOS, PulseAudio / ALSA on Linux, AAudio /
OpenSL ES on Android - and converts to the 16 kHz mono float whisper.cpp
takes.

## Building

CMake fetches miniaudio at the pinned release (`MINIAUDIO_TAG` in
CMakeLists.txt; `-DMINIAUDIO_DIR=<folder with miniaudio.h>` to build
offline). From this folder:

```
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build --config Release
```

- Windows (Visual Studio's CMake): `build\Release\whispercapture.dll` -
  no C runtime to ship (linked statically).
- Linux: `build/libwhispercapture.so`.
- macOS: `build/libwhispercapture.dylib`.
- Android: the NDK's toolchain file - see the top of CMakeLists.txt;
  the app needs the RECORD_AUDIO permission.

Put it next to the program (or beside whisper.dll: WhisperConsole looks in
whisper.dll's folder first). `WhisperConsole --mics` lists the microphones
it finds.

## The API (whisper_capture.h)

`wcap_api_version` (WCAP_API_VERSION, checked by Pascal on loading),
`wcap_miniaudio_version`, `wcap_result_text`; `wcap_devices`,
`wcap_device_name`, `wcap_device_is_default`, `wcap_backend_name`;
`wcap_open` (device, rate, seconds of buffer), `wcap_start`, `wcap_stop`,
`wcap_available`, `wcap_read`, `wcap_dropped`, `wcap_device_rate`,
`wcap_close`. miniaudio's capture thread writes into a ring buffer; the
caller reads it on one thread. A change to the API bumps WCAP_API_VERSION
here and WHISPER_CAPTURE_API_VERSION in Whisper.Capture.pas together.
