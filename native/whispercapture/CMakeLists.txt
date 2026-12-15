# whispercapture - microphone capture for TWhisper (lib/Whisper.Capture.pas):
# whisper_capture.c with miniaudio compiled in, as ONE shared library.
#
#   cmake -S . -B build -DCMAKE_BUILD_TYPE=Release
#   cmake --build build --config Release
#
# Output: whispercapture.dll (Windows), libwhispercapture.so (Linux,
# Android), libwhispercapture.dylib (macOS) in build/ (build/Release with
# Visual Studio). Copy it next to the program, beside whisper.dll.
#
# miniaudio (public domain or MIT No Attribution) is fetched at configure
# time, pinned to MINIAUDIO_TAG - a new version is a rebuild here only
# (the Pascal side binds whisper_capture.h, never miniaudio's records).
# Offline: -DMINIAUDIO_DIR=<folder holding miniaudio.h>.
#
# Android (from Windows, with the NDK Delphi uses):
#   cmake -S . -B build-android -G Ninja -DCMAKE_BUILD_TYPE=Release
#     -DCMAKE_TOOLCHAIN_FILE=<NDK>/build/cmake/android.toolchain.cmake
#     -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-26
cmake_minimum_required(VERSION 3.16)
project(whispercapture C)

set(MINIAUDIO_TAG "0.11.26" CACHE STRING "miniaudio release to build with")
set(MINIAUDIO_DIR "" CACHE PATH "A folder holding miniaudio.h (skips the download)")

if(MINIAUDIO_DIR STREQUAL "")
  include(FetchContent)
  FetchContent_Declare(miniaudio
    GIT_REPOSITORY https://github.com/mackron/miniaudio.git
    GIT_TAG ${MINIAUDIO_TAG}
    GIT_SHALLOW TRUE
    # only the header is used: a SOURCE_SUBDIR with no CMakeLists.txt
    # keeps miniaudio's own targets out of the build
    SOURCE_SUBDIR no-build)
  FetchContent_MakeAvailable(miniaudio)
  set(MINIAUDIO_DIR ${miniaudio_SOURCE_DIR})
endif()

add_library(whispercapture SHARED whisper_capture.c)
target_include_directories(whispercapture PRIVATE ${MINIAUDIO_DIR})
set_target_properties(whispercapture PROPERTIES C_VISIBILITY_PRESET hidden)

if(WIN32)
  # no "lib" prefix, no MSVC runtime to ship
  set_target_properties(whispercapture PROPERTIES PREFIX ""
    MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")
elseif(APPLE)
  # miniaudio links Core Audio at run time on macOS; linked here as well,
  # as iOS needs
  target_link_libraries(whispercapture PRIVATE "-framework CoreFoundation" "-framework CoreAudio"
    "-framework AudioToolbox")
  set_target_properties(whispercapture PROPERTIES INSTALL_NAME_DIR "@rpath")
elseif(ANDROID)
  target_link_libraries(whispercapture PRIVATE dl m log)
else()
  find_package(Threads REQUIRED)
  target_link_libraries(whispercapture PRIVATE Threads::Threads dl m)
endif()
