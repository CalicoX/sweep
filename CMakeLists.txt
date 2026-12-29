cmake_minimum_required(VERSION 3.21)
project(sweep LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()

find_package(Qt6 REQUIRED COMPONENTS Core Concurrent Gui Network Qml Quick QuickControls2 DBus Test QuickTest OpenGL ShaderTools)
find_program(NODE_EXECUTABLE NAMES node nodejs REQUIRED)

# Everything but main.cpp, shared by the app and the tests, so each source
# compiles once and a new file in src/ needs no line here.
file(GLOB sweep_sources CONFIGURE_DEPENDS src/*.cpp src/*.h)
list(REMOVE_ITEM sweep_sources ${CMAKE_SOURCE_DIR}/src/main.cpp)
add_library(sweep_core STATIC ${sweep_sources})
target_include_directories(sweep_core PUBLIC src)
target_link_libraries(sweep_core PUBLIC
  Qt6::Core Qt6::Concurrent Qt6::Gui Qt6::Network Qt6::Qml Qt6::Quick Qt6::QuickControls2 Qt6::DBus Qt6::OpenGL)
target_compile_options(sweep_core PUBLIC -Wall -Wextra)

# Three.js is only used by this offline asset build. The executable does
# not link a browser or require Node, npm packages or external files at runtime.
set(mesh_dir "${CMAKE_CURRENT_BINARY_DIR}/generated")
set(mesh_bin "${mesh_dir}/scene.bin")
set(mesh_header "${mesh_dir}/scene.inc")
add_custom_command(
  OUTPUT "${mesh_header}" "${mesh_bin}"
  COMMAND ${CMAKE_COMMAND} -E make_directory "${mesh_dir}"
  COMMAND "${NODE_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/src/scene/bake.cjs" "${mesh_bin}" "${mesh_header}"
  DEPENDS src/scene/bake.cjs src/scene/models.cjs src/web/three.bundle.min.js
  VERBATIM)
target_sources(sweep_core PRIVATE "${mesh_header}")
target_include_directories(sweep_core PRIVATE "${mesh_dir}")
qt_add_resources(sweep_core meshes PREFIX "/" BASE "${mesh_dir}" FILES "${mesh_bin}" OPTIONS --no-compress)

set(grain_tile "${mesh_dir}/grain.pgm")
add_custom_command(
  OUTPUT "${grain_tile}"
  COMMAND ${CMAKE_COMMAND} -E make_directory "${mesh_dir}"
  COMMAND "${NODE_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/src/grain.cjs" "${grain_tile}"
  DEPENDS src/grain.cjs
  VERBATIM)
qt_add_resources(sweep_core grain PREFIX "/" BASE "${mesh_dir}" FILES "${grain_tile}")

qt_add_shaders(sweep_core frost PREFIX "/" BASE "src"
  FILES src/frost.frag src/modal.frag)

add_executable(sweep src/main.cpp src/resources.qrc)
target_link_libraries(sweep PRIVATE sweep_core)
# Hyprland blurs translucent surfaces itself. Request a region explicitly
# on compositors that expose the KDE blur protocol.
find_package(KF6WindowSystem QUIET)
if(TARGET KF6::WindowSystem)
  target_link_libraries(sweep PRIVATE KF6::WindowSystem)
  target_compile_definitions(sweep PRIVATE SWEEP_BLUR_BEHIND)
endif()

# The tests load the real Main.qml, so they carry the resources too.
enable_testing()
add_executable(sweep_tests tests/sweep_tests.cpp src/resources.qrc)
target_link_libraries(sweep_tests PRIVATE sweep_core Qt6::Test Qt6::QuickTest)
add_test(NAME sweep_tests COMMAND sweep_tests)
set_tests_properties(sweep_tests PROPERTIES ENVIRONMENT QT_QPA_PLATFORM=offscreen)

# `cmake --install build --prefix ~/.local` puts the app in the launcher
# before it is packaged; a package installs the same files under /usr.
include(GNUInstallDirs)
install(TARGETS sweep RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
install(FILES share/sweep.desktop DESTINATION ${CMAKE_INSTALL_DATADIR}/applications)
install(FILES share/sweep.svg DESTINATION ${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps)
install(FILES LICENSE DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses/sweep)

install(DIRECTORY integration/stillpilot.manager DESTINATION ${CMAKE_INSTALL_DATADIR}/sweep)
install(FILES integration/stillpilot.manager/LICENSE DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses/sweep RENAME Performance-MIT)
install(FILES integration/manager-glass.lua DESTINATION ${CMAKE_INSTALL_DATADIR}/sweep)
# The Quickshell widget runs outside the executable's resource system.
set(panel_shader "${CMAKE_CURRENT_BINARY_DIR}/generated/lens.frag.qsb")
add_custom_command(OUTPUT "${panel_shader}"
  COMMAND Qt6::qsb --glsl "100 es,120,150" -o "${panel_shader}" "${CMAKE_CURRENT_SOURCE_DIR}/integration/lens.frag"
  DEPENDS integration/lens.frag VERBATIM)
add_custom_target(manager_lens ALL DEPENDS "${panel_shader}")
install(FILES "${panel_shader}" DESTINATION ${CMAKE_INSTALL_DATADIR}/sweep/stillpilot.manager)
install(FILES integration/BarSheet.qml integration/islands.patch integration/omassh.patch
  DESTINATION ${CMAKE_INSTALL_DATADIR}/sweep/bar)
