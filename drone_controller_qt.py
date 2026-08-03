# -*- coding: utf-8 -*-
"""
无人机 PyQt5 控制台 — Cyberpunk 霓虹风格
========================================

运行方式:
    python drone_controller_qt.py

接口约定:
    http://<ip>:<port>/setstat?newstate=<状态值>

目标控制:
    位置控制: http://<ip>:<port>/setgoal?mode=0&px=<PX>&py=<PY>&pz=<PZ>
    速度控制: http://<ip>:<port>/setgoal?mode=1&vx=<VX>&vy=<VY>&pz=<PZ>

PID 调参:
    http://<ip>:<port>/setpid?kp=<KP>&ki=<KI>&kd=<KD>&deadzone=<DZ>&limit=<LIMIT>

舵机控制:
    http://<ip>:<port>/throw?id=<ID>
"""

from __future__ import annotations

import ctypes
import json
import os
import queue
import socket
import sys
import threading
import time
from dataclasses import dataclass
from datetime import datetime
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode
from urllib.request import ProxyHandler, Request, build_opener

import pythoncom
import win32com.client

from PyQt5.QtCore import (
    QMutex, QMutexLocker, QThread, QTimer, Qt, pyqtSignal, pyqtSlot,
)
from PyQt5.QtGui import QColor, QPalette, QTextCursor
from PyQt5.QtWidgets import (
    QApplication, QFrame, QGridLayout, QGroupBox, QHBoxLayout,
    QLabel, QLineEdit, QMainWindow, QPlainTextEdit,
    QPushButton, QScrollArea, QTabWidget, QVBoxLayout, QWidget,
)

# ── 无人机状态定义 ──────────────────────────────────────
DRONE_STATES = [
    ("空状态 NONE", -1),
    ("等待 WAITING", 0),
    ("起飞 TAKEOFF", 1),
    ("目标飞行 GOAL", 2),
    ("返航 RETURN", 3),
    ("降落 LAND", 4),
    ("侦察 ZHENCHA", 5),
    ("瞄准 MIAOZHUN", 6),
]


@dataclass(frozen=True)
class RequestResult:
    ok: bool
    url: str
    message: str


