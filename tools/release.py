#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""版本号与 Windows 发行包辅助脚本。

单一版本源是 project.godot 的 application/config/version；Windows 导出预设里的
file/product version 由本脚本按 SemVer 自动映射，避免两处手改漂移。

Usage (from the project root):
    python tools/release.py check
    python tools/release.py set-version 1.0.0-rc.1
    python tools/release.py package

`package` 只打包 build/windows/LivingWaterSiege.exe，并在 zip 根目录写入
LivingWaterSiege.exe；同时生成 build/SHA256SUMS.txt。发行包不包含 build/ 根目录
的截图、探针或旧 Web 产物。
"""

from __future__ import annotations

import argparse
import hashlib
import re
import subprocess
import sys
import zipfile
from pathlib import Path
from typing import NoReturn, TypedDict

PROJECT_ROOT = Path(__file__).resolve().parent.parent
PROJECT_FILE = PROJECT_ROOT / "project.godot"
PRESET_FILE = PROJECT_ROOT / "export_presets.cfg"
WINDOWS_DIR = PROJECT_ROOT / "build" / "windows"
WINDOWS_EXE = WINDOWS_DIR / "LivingWaterSiege.exe"
RELEASE_ZIP = PROJECT_ROOT / "build" / "LivingWaterSiege-Windows-x64.zip"
CHECKSUM_FILE = PROJECT_ROOT / "build" / "SHA256SUMS.txt"

ASSET_NAME = "LivingWaterSiege-Windows-x64.zip"
COMPANY_NAME = "Dragonzhi"
REQUIRED_ENGINE = "4.7.2"

SEMVER_RE = re.compile(
    r"^(?P<major>0|[1-9]\d*)\.(?P<minor>0|[1-9]\d*)\.(?P<patch>0|[1-9]\d*)"
    r"(?:-(?P<stage>alpha|beta|rc)\.(?P<stage_num>0|[1-9]\d*))?$"
)
VERSION_LINE_RE = re.compile(r'^config/version="[^"]*"', re.MULTILINE)
FILE_VERSION_LINE_RE = re.compile(r'^application/file_version="[^"]*"', re.MULTILINE)
PRODUCT_VERSION_LINE_RE = re.compile(r'^application/product_version="[^"]*"', re.MULTILINE)
COMPANY_LINE_RE = re.compile(r'^application/company_name="([^"]*)"', re.MULTILINE)


class ReleaseState(TypedDict):
    version: str
    tag: str
    file_version: str
    product_version: str
    preset_file_version: str
    preset_product_version: str
    company_name: str


def fail(message: str) -> NoReturn:
    print(f"[错误] {message}", file=sys.stderr)
    raise SystemExit(1)


def read_text(path: Path) -> str:
    """保留原文件换行符读取，避免 CRLF/LF 混改。"""
    with path.open("r", encoding="utf-8", newline="") as handle:
        return handle.read()


def write_text(path: Path, text: str) -> None:
    """保留传入文本里的换行符原样写回。"""
    with path.open("w", encoding="utf-8", newline="") as handle:
        handle.write(text)


def windows_versions(version: str) -> tuple[str, str]:
    """SemVer -> Windows 四段版本；RC 的序号进入 FileVersion 第四段。"""
    match = SEMVER_RE.match(version)
    if match is None:
        fail(f"版本号不是合法 SemVer：{version}（示例：1.0.0-rc.1 / 1.0.0）")
    major = int(match.group("major"))
    minor = int(match.group("minor"))
    patch = int(match.group("patch"))
    build = int(match.group("stage_num") or 0)
    return f"{major}.{minor}.{patch}.{build}", f"{major}.{minor}.{patch}.0"


def read_project_version() -> str:
    text = read_text(PROJECT_FILE)
    match = VERSION_LINE_RE.search(text)
    if match is None:
        fail("project.godot 缺少 application/config/version")
    return match.group(0).split('"', 2)[1].strip()


def read_preset_value(pattern: re.Pattern[str], label: str) -> str:
    text = read_text(PRESET_FILE)
    match = pattern.search(text)
    if match is None:
        fail(f"export_presets.cfg 缺少 {label}")
    if pattern.groups:
        return match.group(1).strip()
    return match.group(0).split('"', 2)[1].strip()


def collect_state() -> ReleaseState:
    version = read_project_version()
    file_version, product_version = windows_versions(version)
    return ReleaseState(
        version=version,
        tag=f"v{version}",
        file_version=file_version,
        product_version=product_version,
        preset_file_version=read_preset_value(FILE_VERSION_LINE_RE, "application/file_version"),
        preset_product_version=read_preset_value(
            PRODUCT_VERSION_LINE_RE, "application/product_version"
        ),
        company_name=read_preset_value(COMPANY_LINE_RE, "application/company_name")
        if COMPANY_LINE_RE.search(read_text(PRESET_FILE))
        else "",
    )


def print_check(state: ReleaseState) -> bool:
    expected = (
        state["preset_file_version"] == state["file_version"]
        and state["preset_product_version"] == state["product_version"]
    )
    print(f"版本: {state['version']}")
    print(f"标签: {state['tag']}")
    print(
        f"Windows FileVersion: {state['file_version']}"
        f"（预设 {state['preset_file_version']}）"
    )
    print(
        f"Windows ProductVersion: {state['product_version']}"
        f"（预设 {state['preset_product_version']}）"
    )
    print(f"公司: {state['company_name'] or '<空>'}")
    print(f"发行包: {ASSET_NAME}")
    if not expected:
        print("[错误] export_presets.cfg 与 project.godot 版本不一致", file=sys.stderr)
    if state["company_name"] != COMPANY_NAME:
        print(
            f"[提示] Windows 公司名建议为 {COMPANY_NAME}，当前为 {state['company_name'] or '<空>'}",
            file=sys.stderr,
        )
    return expected


def set_version(version: str) -> None:
    file_version, product_version = windows_versions(version)

    project_text = read_text(PROJECT_FILE)
    replacement = f'config/version="{version}"'
    if VERSION_LINE_RE.search(project_text):
        project_text = VERSION_LINE_RE.sub(replacement, project_text, count=1)
    else:
        newline = "\r\n" if "\r\n" in project_text else "\n"
        application = re.search(r"(?m)^\[application\]\r?\n", project_text)
        if application is None:
            fail("project.godot 缺少 [application] 段")
        insert_at = application.end()
        project_text = (
            project_text[:insert_at]
            + replacement
            + newline
            + project_text[insert_at:]
        )
    write_text(PROJECT_FILE, project_text)

    preset_text = read_text(PRESET_FILE)
    preset_text, file_count = FILE_VERSION_LINE_RE.subn(
        f'application/file_version="{file_version}"', preset_text, count=1
    )
    preset_text, product_count = PRODUCT_VERSION_LINE_RE.subn(
        f'application/product_version="{product_version}"', preset_text, count=1
    )
    if file_count != 1 or product_count != 1:
        fail("export_presets.cfg 缺少 Windows 版本字段")
    write_text(PRESET_FILE, preset_text)

    print(f"已写入版本 {version}")
    print(f"标签建议: v{version}")
    print(f"Windows FileVersion: {file_version}")
    print(f"Windows ProductVersion: {product_version}")


def detect_engine_version(exe: Path) -> str:
    """从导出 exe 中读取 Godot 引擎版本，防止误用旧模板。"""
    data = exe.read_bytes()
    marker = b"Godot Engine v"
    index = data.find(marker)
    if index < 0:
        fail(f"无法从 {exe.name} 读取 Godot 引擎版本")
    window = data[index + len(marker): index + len(marker) + 48]
    match = re.match(rb"(\d+\.\d+(?:\.\d+)?)", window)
    if match is None:
        fail(f"无法解析 {exe.name} 的 Godot 引擎版本")
    return match.group(1).decode("ascii")


def ensure_clean_tracked_tree() -> None:
    result = subprocess.run(
        ["git", "status", "--porcelain", "--untracked-files=no"],
        cwd=PROJECT_ROOT,
        capture_output=True,
        text=True,
        encoding="utf-8",
    )
    if result.returncode != 0:
        fail("无法读取 git 状态，请确认当前目录是 git 仓库")
    if result.stdout.strip():
        fail(
            "工作区仍有未提交的受跟踪文件，先提交再打包：\n"
            + result.stdout.strip()
        )


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def package_windows() -> None:
    state = collect_state()
    if not print_check(state):
        fail("版本一致性检查未通过")
    if state["company_name"] != COMPANY_NAME:
        fail(f"export_presets.cfg 的 company_name 应为 {COMPANY_NAME}")
    if not WINDOWS_EXE.is_file():
        fail(f"缺少 Windows 导出：{WINDOWS_EXE}")
    ensure_clean_tracked_tree()

    engine = detect_engine_version(WINDOWS_EXE)
    if engine != REQUIRED_ENGINE:
        fail(f"Windows 导出使用 Godot {engine}，RC-1 要求 {REQUIRED_ENGINE}，请重新导出")

    RELEASE_ZIP.parent.mkdir(parents=True, exist_ok=True)
    temp_zip = RELEASE_ZIP.with_suffix(".zip.tmp")
    with zipfile.ZipFile(temp_zip, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
        archive.write(WINDOWS_EXE, arcname=WINDOWS_EXE.name)
        if WINDOWS_EXE.name not in archive.namelist():
            fail("压缩包写入失败")
    temp_zip.replace(RELEASE_ZIP)

    digest = sha256_file(RELEASE_ZIP)
    CHECKSUM_FILE.write_text(
        f"{digest}  {ASSET_NAME}\n",
        encoding="utf-8",
    )
    size_mb = RELEASE_ZIP.stat().st_size / (1024 * 1024)
    print(f"引擎: Godot {engine}")
    print(f"已生成: {RELEASE_ZIP}（{size_mb:.1f} MiB）")
    print(f"SHA256: {digest}")
    print(f"校验文件: {CHECKSUM_FILE}")


def main() -> int:
    parser = argparse.ArgumentParser(description="版本号与 Windows 发行包辅助脚本")
    subparsers = parser.add_subparsers(dest="command", required=True)

    subparsers.add_parser("check", help="校核 project.godot 与 Windows 导出预设版本")

    set_parser = subparsers.add_parser("set-version", help="写入 SemVer 并同步 Windows 版本字段")
    set_parser.add_argument("version", help="例如 1.0.0-rc.1 或 1.0.0")

    subparsers.add_parser("package", help="打包 build/windows 为发行 zip 并生成 SHA256")

    args = parser.parse_args()
    if args.command == "check":
        return 0 if print_check(collect_state()) else 1
    if args.command == "set-version":
        set_version(args.version)
        return 0
    if args.command == "package":
        package_windows()
        return 0
    parser.error(f"未知命令：{args.command}")
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
