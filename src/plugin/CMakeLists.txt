cmake_minimum_required(VERSION 3.20)
project(macnux_stage LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 23)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

find_package(PkgConfig REQUIRED)
pkg_check_modules(HYPRLAND REQUIRED hyprland pixman-1 libdrm wayland-server)

add_library(macnux_stage SHARED
    main.cpp
    IpcServer.cpp
    StageRenderer.cpp
    StageManager.cpp
    TileSnapper.cpp
)

target_include_directories(macnux_stage PRIVATE ${HYPRLAND_INCLUDE_DIRS})
target_compile_options(macnux_stage PRIVATE -O2 -Wall -Wextra -Wno-unused-parameter)
if(CMAKE_CXX_COMPILER_ID STREQUAL "GNU")
    target_compile_options(macnux_stage PRIVATE --no-gnu-unique)
endif()
target_link_options(macnux_stage PRIVATE -Wl,-z,noexecstack)
target_link_libraries(macnux_stage PRIVATE ${HYPRLAND_LIBRARIES} GLESv2)
