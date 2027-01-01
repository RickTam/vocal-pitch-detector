cmake_minimum_required(VERSION 3.22)
project(pitch_detector_jni C)

add_library(pitch_detector SHARED
    ../../../../../core/src/pitch_detector.c
    ../../../../../core/src/voice_analysis.c
    ../../../../../core/src/midi_export.c
    pitch_jni.c
)
target_include_directories(pitch_detector PRIVATE ../../../../../core/include)
target_link_libraries(pitch_detector android log m)
