cmake_minimum_required(VERSION 3.20)
project(NPPTextFX2 VERSION 1.0.1 LANGUAGES CXX OBJCXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_OBJCXX_STANDARD 17)
set(CMAKE_CXX_VISIBILITY_PRESET hidden)
set(CMAKE_OSX_DEPLOYMENT_TARGET "11.0")
set(CMAKE_OSX_ARCHITECTURES "arm64;x86_64")

set(NPP_MACOS_DIR "${CMAKE_SOURCE_DIR}/../../notepad-plus-plus-macos")
set(NPP_WIN_DIR "${CMAKE_SOURCE_DIR}/../../notepad-plus-plus")
set(SCINTILLA_INCLUDE "${NPP_WIN_DIR}/scintilla/include")
set(NPP_PLUGIN_INCLUDE "${NPP_MACOS_DIR}/src")

add_library(NPPTextFX2 SHARED src/NPPTextFX2.mm)

target_include_directories(NPPTextFX2 PRIVATE
    ${NPP_PLUGIN_INCLUDE}
    ${SCINTILLA_INCLUDE})

target_link_libraries(NPPTextFX2 PRIVATE "-framework Cocoa")

set_target_properties(NPPTextFX2 PROPERTIES
    PREFIX ""
    SUFFIX ".dylib"
    OUTPUT_NAME "NPPTextFX2")
# Stamp version into the dylib Mach-O current_version (Plugins Admin reads it).
target_link_options(NPPTextFX2 PRIVATE "-Wl,-current_version,${PROJECT_VERSION}")

set(PLUGIN_INSTALL_DIR "$ENV{HOME}/Library/Application Support/Nextpad++/plugins/NPPTextFX2")
install(TARGETS NPPTextFX2 DESTINATION "${PLUGIN_INSTALL_DIR}")
