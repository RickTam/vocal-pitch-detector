cmake_minimum_required(VERSION 3.22)
project(pitch_detector C)

add_library(pitch_detector STATIC src/pitch_detector.c src/voice_analysis.c src/midi_export.c)
target_include_directories(pitch_detector PUBLIC include)
target_compile_features(pitch_detector PUBLIC c_std_11)

add_executable(pitch_detector_tests tests/test_pitch_detector.c)
target_link_libraries(pitch_detector_tests PRIVATE pitch_detector m)

add_executable(midi_export_tests tests/test_midi_export.c)
target_link_libraries(midi_export_tests PRIVATE pitch_detector m)

enable_testing()
add_test(NAME pitch_detector_tests COMMAND pitch_detector_tests)
add_test(NAME midi_export_tests COMMAND midi_export_tests)

add_executable(voice_analysis_tests tests/test_voice_analysis.c)
target_link_libraries(voice_analysis_tests PRIVATE pitch_detector m)
add_test(NAME voice_analysis_tests COMMAND voice_analysis_tests)
