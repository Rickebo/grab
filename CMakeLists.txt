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
find_package(CURL 7.75 REQUIRED)

qt_standard_project_setup(REQUIRES 6.8)
if(APPLE)
    # Keep Qt's framework locations available in the staging bundle for macdeployqt.
    set(CMAKE_INSTALL_RPATH_USE_LINK_PATH TRUE)
endif()

add_library(grab-core STATIC
    client/core/archive.cpp
    client/core/config.cpp
    client/core/desktop_services.cpp
    client/core/login.cpp
    client/core/remote_upload.cpp
    client/core/upload.cpp
    client/core/upload_batch.cpp
)
target_include_directories(grab-core PUBLIC client/core)
target_link_libraries(grab-core PUBLIC Qt6::Core Qt6::Network PRIVATE LibArchive::LibArchive CURL::libcurl)

add_executable(grab client/cli/main.cpp)
target_link_libraries(grab PRIVATE grab-core)
target_compile_definitions(grab PRIVATE GRAB_VERSION="${PROJECT_VERSION}")
if(CMAKE_SYSTEM_NAME STREQUAL "Linux")
    install(FILES packaging/linux/grab.desktop DESTINATION ${CMAKE_INSTALL_DATADIR}/applications)
    install(FILES packaging/linux/grab.desktop DESTINATION ${CMAKE_INSTALL_DATADIR}/kglobalaccel)
    install(FILES packaging/linux/grab-upload.desktop
        DESTINATION ${CMAKE_INSTALL_DATADIR}/kio/servicemenus
        PERMISSIONS OWNER_READ OWNER_WRITE OWNER_EXECUTE GROUP_READ GROUP_EXECUTE WORLD_READ WORLD_EXECUTE)
endif()

find_package(Qt6 6.8 REQUIRED COMPONENTS Widgets Gui Qml Quick QuickControls2)
add_library(grab-capture STATIC client/platform/capture.cpp)
target_include_directories(grab-capture PUBLIC client/platform)
target_link_libraries(grab-capture PUBLIC Qt6::Gui)
if(APPLE)
    find_library(CoreGraphics CoreGraphics REQUIRED)
    target_link_libraries(grab-capture PRIVATE ${CoreGraphics})
endif()
if(CMAKE_SYSTEM_NAME STREQUAL "Linux")
    find_package(Qt6 6.8 REQUIRED COMPONENTS DBus)
    find_package(PkgConfig REQUIRED)
    pkg_check_modules(PipeWire REQUIRED IMPORTED_TARGET libpipewire-0.3)
    target_sources(grab-capture PRIVATE client/platform/window_portal.cpp)
    target_link_libraries(grab-capture PRIVATE Qt6::DBus PkgConfig::PipeWire)
endif()
add_library(grab-controllers STATIC client/desktop/controllers.cpp client/desktop/history.cpp)
target_include_directories(grab-controllers PUBLIC client/desktop)
target_link_libraries(grab-controllers PUBLIC grab-core Qt6::Gui)
qt_add_executable(grab-desktop WIN32 MACOSX_BUNDLE client/desktop/main.cpp client/desktop/file_upload.cpp)
target_link_libraries(grab-desktop PRIVATE grab-controllers grab-capture Qt6::Widgets Qt6::Qml Qt6::Quick Qt6::QuickControls2)
set_target_properties(grab-desktop PROPERTIES
    MACOSX_BUNDLE_BUNDLE_NAME Grab
    MACOSX_BUNDLE_GUI_IDENTIFIER com.rickebo.grab
    MACOSX_BUNDLE_SHORT_VERSION_STRING "${PROJECT_VERSION}"
    MACOSX_BUNDLE_BUNDLE_VERSION "${PROJECT_VERSION}")
if(APPLE)
    enable_language(OBJCXX)
    target_sources(grab-desktop PRIVATE client/platform/finder_service.mm)
    target_include_directories(grab-desktop PRIVATE client/platform)
    target_compile_options(grab-desktop PRIVATE $<$<COMPILE_LANGUAGE:OBJCXX>:-fobjc-arc>)
    find_library(AppKit AppKit REQUIRED)
    target_link_libraries(grab-desktop PRIVATE ${AppKit})
    set_target_properties(grab-desktop PROPERTIES
        OBJCXX_STANDARD 20
        OBJCXX_STANDARD_REQUIRED ON
        MACOSX_BUNDLE_INFO_PLIST "${CMAKE_CURRENT_SOURCE_DIR}/packaging/macos/Info.plist.in")
