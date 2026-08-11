# ============================================================================
# Drone Control Module
# Network-based drone control via HTTP and UDP telemetry
# ============================================================================

target_sources(${CMAKE_PROJECT_NAME}
    PRIVATE
        DroneControllerBackend.cc
        DroneControllerBackend.h
        EmbeddedTerminal.cc
        EmbeddedTerminal.h
)

target_include_directories(${CMAKE_PROJECT_NAME} PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})

# QML page resource - loaded via MainWindow.showTool()
qt_add_resources(QGroundControlModule dronecontrol_resources
    PREFIX /qml
    BASE "${CMAKE_CURRENT_SOURCE_DIR}"
    FILES
        DroneControlPage.qml
        EmbeddedTerminalPanel.qml
        TakeoffChecklistPanel.qml
)

target_link_libraries(${CMAKE_PROJECT_NAME}
    PRIVATE
        Qt6::Network
)
