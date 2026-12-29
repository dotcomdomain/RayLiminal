cmake_minimum_required(VERSION 3.22)
project(rayliminal_kwin_pointer LANGUAGES CXX)

set(CMAKE_AUTOMOC ON)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(Qt6 REQUIRED COMPONENTS Widgets DBus Quick)
find_package(KWin 6.6 CONFIG REQUIRED)
add_library(rayliminal-pointer MODULE spatial_pointer.cpp)
target_link_libraries(rayliminal-pointer PRIVATE KWin::kwin)
set_target_properties(rayliminal-pointer PROPERTIES PREFIX "")
