cmake_minimum_required(VERSION 3.14)
project(localsendup_native_checks LANGUAGES CXX)
enable_testing()

# The stream test includes mtp.cpp to exercise the private COM stream pump.
set(runner "${CMAKE_CURRENT_LIST_DIR}/../../app/windows/runner")
add_executable(test_mtp mtp_stream_test.cpp "${runner}/airhand_bridge.cpp" "${runner}/usb_network.cpp")
target_compile_features(test_mtp PRIVATE cxx_std_20)
target_compile_definitions(test_mtp PRIVATE NOMINMAX UNICODE _UNICODE _HAS_EXCEPTIONS=0)
target_compile_options(test_mtp PRIVATE /utf-8 /W4 /WX /wd4100)
target_link_libraries(test_mtp PRIVATE PortableDeviceGuids ole32 setupapi cfgmgr32 iphlpapi ws2_32 uuid)
add_test(NAME mtp_stream COMMAND test_mtp)

add_executable(test_bridge airhand_boundary_test.cpp)
target_compile_features(test_bridge PRIVATE cxx_std_20)
target_compile_definitions(test_bridge PRIVATE NOMINMAX UNICODE _UNICODE _HAS_EXCEPTIONS=0)
target_compile_options(test_bridge PRIVATE /utf-8 /W4 /WX /wd4100)
target_link_libraries(test_bridge PRIVATE iphlpapi ws2_32 advapi32)
add_test(NAME local_bridge COMMAND test_bridge)
