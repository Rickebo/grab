cmake_minimum_required(VERSION 3.24)
project(grab VERSION 0.1.0 LANGUAGES CXX)

include(GNUInstallDirs)
include(CTest)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

find_package(Qt6 6.8 REQUIRED COMPONENTS Core Network)
find_package(LibArchive REQUIRED)

if(COMMAND qt_standard_project_setup)
    qt_standard_project_setup(REQUIRES 6.8)
endif()

add_library(grab-core STATIC
    client/core/archive.cpp
    client/core/config.cpp
    client/core/desktop_services.cpp
    client/core/upload.cpp
)
target_include_directories(grab-core PUBLIC client/core)
target_link_libraries(grab-core PUBLIC Qt6::Core Qt6::Network PRIVATE LibArchive::LibArchive)

add_executable(grab client/cli/main.cpp)
target_link_libraries(grab PRIVATE grab-core)
target_compile_definitions(grab PRIVATE GRAB_VERSION="${PROJECT_VERSION}")
install(TARGETS grab RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})

if(CMAKE_SYSTEM_NAME STREQUAL "Linux")
    install(FILES packaging/linux/grab-upload.desktop
        DESTINATION ${CMAKE_INSTALL_DATADIR}/kio/servicemenus
        PERMISSIONS OWNER_READ OWNER_WRITE OWNER_EXECUTE GROUP_READ GROUP_EXECUTE WORLD_READ WORLD_EXECUTE)
endif()

if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/client/qml/SettingsWindow.qml"
   AND EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/client/qml/SnipWindow.qml")
    find_package(Qt6 6.8 REQUIRED COMPONENTS Gui Qml Quick QuickControls2)
    qt_add_executable(grab-desktop
        client/desktop/main.cpp
        client/desktop/controllers.cpp
        client/platform/capture.cpp
    )
    target_include_directories(grab-desktop PRIVATE client/platform)
    target_link_libraries(grab-desktop PRIVATE grab-core Qt6::Gui Qt6::Qml Qt6::Quick Qt6::QuickControls2)
    if(CMAKE_SYSTEM_NAME STREQUAL "Linux")
        find_package(Qt6 6.8 REQUIRED COMPONENTS DBus)
        target_link_libraries(grab-desktop PRIVATE Qt6::DBus)
    endif()
    add_subdirectory(client/qml)
    install(TARGETS grab-desktop RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
endif()