# ══════════════════════════════════════════════════════════
# ── Cyberpunk 霓虹 QSS 样式表 ──────────────────────────
# ══════════════════════════════════════════════════════════
QSS = """
/* ── 全局基础 ── */
QMainWindow {
    background-color: #080611;
}
QWidget {
    background-color: #080611;
    color: #efedf5;
    font-family: "Microsoft YaHei UI", "Segoe UI", sans-serif;
    font-size: 16px;
}

/* ── 标签：透明背景，继承父容器色 ── */
QLabel {
    background-color: transparent;
    border: none;
}

/* ── 分组框 (卡片) ── */
QGroupBox {
    background-color: #100c1d;
    border: 1px solid #3a3358;
    border-radius: 10px;
    margin-top: 22px;
    padding: 22px 17px 17px 17px;
    font-size: 17px;
    font-weight: bold;
    color: #00ffc8;
}
QGroupBox::title {
    subcontrol-origin: margin;
    subcontrol-position: top left;
    padding: 4px 14px;
    background-color: #100c1d;
    border: 1px solid #3a3358;
    border-radius: 6px;
    color: #00ffc8;
}

/* ── 输入框 ── */
QLineEdit {
    background-color: #0a0715;
    color: #f0ecff;
    border: 1px solid #3a3358;
    border-radius: 6px;
    padding: 8px 12px;
    font-family: "Consolas", "Courier New", monospace;
    font-size: 16px;
    selection-background-color: #00ffc8;
    selection-color: #001a16;
}
QLineEdit:focus {
    border: 1px solid #00ffc8;
    background-color: #0d0a1c;
}

/* ── 按钮通用 ── */
QPushButton {
    background-color: #1a1530;
    color: #d4d0e8;
    border: 1px solid #3a3358;
    border-radius: 7px;
    padding: 8px 16px;
    font-size: 16px;
    font-weight: bold;
}
QPushButton:hover {
    background-color: #262045;
    border: 1px solid #00ffc8;
}
QPushButton:pressed {
    background-color: #130f26;
}

/* ── 主操作按钮 (霓虹青) ── */
QPushButton[cssClass="primary"] {
    background-color: #00ffc8;
    color: #001a16;
    border: 1px solid #00ffc8;
    font-weight: bold;
}
QPushButton[cssClass="primary"]:hover {
    background-color: #33ffd5;
    border: 1px solid #66ffe0;
}
QPushButton[cssClass="primary"]:pressed {
    background-color: #00cc9f;
}

/* ── 危险按钮 (霓虹粉) ── */
QPushButton[cssClass="danger"] {
    background-color: #ff2d78;
    color: #1a0010;
    border: 1px solid #ff2d78;
    font-weight: bold;
}
QPushButton[cssClass="danger"]:hover {
    background-color: #ff5c99;
    border: 1px solid #ff80b3;
}
QPushButton[cssClass="danger"]:pressed {
    background-color: #cc2460;
}

/* ── 成功按钮 (翠绿) ── */
QPushButton[cssClass="success"] {
    background-color: #00e676;
    color: #001a0a;
    border: 1px solid #00e676;
    font-weight: bold;
}
QPushButton[cssClass="success"]:hover {
    background-color: #33ee91;
    border: 1px solid #66f2ad;
}
QPushButton[cssClass="success"]:pressed {
    background-color: #00b85e;
}

/* ── 模式按钮 ── */
QPushButton[cssClass="mode"] {
    background-color: #1a1530;
    color: #d4d0e8;
    border: 1px solid #3a3358;
}

/* ── 选项卡 ── */
QTabWidget::pane {
    background-color: #100c1d;
    border: 1px solid #3a3358;
    border-radius: 7px;
    top: -1px;
}
QTabBar::tab {
    background-color: #0a0714;
    color: #928dab;
    border: 1px solid #3a3358;
    border-bottom: none;
    border-top-left-radius: 8px;
    border-top-right-radius: 8px;
    padding: 11px 26px;
    font-weight: bold;
    font-size: 14px;
    margin-right: 2px;
}
QTabBar::tab:selected {
    background-color: #100c1d;
    color: #00ffc8;
    border-bottom: 2px solid #00ffc8;
}
QTabBar::tab:hover:!selected {
    background-color: #181430;
    color: #c8c4d4;
}

/* ── 日志文本框 ── */
QPlainTextEdit {
    background-color: #080511;
    color: #f0ecff;
    border: 1px solid #3a3358;
    border-radius: 6px;
    font-family: "Cascadia Code", "Consolas", monospace;
    font-size: 14px;
    selection-background-color: #3a3358;
    selection-color: #ffffff;
}

/* ── 滚动条 ── */
QScrollBar:vertical {
    background-color: #0a0714;
    width: 10px;
    border-radius: 5px;
    margin: 0;
}
QScrollBar::handle:vertical {
    background-color: #3a3358;
    border-radius: 5px;
    min-height: 38px;
}
QScrollBar::handle:vertical:hover {
    background-color: #4d4570;
}
QScrollBar::add-line:vertical, QScrollBar::sub-line:vertical {
    height: 0px;
}

/* ── 状态标签 ── */
QLabel[cssClass="status-ready"] { color: #00ffc8; }
QLabel[cssClass="status-ok"]    { color: #00e676; }
QLabel[cssClass="status-err"]   { color: #ff2d78; }
QLabel[cssClass="muted"]        { color: #928dab; font-size: 14px; }
QLabel[cssClass="title"]        { color: #ffffff; font-size: 26px; font-weight: bold; }

/* ── 分隔线 ── */
QFrame[cssClass="separator"] {
    background-color: #3a3358;
    max-height: 1px;
    border: none;
}

/* ── 滚动区域 ── */
QScrollArea {
    background-color: transparent;
    border: none;
}
"""


# ══════════════════════════════════════════════════════════
# ── 请求工作线程 ───────────────────────────────────────
# ══════════════════════════════════════════════════════════
class RequestWorker(QThread):
    result_ready = pyqtSignal(RequestResult)

    def __init__(self) -> None:
        super().__init__()
        self._queue: queue.Queue[tuple[str, float]] = queue.Queue()
        self._running = True

    def enqueue(self, url: str, timeout: float) -> None:
        self._queue.put((url, timeout))

    def stop(self) -> None:
        self._running = False
        self._queue.put(("", 0))
        self.wait(2000)

    def run(self) -> None:
        opener = build_opener(ProxyHandler({}))
        while self._running:
            try:
                url, timeout = self._queue.get(timeout=0.5)
            except queue.Empty:
                continue
            if not url:
                continue
            request = Request(
                url, method="GET",
                headers={"User-Agent": "PyQtDroneControl/3.0"},
            )
            try:
                with opener.open(request, timeout=timeout) as response:
                    body = response.read(800).decode("utf-8", errors="replace").strip()
                    code = getattr(response, "status", response.getcode())
                    msg = f"HTTP {code}"
                    if body:
                        msg += f" | {body}"
                    self.result_ready.emit(RequestResult(True, url, msg))
            except HTTPError as exc:
                body = exc.read(800).decode("utf-8", errors="replace").strip()
                msg = f"HTTP {exc.code}"
                if body:
                    msg += f" | {body}"
                self.result_ready.emit(RequestResult(False, url, msg))
            except URLError as exc:
                self.result_ready.emit(RequestResult(False, url, f"连接失败: {exc.reason}"))
            except TimeoutError:
                self.result_ready.emit(RequestResult(False, url, "连接超时"))
            except Exception as exc:  # noqa: BLE001
                self.result_ready.emit(RequestResult(False, url, f"请求异常: {exc}"))