endif()
file(GLOB_RECURSE grab_qml_support CONFIGURE_DEPENDS RELATIVE "${CMAKE_CURRENT_SOURCE_DIR}"
    client/qml/components/*.qml client/qml/logic/*.js)
set(grab_qml_files client/qml/SettingsWindow.qml client/qml/HistoryWindow.qml client/qml/SnipWindow.qml ${grab_qml_support})
foreach(qml_file IN LISTS grab_qml_files)
    file(RELATIVE_PATH alias "${CMAKE_CURRENT_SOURCE_DIR}/client/qml" "${CMAKE_CURRENT_SOURCE_DIR}/${qml_file}")
    set_source_files_properties("${qml_file}" PROPERTIES QT_RESOURCE_ALIAS "${alias}")
    if(alias STREQUAL "components/Theme.qml")
        set_source_files_properties("${qml_file}" PROPERTIES QT_QML_SINGLETON_TYPE TRUE)
    endif()
endforeach()
set(QT_QML_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/qml")
qt_add_qml_module(grab-desktop URI Grab QML_FILES ${grab_qml_files})
if(CMAKE_SYSTEM_NAME STREQUAL "Linux")
    qt_add_resources(grab-desktop grab_kde_overlay
        PREFIX "/grab" BASE client/platform FILES client/platform/KdeOverlay.qml)
endif()
install(TARGETS grab-desktop
    BUNDLE DESTINATION .
    RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
if(APPLE)
    install(TARGETS grab RUNTIME DESTINATION grab-desktop.app/Contents/MacOS)
    add_executable(grab-shortcut client/platform/shortcut_macos.mm)
    set_target_properties(grab-shortcut PROPERTIES OBJCXX_STANDARD 20 OBJCXX_STANDARD_REQUIRED ON)
    find_library(Carbon Carbon REQUIRED)
    target_link_libraries(grab-shortcut PRIVATE ${AppKit} ${Carbon})
    install(TARGETS grab-shortcut RUNTIME DESTINATION grab-desktop.app/Contents/MacOS)
    install(PROGRAMS packaging/macos/install-shortcut.sh DESTINATION grab-desktop.app/Contents/Resources)
else()
    install(TARGETS grab RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
endif()
if(WIN32)
    add_executable(grab-shortcut WIN32 client/platform/shortcut_windows.cpp)
    target_link_libraries(grab-shortcut PRIVATE user32)
    install(TARGETS grab-shortcut RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
endif()
if(MSVC)
    include(InstallRequiredSystemLibraries)
endif()

if(BUILD_TESTING)
    add_executable(grab-window-fixture tests/window_fixture.cpp)
    target_link_libraries(grab-window-fixture PRIVATE Qt6::Gui)
    find_package(Qt6 6.8 REQUIRED COMPONENTS Test QuickTest)
    qt_add_executable(grab-upload-tests tests/upload_batch_test.cpp)
    target_link_libraries(grab-upload-tests PRIVATE grab-core Qt6::Test)
    add_test(NAME grab-upload-batch COMMAND grab-upload-tests)
    qt_add_executable(grab-capture-tests tests/capture_test.cpp)
    target_link_libraries(grab-capture-tests PRIVATE grab-capture Qt6::Test)
    add_test(NAME grab-capture-geometry COMMAND grab-capture-tests)
    qt_add_executable(grab-qml-tests tests/qml_runner.cpp)
    target_link_libraries(grab-qml-tests PRIVATE Qt6::QuickTest)
    add_test(NAME grab-desktop-ui COMMAND grab-qml-tests -input "${CMAKE_CURRENT_SOURCE_DIR}/client/qml/tests")
    set_tests_properties(grab-desktop-ui PROPERTIES
        ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software;QT_QUICK_CONTROLS_STYLE=Basic")
    qt_add_executable(grab-desktop-integration tests/desktop_integration.cpp)
    target_link_libraries(grab-desktop-integration PRIVATE grab-controllers Qt6::Qml Qt6::Quick Qt6::QuickTest)
endif()
