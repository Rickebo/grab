cmake_minimum_required(VERSION 3.24)
set(GRAB_BUILD_VERSION "0.1.0" CACHE STRING "Version reported by grab")
project(grab VERSION "${GRAB_BUILD_VERSION}" LANGUAGES CXX)

include(GNUInstallDirs)
include(CTest)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

find_package(Qt6 6.8 REQUIRED COMPONENTS Core Network)
find_package(LibArchive REQUIRED)

qt_standard_project_setup(REQUIRES 6.8)

option(GRAB_BUNDLE_QT "Deploy Qt and other desktop runtime dependencies" OFF)
if(GRAB_BUNDLE_QT AND CMAKE_SYSTEM_NAME STREQUAL "Linux")
    set(CMAKE_INSTALL_RPATH "$ORIGIN/../${CMAKE_INSTALL_LIBDIR}")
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
    install(FILES packaging/linux/grab.desktop DESTINATION ${CMAKE_INSTALL_DATADIR}/applications)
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
    file(GLOB_RECURSE grab_qml_components CONFIGURE_DEPENDS RELATIVE "${CMAKE_CURRENT_SOURCE_DIR}" client/qml/components/*.qml)
    set(grab_qml_files client/qml/SettingsWindow.qml client/qml/SnipWindow.qml ${grab_qml_components})
    foreach(qml_file IN LISTS grab_qml_files)
        file(RELATIVE_PATH alias "${CMAKE_CURRENT_SOURCE_DIR}/client/qml" "${CMAKE_CURRENT_SOURCE_DIR}/${qml_file}")
        set_source_files_properties("${qml_file}" PROPERTIES QT_RESOURCE_ALIAS "${alias}")
        if(alias STREQUAL "components/Theme.qml")
            set_source_files_properties("${qml_file}" PROPERTIES QT_QML_SINGLETON_TYPE TRUE)
        endif()
    endforeach()
    qt_add_qml_module(grab-desktop URI Grab QML_FILES ${grab_qml_files})
    install(TARGETS grab-desktop RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
    if(GRAB_BUNDLE_QT AND CMAKE_SYSTEM_NAME STREQUAL "Linux")
        qt_generate_deploy_qml_app_script(TARGET grab-desktop OUTPUT_SCRIPT qt_deploy_script NO_TRANSLATIONS)
        install(SCRIPT "${qt_deploy_script}")
    endif()
    if(BUILD_TESTING AND EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/client/qml/tests")
        find_package(Qt6 6.8 REQUIRED COMPONENTS QuickTest)
        qt_add_executable(grab-qml-tests tests/qml_runner.cpp)
        target_link_libraries(grab-qml-tests PRIVATE Qt6::QuickTest)
        add_test(NAME grab-desktop-ui COMMAND grab-qml-tests -input "${CMAKE_CURRENT_SOURCE_DIR}/client/qml/tests")
        set_tests_properties(grab-desktop-ui PROPERTIES
            ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software;QT_QUICK_CONTROLS_STYLE=Basic")
    endif()
endif()