# ══════════════════════════════════════════════════════════
# ── 主窗口 ──────────────────────────────────────────────
# ══════════════════════════════════════════════════════════
class DroneControlWindow(QMainWindow):
    def __init__(self) -> None:
        super().__init__()
        self.setWindowTitle("DUT 无人机控制台 V3.0")
        self.setMinimumSize(1224, 936)
        self.resize(1559, 936)

        self._worker = RequestWorker()
        self._worker.result_ready.connect(self._on_result)
        self._worker.start()

        self._telem_running = False
        self._telem_sock: socket.socket | None = None
        self._telem_mutex = QMutex()
        self._telem_data: dict = {}
        self._telem_packet_count = 0
        self._telem_start_time = 0.0

        self._build_ui()
        self._apply_theme()

        self._telem_timer = QTimer(self)
        self._telem_timer.timeout.connect(self._refresh_telem_ui)
        self._telem_timer.start(100)

    def _apply_theme(self) -> None:
        self.setStyleSheet(QSS)
        palette = self.palette()
        palette.setColor(QPalette.Window, QColor("#080611"))
        palette.setColor(QPalette.WindowText, QColor("#efedf5"))
        palette.setColor(QPalette.Base, QColor("#0a0715"))
        palette.setColor(QPalette.Text, QColor("#f0ecff"))
        palette.setColor(QPalette.Button, QColor("#1a1530"))
        palette.setColor(QPalette.ButtonText, QColor("#d4d0e8"))
        palette.setColor(QPalette.Highlight, QColor("#00ffc8"))
        palette.setColor(QPalette.HighlightedText, QColor("#001a16"))
        self.setPalette(palette)

    def _build_ui(self) -> None:
        central = QWidget()
        self.setCentralWidget(central)
        root_layout = QVBoxLayout(central)
        root_layout.setContentsMargins(19, 14, 19, 14)
        root_layout.setSpacing(14)

        # 标题栏
        title_frame = QHBoxLayout()
        title_label = QLabel("🚁 无人机控制台")
        title_label.setProperty("cssClass", "title")
        title_frame.addWidget(title_label)
        version_label = QLabel("")
        version_label.setProperty("cssClass", "muted")
        version_label.setContentsMargins(12, 10, 0, 0)
        title_frame.addWidget(version_label)
        title_frame.addStretch()
        root_layout.addLayout(title_frame)

        # 连接栏
        root_layout.addWidget(self._build_connection_panel())

        # 主控制区
        main_area = QHBoxLayout()
        main_area.setSpacing(14)

        left_col = QVBoxLayout()
        left_col.setSpacing(14)
        left_col.addWidget(self._build_mode_panel(), stretch=0)
        left_col.addWidget(self._build_log_panel(), stretch=1)
        main_area.addLayout(left_col, stretch=2)

        right_col = QVBoxLayout()
        right_col.setSpacing(14)
        right_col.addWidget(self._build_goal_panel(), stretch=0)
        right_col.addWidget(self._build_tab_panel(), stretch=1)
        main_area.addLayout(right_col, stretch=1)

        root_layout.addLayout(main_area, stretch=1)
        root_layout.addWidget(self._build_status_bar())

    def _build_connection_panel(self) -> QGroupBox:
        group = QGroupBox("🔗 连接配置")
        layout = QGridLayout(group)
        layout.setSpacing(6)

        layout.addWidget(QLabel("无人机 IP"), 0, 0)
        self.ip_edit = QLineEdit("192.168.0.101")
        self.ip_edit.setFixedWidth(168)
        layout.addWidget(self.ip_edit, 0, 1)

        drone1_btn = QPushButton("1号")
        drone1_btn.setProperty("cssClass", "success")
        drone1_btn.clicked.connect(lambda: self._set_drone_ip(1))
        layout.addWidget(drone1_btn, 0, 2)

        drone2_btn = QPushButton("2号")
        drone2_btn.setProperty("cssClass", "primary")
        drone2_btn.clicked.connect(lambda: self._set_drone_ip(2))
        layout.addWidget(drone2_btn, 0, 3)

        layout.addWidget(QLabel("端口"), 0, 4)
        self.port_edit = QLineEdit("8880")
        self.port_edit.setFixedWidth(72)
        layout.addWidget(self.port_edit, 0, 5)

        layout.addWidget(QLabel("超时(s)"), 0, 6)
        self.timeout_edit = QLineEdit("3")
        self.timeout_edit.setFixedWidth(48)
        layout.addWidget(self.timeout_edit, 0, 7)

        layout.setColumnStretch(8, 1)

        self.status_icon = QLabel("●")
        self.status_icon.setProperty("cssClass", "status-ready")
        self.status_icon.setStyleSheet("font-size: 22px; font-weight: bold;")
        layout.addWidget(self.status_icon, 0, 9)

        self.status_text = QLabel("就绪")
        self.status_text.setProperty("cssClass", "status-ready")
        layout.addWidget(self.status_text, 0, 10)

        self.last_url_label = QLabel("─ 等待指令 ─")
        self.last_url_label.setProperty("cssClass", "muted")
        layout.addWidget(self.last_url_label, 0, 11, Qt.AlignRight)

        return group

    def _build_mode_panel(self) -> QGroupBox:
        group = QGroupBox("📡 模式控制")
        layout = QGridLayout(group)
        layout.setSpacing(10)

        for index, (label, value) in enumerate(DRONE_STATES):
            btn = QPushButton(f"{label}  ({value})")
            if value in (3, 4):
                btn.setProperty("cssClass", "danger")
            elif value in (1, 2):
                btn.setProperty("cssClass", "primary")
            elif value == 5 or value == 6:
                btn.setProperty("cssClass", "success")
            else:
                btn.setProperty("cssClass", "mode")
            btn.clicked.connect(lambda _, s=value: self._send_state(s))
            row, col = divmod(index, 2)
            layout.addWidget(btn, row, col)

        return group

    def _build_log_panel(self) -> QGroupBox:
        group = QGroupBox("📋 请求日志")
        layout = QVBoxLayout(group)
        layout.setContentsMargins(10, 5, 10, 10)
        layout.setSpacing(7)

        header = QHBoxLayout()
        header.addWidget(QLabel("实时输出"))
        header.addStretch()
        mute = QLabel("Cascadia Code · 14px")
        mute.setProperty("cssClass", "muted")
        header.addWidget(mute)
        layout.addLayout(header)

        self.log_box = QPlainTextEdit()
        self.log_box.setReadOnly(True)
        self.log_box.setMaximumBlockCount(500)
        layout.addWidget(self.log_box)

        return group

    def _build_goal_panel(self) -> QGroupBox:
        group = QGroupBox("🎯 目标控制 /setgoal")
        layout = QVBoxLayout(group)
        layout.setSpacing(10)

        grid = QGridLayout()
        grid.setSpacing(7)
        grid.addWidget(QLabel("位置模式 (mode=0)"), 0, 0, 1, 2)
        grid.addWidget(QLabel("速度模式 (mode=1)"), 0, 2, 1, 2)

        labels_map = [("px", "vx"), ("py", "vy"), ("pz", "pz")]
        self._pos_edits: list[QLineEdit] = []
        self._vel_edits: list[QLineEdit] = []
        defaults_pos = ["0", "0", "2"]
        defaults_vel = ["0", "0", "2"]

        for r, (pl, vl) in enumerate(labels_map, start=1):
            grid.addWidget(QLabel(pl), r, 0)
            pe = QLineEdit(defaults_pos[r - 1])
            pe.setFixedWidth(84)
            grid.addWidget(pe, r, 1)
            self._pos_edits.append(pe)

            grid.addWidget(QLabel(vl), r, 2)
            ve = QLineEdit(defaults_vel[r - 1])
            ve.setFixedWidth(84)
            grid.addWidget(ve, r, 3)
            self._vel_edits.append(ve)

        layout.addLayout(grid)

        btn_row = QHBoxLayout()
        pos_btn = QPushButton("🚀 发送位置控制")
        pos_btn.setProperty("cssClass", "primary")
        pos_btn.clicked.connect(self._send_position_control)
        btn_row.addWidget(pos_btn)

        vel_btn = QPushButton("💨 发送速度控制")
        vel_btn.setProperty("cssClass", "primary")
        vel_btn.clicked.connect(self._send_velocity_control)
        btn_row.addWidget(vel_btn)
        layout.addLayout(btn_row)

        return group

    def _build_tab_panel(self) -> QTabWidget:
        tabs = QTabWidget()

        # PID 页
        pid_page = QWidget()
        pid_layout = QGridLayout(pid_page)
        pid_layout.setSpacing(10)

        pid_fields = [
            ("kp", "2.0"), ("ki", "0.05"), ("kd", "0.1"),
            ("deadzone", "0.05"), ("limit", "50.0"),
        ]
        self._pid_edits: dict[str, QLineEdit] = {}
        for i, (name, default) in enumerate(pid_fields):
            pid_layout.addWidget(QLabel(name), i, 0)
            edit = QLineEdit(default)
            edit.setFixedWidth(144)
            pid_layout.addWidget(edit, i, 1)
            self._pid_edits[name] = edit

        send_pid_btn = QPushButton("📤 发送 PID 参数")
        send_pid_btn.setProperty("cssClass", "success")
        send_pid_btn.clicked.connect(self._send_pid)
        pid_layout.addWidget(send_pid_btn, len(pid_fields), 0, 1, 2)
        pid_layout.setRowStretch(len(pid_fields) + 1, 1)
        tabs.addTab(pid_page, "  📐 PID 调参  ")

        # 舵机页
        servo_page = QWidget()
        servo_layout = QGridLayout(servo_page)
        servo_layout.setSpacing(10)

        servo_buttons = [
            ("1号开关", 1, "mode"),
            ("2号开关", 2, "mode"),
            ("1号开", 3, "primary"),
            ("1号关", 4, "danger"),
            ("2号开", 5, "primary"),
            ("2号关", 6, "danger"),
            ("同时开12", 7, "success"),
            ("同时关12", 8, "danger"),
        ]
        for i, (text, sid, cls_name) in enumerate(servo_buttons):
            btn = QPushButton(text)
            btn.setProperty("cssClass", cls_name)
            btn.clicked.connect(lambda _, s=sid: self._send_throw(s))
            row, col = divmod(i, 2)
            servo_layout.addWidget(btn, row, col)

        servo_layout.setRowStretch(4, 1)
        tabs.addTab(servo_page, "  ⚙ 舵机控制  ")

        # 遥测页
        tabs.addTab(self._build_telemetry_page(), "  📊 遥测数据  ")

        return tabs

    def _build_telemetry_page(self) -> QWidget:
        page = QWidget()
        layout = QVBoxLayout(page)
        layout.setSpacing(12)

        ctrl = QHBoxLayout()
        ctrl.addWidget(QLabel("UDP 端口"))
        self.telem_port_edit = QLineEdit("18881")
        self.telem_port_edit.setFixedWidth(84)
        ctrl.addWidget(self.telem_port_edit)

        self.telem_toggle_btn = QPushButton("▶ 启动监听")
        self.telem_toggle_btn.setProperty("cssClass", "success")
        self.telem_toggle_btn.clicked.connect(self._toggle_telemetry)
        ctrl.addWidget(self.telem_toggle_btn)

        self.telem_stat_label = QLabel("等待启动...")
        self.telem_stat_label.setProperty("cssClass", "muted")
        ctrl.addWidget(self.telem_stat_label)
        ctrl.addStretch()
        layout.addLayout(ctrl)

        status_grid = QGridLayout()
        status_grid.setSpacing(5)

        self._telem_connected_label = QLabel("--")
        self._telem_armed_label = QLabel("--")
        self._telem_mode_label = QLabel("--")
        self._telem_state_label = QLabel("--")

        items = [
            ("MAVROS:", self._telem_connected_label),
            ("ARMED:", self._telem_armed_label),
            ("模式:", self._telem_mode_label),
            ("状态:", self._telem_state_label),
        ]
        for i, (title, lbl) in enumerate(items):
            status_grid.addWidget(QLabel(title), 0, i * 2)
            lbl.setStyleSheet(
                "font-family: Consolas; font-size: 16px; font-weight: bold; "
                "background-color: transparent;"
            )
            status_grid.addWidget(lbl, 0, i * 2 + 1)

        layout.addLayout(status_grid)

        data_grid = QGridLayout()
        data_grid.setSpacing(5)
        data_grid.addWidget(QLabel("位置"), 0, 0, 1, 2)
        data_grid.addWidget(QLabel("速度"), 0, 2, 1, 2)

        data_fields = [
            ("pos_x", "X (m)"), ("pos_y", "Y (m)"), ("pos_z", "Z (m)"),
            ("vel_x", "VX (m/s)"), ("vel_y", "VY (m/s)"), ("vel_z", "VZ (m/s)"),
            ("initial_yaw", "Yaw (rad)"),
        ]
        self._telem_value_labels: dict[str, QLabel] = {}
        for i, (key, label_text) in enumerate(data_fields[:6]):
            row = i // 2
            col_offset = (i % 2) * 2
            data_grid.addWidget(QLabel(label_text), row + 1, col_offset)
            lbl = QLabel("--")
            lbl.setStyleSheet(
                "font-family: Consolas; font-size: 14px; font-weight: bold; "
                "background-color: transparent;"
            )
            data_grid.addWidget(lbl, row + 1, col_offset + 1)
            self._telem_value_labels[key] = lbl

        data_grid.addWidget(QLabel("Yaw (rad)"), 4, 0)
        yaw_lbl = QLabel("--")
        yaw_lbl.setStyleSheet(
            "font-family: Consolas; font-size: 14px; font-weight: bold; "
            "background-color: transparent;"
        )
        data_grid.addWidget(yaw_lbl, 4, 1)
        self._telem_value_labels["initial_yaw"] = yaw_lbl

        data_grid.addWidget(QLabel("时间戳"), 4, 2)
        ts_lbl = QLabel("--")
        ts_lbl.setStyleSheet(
            "font-family: Consolas; font-size: 14px; font-weight: bold; "
            "background-color: transparent;"
        )
        data_grid.addWidget(ts_lbl, 4, 3)
        self._telem_value_labels["ts"] = ts_lbl

        layout.addLayout(data_grid)
        layout.addStretch()
        return page

    def _build_status_bar(self) -> QFrame:
        sep = QFrame()
        sep.setProperty("cssClass", "separator")
        sep.setFixedHeight(1)
        return sep

    # ── TTS / 语音 ────────────────────────────────────────
    def _append_log(self, text: str) -> None:
        ts = datetime.now().strftime("%H:%M:%S")
        self.log_box.appendPlainText(f"[{ts}] {text}")
        cursor = self.log_box.textCursor()
        cursor.movePosition(QTextCursor.End)
        self.log_box.setTextCursor(cursor)

    # ── 发送方法 ───────────────────────────────────────
    def _send_state(self, newstate: int) -> None:
        state_name_map = {-1: "无状态", 0: "等待中", 1: "起飞", 2: "目标飞行", 3: "返航", 4: "降落", 5: "侦察", 6: "瞄准"}
        text = state_name_map.get(newstate, f"切换状态 {newstate}")
        self._speak_text(text)
        if newstate == 1:  # TAKEOFF
            self._play_takeoff_sound()
        self._send_async("/setstat", {"newstate": str(newstate)})

    @staticmethod
    def _get_base_path() -> str:
        """获取资源根目录（兼容 PyInstaller 打包，返回 exe 所在目录以便自定义音频）"""
        if getattr(sys, "frozen", False):
            return os.path.dirname(sys.executable)
        return os.path.dirname(__file__)

    def _play_takeoff_sound(self) -> None:
        """在独立线程中播放起飞音效，与 HTTP 请求同时进行"""
        def _play() -> None:
            sound_path = os.path.join(self._get_base_path(), "snd", "start.mp3")
            try:
                ctypes.windll.winmm.mciSendStringW(
                    "close takeoff_mp3", None, 0, None,
                )
                ctypes.windll.winmm.mciSendStringW(
                    f'open "{sound_path}" type mpegvideo alias takeoff_mp3',
                    None, 0, None,
                )
                ctypes.windll.winmm.mciSendStringW(
                    "play takeoff_mp3", None, 0, None,
                )
            except Exception:
                pass

        threading.Thread(target=_play, daemon=True).start()

    @staticmethod
    def _speak_text(text: str) -> None:
        """
        TTS 播报策略：
        1. 优先查找 snd/msg/<文本>.mp3 自定义语音文件
        2. 不存在则使用 Windows SAPI Huihui 中文女声
        不阻塞主线程。
        """

        # 尝试自定义 MP3
        base = DroneControlWindow._get_base_path()
        mp3_path = os.path.join(base, "snd", "msg", f"{text}.mp3")
        if os.path.isfile(mp3_path):
            DroneControlWindow._play_tts_mp3(mp3_path)
            return

        # 回退 SAPI TTS
        def _speak() -> None:
            pythoncom.CoInitialize()
            try:
                voice_obj = win32com.client.Dispatch("SAPI.SpVoice")
                for v in voice_obj.GetVoices():
                    if "huihui" in v.GetAttribute("Name").lower():
                        voice_obj.Voice = v
                        break
                voice_obj.Rate = 0
                voice_obj.Volume = 100
                voice_obj.Speak(text)
            except Exception:
                pass
            finally:
                pythoncom.CoUninitialize()

        threading.Thread(target=_speak, daemon=True).start()

    @staticmethod
    def _play_tts_mp3(mp3_path: str) -> None:
        """播放自定义 MP3 语音文件（独立线程）"""
        def _play() -> None:
            alias = f"tts_{abs(hash(mp3_path))}"
            try:
                ctypes.windll.winmm.mciSendStringW(
                    f"close {alias}", None, 0, None,
                )
                ctypes.windll.winmm.mciSendStringW(
                    f'open "{mp3_path}" type mpegvideo alias {alias}',
                    None, 0, None,
                )
                ctypes.windll.winmm.mciSendStringW(
                    f"play {alias}", None, 0, None,
                )
            except Exception:
                pass

        threading.Thread(target=_play, daemon=True).start()

    def _send_position_control(self) -> None:
        try:
            px = float(self._pos_edits[0].text().strip())
            py = float(self._pos_edits[1].text().strip())
            pz = float(self._pos_edits[2].text().strip())
        except ValueError:
            self._append_log("⚠ 位置参数必须是数字")
            return
        self._speak_text(f"位置控制 X{px:.1f} Y{py:.1f} 高度{pz:.1f}")
        self._send_async("/setgoal", {
            "mode": "0", "px": f"{px:.4f}", "py": f"{py:.4f}", "pz": f"{pz:.4f}",
        })

    def _send_velocity_control(self) -> None:
        try:
            vx = float(self._vel_edits[0].text().strip())
            vy = float(self._vel_edits[1].text().strip())
            pz = float(self._vel_edits[2].text().strip())
        except ValueError:
            self._append_log("⚠ 速度参数必须是数字")
            return
        self._speak_text(f"速度控制 VX{vx:.1f} VY{vy:.1f} 高度{pz:.1f}")
        self._send_async("/setgoal", {
            "mode": "1", "vx": f"{vx:.4f}", "vy": f"{vy:.4f}", "pz": f"{pz:.4f}",
        })

    def _send_pid(self) -> None:
        try:
            params = {
                "kp": float(self._pid_edits['kp'].text().strip()),
                "ki": float(self._pid_edits['ki'].text().strip()),
                "kd": float(self._pid_edits['kd'].text().strip()),
                "deadzone": float(self._pid_edits['deadzone'].text().strip()),
                "limit": float(self._pid_edits['limit'].text().strip()),
            }
        except ValueError:
            self._append_log("⚠ PID 参数必须是数字")
            return
        self._speak_text(f"PID调参 P{params['kp']:.2f} I{params['ki']:.2f} D{params['kd']:.2f}")
        self._send_async("/setpid", {
            "p": f"{params['kp']:.7f}",
            "i": f"{params['ki']:.7f}",
            "d": f"{params['kd']:.7f}",
            "deadzone": f"{params['deadzone']:.7f}",
            "limit": f"{params['limit']:.7f}",
        })

    def _set_drone_ip(self, drone_id: int) -> None:
        """切换无人机 IP：1号机 192.168.0.101，2号机 192.168.0.102"""
        ip_map = {1: "192.168.0.101", 2: "192.168.0.102"}
        ip = ip_map.get(drone_id, self.ip_edit.text())
        self.ip_edit.setText(ip)
        self._append_log(f"🔀 切换到 {drone_id}号机 ({ip})")

    def _send_throw(self, id: int) -> None:  # noqa: A002
        throw_text = {1: "1号开关", 2: "2号开关", 3: "1号开", 4: "1号关", 5: "2号开", 6: "2号关", 7: "同时开12", 8: "同时关12"}
        self._speak_text(f"舵机控制 {throw_text.get(id, f'ID{id}')}")
        self._send_async("/throw", {"id": str(id)})

    def _send_async(self, path: str, params: dict[str, str]) -> None:
        try:
            url = self._build_url(path, params)
            timeout = float(self.timeout_edit.text().strip())
            if timeout <= 0:
                raise ValueError("超时时间必须 > 0")
        except ValueError as exc:
            self._append_log(f"⚠ 配置错误: {exc}")
            return

        self._set_status("status-ready", "发送中...")
        self.last_url_label.setText(url)
        self._append_log(f"→  GET {url}")
        self._worker.enqueue(url, timeout)

    def _build_url(self, path: str, params: dict[str, str]) -> str:
        ip = self.ip_edit.text().strip()
        if not ip:
            raise ValueError("请填写无人机 IP")
        port_text = self.port_edit.text().strip() or "80"
        try:
            port = int(port_text)
        except ValueError as exc:
            raise ValueError("端口必须是数字") from exc
        if not 1 <= port <= 65535:
            raise ValueError("端口范围 1~65535")
        path = path.strip()
        if not path.startswith("/"):
            path = "/" + path
        return f"http://{ip}:{port}{path}?{urlencode(params)}"

    def _set_status(self, css_class: str, text: str) -> None:
        self.status_icon.setProperty("cssClass", css_class)
        self.status_text.setProperty("cssClass", css_class)
        self.status_text.setText(text)
        for w in (self.status_icon, self.status_text):
            w.style().unpolish(w)
            w.style().polish(w)

    @pyqtSlot(RequestResult)
    def _on_result(self, result: RequestResult) -> None:
        if result.ok:
            self._set_status("status-ok", "成功")
            prefix = "←  OK"
        else:
            self._set_status("status-err", "失败")
            prefix = "←  ERR"
        self.last_url_label.setText(result.url)
        self._append_log(f"{prefix}  {result.message}")

    # ── UDP 遥测 ────────────────────────────────────────
    def _toggle_telemetry(self) -> None:
        if self._telem_running:
            self._stop_telemetry()
        else:
            self._start_telemetry()

    def _start_telemetry(self) -> None:
        try:
            port = int(self.telem_port_edit.text().strip())
            if not 1 <= port <= 65535:
                raise ValueError
        except ValueError:
            self._append_log("⚠ 遥测端口无效 (1~65535)")
            return

        self._telem_running = True
        self._telem_packet_count = 0
        self._telem_start_time = time.time()
        self._telem_data = {}

        self.telem_toggle_btn.setText("⏹ 停止监听")
        self.telem_toggle_btn.setProperty("cssClass", "danger")
        self._restyle(self.telem_toggle_btn)
        self.telem_stat_label.setText("正在启动...")
        self._append_log(f"📡 遥测监听启动中 (UDP :{port})")

        threading.Thread(
            target=self._telem_listener, args=(port,), daemon=True,
        ).start()

    def _stop_telemetry(self) -> None:
        self._telem_running = False
        with QMutexLocker(self._telem_mutex):
            sock = self._telem_sock
            if sock:
                try:
                    sock.close()
                except OSError:
                    pass
                self._telem_sock = None

        self.telem_toggle_btn.setText("▶ 启动监听")
        self.telem_toggle_btn.setProperty("cssClass", "success")
        self._restyle(self.telem_toggle_btn)

        elapsed = time.time() - self._telem_start_time if self._telem_start_time else 0
        self.telem_stat_label.setText(
            f"已停止 | 收包: {self._telem_packet_count} | 运行: {elapsed:.0f}s"
        )
        self._append_log("📡 遥测监听已停止")

    @staticmethod
    def _restyle(widget: QWidget) -> None:
        widget.style().unpolish(widget)
        widget.style().polish(widget)

    def _telem_listener(self, port: int) -> None:
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 1024 * 1024)
        try:
            sock.bind(("0.0.0.0", port))
        except OSError as e:
            self._telem_running = False
            self.telem_stat_label.setText(f"绑定失败: {e}")
            return
        sock.settimeout(0.5)

        with QMutexLocker(self._telem_mutex):
            self._telem_sock = sock
        self.telem_stat_label.setText("监听中...")

        MAGIC = b"TEL\x00"
        while self._telem_running:
            try:
                raw = sock.recvfrom(4096)[0]
            except (socket.timeout, OSError):
                continue
            if not raw.startswith(MAGIC):
                continue
            try:
                data = json.loads(raw[len(MAGIC):].decode("utf-8"))
            except (json.JSONDecodeError, UnicodeDecodeError):
                continue
            self._telem_data = data
            self._telem_packet_count += 1

        try:
            sock.close()
        except OSError:
            pass
        with QMutexLocker(self._telem_mutex):
            self._telem_sock = None

    def _refresh_telem_ui(self) -> None:
        if not self._telem_running or not self._telem_data:
            return

        data = self._telem_data
        elapsed = time.time() - self._telem_start_time
        pps = self._telem_packet_count / elapsed if elapsed > 0 else 0
        self.telem_stat_label.setText(
            f"包: {self._telem_packet_count} | PPS: {pps:.1f} | 运行: {elapsed:.0f}s"
        )

        connected = data.get("connected", 0)
        armed = data.get("armed", 0)

        base_telem_style = "font-family: Consolas; font-size: 16px; font-weight: bold; background-color: transparent;"
        if connected:
            self._telem_connected_label.setText("● 已连接")
            self._telem_connected_label.setStyleSheet(f"color: #00e676; {base_telem_style}")
        else:
            self._telem_connected_label.setText("● 未连接")
            self._telem_connected_label.setStyleSheet(f"color: #ff2d78; {base_telem_style}")

        if armed:
            self._telem_armed_label.setText("ARMED")
            self._telem_armed_label.setStyleSheet(f"color: #ffab00; {base_telem_style}")
        else:
            self._telem_armed_label.setText("DISARMED")
            self._telem_armed_label.setStyleSheet(f"color: #efedf5; {base_telem_style}")

        self._telem_mode_label.setText(str(data.get("mode", "--")))
        self._telem_state_label.setText(str(data.get("state_name", "--")))

        for key in ("pos_x", "pos_y", "pos_z", "vel_x", "vel_y", "vel_z", "initial_yaw"):
            lbl = self._telem_value_labels.get(key)
            if lbl:
                val = data.get(key, 0)
                lbl.setText(f"{val:.3f}" if key == "initial_yaw" else f"{val:.4f}")

        ts_lbl = self._telem_value_labels.get("ts")
        if ts_lbl:
            ts_lbl.setText(f"{data.get('ts', 0):.3f}")

    def closeEvent(self, event) -> None:  # type: ignore[override]
        self._stop_telemetry()
        self._worker.stop()
        event.accept()


# ══════════════════════════════════════════════════════════
def main() -> None:
    import sys
    app = QApplication(sys.argv)
    app.setApplicationName("DroneControl")
    window = DroneControlWindow()
    window.show()
    sys.exit(app.exec_())


if __name__ == "__main__":
    main()
