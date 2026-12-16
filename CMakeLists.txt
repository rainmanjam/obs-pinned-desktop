cmake_minimum_required(VERSION 3.25)
if(NOT CMAKE_HOST_APPLE)
  message(FATAL_ERROR "The native plugin requires macOS. See prototypes/ for Windows and Linux.")
endif()
set(CMAKE_OSX_DEPLOYMENT_TARGET 15.0 CACHE STRING "Minimum macOS version")
project(pinned-desktop VERSION 0.2.0 LANGUAGES OBJC)
include(CTest)

set(OBS_APP "/Applications/OBS.app" CACHE PATH "OBS Studio 33.0.3 application")
set(frameworks "${OBS_APP}/Contents/Frameworks")
if(NOT EXISTS "${frameworks}/libobs.framework/libobs")
  message(FATAL_ERROR "Install OBS Studio or set OBS_APP to its application bundle")
endif()
execute_process(COMMAND "${CMAKE_SOURCE_DIR}/scripts/dependencies.sh" COMMAND_ERROR_IS_FATAL ANY)
file(WRITE "${CMAKE_BINARY_DIR}/obsconfig.h" "#define OBS_RELEASE_CANDIDATE 0\n#define OBS_BETA 0\n")
execute_process(COMMAND plutil -extract CFBundleShortVersionString raw "${CMAKE_SOURCE_DIR}/Sources/Info.plist"
                OUTPUT_VARIABLE bundle_version OUTPUT_STRIP_TRAILING_WHITESPACE COMMAND_ERROR_IS_FATAL ANY)
if(NOT PROJECT_VERSION STREQUAL bundle_version)
  message(FATAL_ERROR "CMake and Info.plist versions differ")
endif()

add_library(plugin-settings INTERFACE)
target_compile_options(plugin-settings INTERFACE -fobjc-arc -Wall -Wextra -Wno-unused-parameter "-F${frameworks}")
target_include_directories(plugin-settings INTERFACE Sources "${CMAKE_BINARY_DIR}")
target_include_directories(plugin-settings SYSTEM INTERFACE .deps/obs-studio/libobs .deps/simde)
target_link_libraries(plugin-settings INTERFACE "-framework AppKit" "-framework CoreGraphics"
  "-framework CoreImage" "-framework CoreMedia" "-framework CoreVideo" "-framework ScreenCaptureKit")

set(capture Sources/Pin.m Sources/Layout.m Sources/Targets.m)
add_library(pinned-desktop MODULE Sources/Plugin.m ${capture})
target_link_libraries(pinned-desktop PRIVATE plugin-settings "-F${frameworks}" "-framework libobs")
set_target_properties(pinned-desktop PROPERTIES
  PREFIX "" SUFFIX "" LIBRARY_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/pinned-desktop.plugin/Contents/MacOS"
  BUILD_WITH_INSTALL_RPATH TRUE INSTALL_RPATH "@executable_path/../Frameworks"
  LINK_DEPENDS "${CMAKE_SOURCE_DIR}/Sources/Info.plist;${CMAKE_SOURCE_DIR}/LICENSE")
set(bundle "${CMAKE_BINARY_DIR}/pinned-desktop.plugin")
add_custom_command(TARGET pinned-desktop POST_BUILD
  COMMAND "${CMAKE_COMMAND}" -E make_directory "${bundle}/Contents/Resources"
  COMMAND "${CMAKE_COMMAND}" -E copy "${CMAKE_SOURCE_DIR}/Sources/Info.plist" "${bundle}/Contents/"
  COMMAND "${CMAKE_COMMAND}" -E copy "${CMAKE_SOURCE_DIR}/LICENSE" "${bundle}/Contents/Resources/COPYING"
  COMMAND codesign --force --sign - "${bundle}"
  COMMAND codesign --verify --strict "${bundle}"
  VERBATIM)
install(DIRECTORY "${bundle}" DESTINATION . USE_SOURCE_PERMISSIONS)

if(BUILD_TESTING)
  add_executable(layout-test Tests/Layout.m Sources/Layout.m)
  target_compile_options(layout-test PRIVATE -UNDEBUG)
  target_link_libraries(layout-test PRIVATE plugin-settings)
  add_test(NAME layout COMMAND layout-test)
  add_executable(obs-smoke Tests/Smoke.m)
  target_compile_options(obs-smoke PRIVATE -UNDEBUG)
  target_link_libraries(obs-smoke PRIVATE plugin-settings "-F${frameworks}" "-framework libobs")
  set_target_properties(obs-smoke PROPERTIES BUILD_RPATH "${frameworks}")
  add_test(NAME libobs COMMAND obs-smoke "$<TARGET_FILE:pinned-desktop>")
endif()
