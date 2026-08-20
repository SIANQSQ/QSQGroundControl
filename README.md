**QGroundControl** (QGC) is a Ground Control Station (GCS) for UAVs, providing full flight control
and mission planning for any *MAVLink-enabled* drone, including *PX4* and *ArduPilot* platforms.

**QSQCroundControl** (QSQGC) is a Ground Control Station Based on QGroundControl.It has many convenient features that make it suitable for competition.
## Features

- **Mission planning** — plan, edit, and fly autonomous waypoint, survey, and structure-scan missions.
- **Live Fly View** — real-time flight display with map, instruments, and full vehicle telemetry.
- **Vehicle setup** — guided wizards for sensor calibration, radio, flight modes, and power.
- **Parameter tuning** — inspect and edit every vehicle parameter through the Fact System.
- **Video streaming** — GStreamer-based UDP RTP / RTSP video with recording in the Flight Display.
- **Multi-vehicle** — connect to and monitor multiple vehicles simultaneously.
- **MAVLink tooling** — built-in MAVLink Inspector, console, and log download/analysis.
- **Cross-platform** — Windows, macOS, Linux, Android, and iOS from a single codebase.

## Links

- [Official Website](http://qgroundcontrol.com)
- [User Manual](https://docs.qgroundcontrol.com/en/)
- [Developer Guide](https://dev.qgroundcontrol.com/en/) / [Build Instructions](https://dev.qgroundcontrol.com/en/getting_started/)
- [Discussion & Support](https://docs.qgroundcontrol.com/en/Support/Support.html)
- [Dronecode Discord](https://discord.com/channels/1022170275984457759/1022185820683255908)
- [Security Policy](.github/SECURITY.md)
- [Code of Conduct](.github/CODE_OF_CONDUCT.md)
- [License](https://github.com/mavlink/qgroundcontrol/blob/master/.github/COPYING.md)

## Changelog

### V1.0

- Changed the map tile loading mode to use offline mode by default, improving firmware loading speed.
- Set the map download priority to Low.

### V1.1

- Added a flight controller restart button to the home page.

### V1.2

- Improved the visual design.

### V1.3

- Added RTK solution data to the home page.
- Added battery level data to the home page.
- Added a startup sound.
- Added a sound indicating a successful RTK solution.
- Added a sound for the Ready state.

### V1.4

- Improved audio and other non-visual cues to make status indications clearer.

### V1.4.1

- Fixed the RTK lock notification sound.

### V1.5

- Added an NTRIP configuration panel to the home page.
- Redesigned the home page data panel for a cleaner appearance.

### V2.0

- Integrated all QSQDC features into the main QSQGC page.
- Updated the UI layout.

### V2.1

- Added two embedded terminals to the right side of the home page for connecting to onboard computers over SSH and running commands.
- Added an SSH button beside each terminal for configuring connection details and shortcut commands, enabling quick access to onboard computers.
- Added a video streaming window to the home page for remote camera monitoring.
- Fixed telemetry data overflowing its display panel.

### V2.2

- Added colored terminal output to make warnings and errors easier to identify.
- Made the terminal resizable.
- Removed the separate terminal input field to provide a more authentic terminal experience.
- Added support for Tab and arrow keys in the terminal.
- Added a preflight checklist.

### V2.3

- Fixed terminal bugs.
- Fixed the flight controller readiness condition in the preflight checklist.

### V2.4

- Added six configurable shortcut command buttons to the node terminal for quickly selecting different strategies.

> **Note:** V2.1 and later use an updated application directory structure. If an earlier version was installed before V2.1, uninstall it before installing the new version.
>
> V2.1 includes embedded terminals. The application must be run as an administrator for these terminals to work.

**The installation packages have also been updated on the resource site.**

## Download

[Download Now](http://storage.qsq.cool:5666/%E5%85%B1%E4%BA%AB%E7%A9%BA%E9%97%B4/%E8%88%AA%E6%A8%A1%E7%A4%BE/QSQ%20GroundControl)
