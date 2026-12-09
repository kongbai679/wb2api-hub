#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""wb_selfupdate.py — 云更新：检查、下载、校验、就地安装。

用法（在 wb2api 源码目录里执行）：

    python3 -m wb_selfupdate --check     # 只检查，输出 JSON
    python3 -m wb_selfupdate --apply     # 下载并安装（先停服务）

清单默认从
    https://raw.githubusercontent.com/kongbai679/wb2api-hub/main/update.json
读取，可用 WB_UPDATE_MANIFEST 覆盖。清单字段：

    {
      "version": "2.1.4",
      "force": true,
      "min_version": "0.0.0",
      "url": "https://github.com/.../releases/download/v2.1.4/....zip",
      "sha256": "…",
      "notes": "…"
    }

设计约束：

1. 只替换程序文件；`accounts/`、`usage/`、`logs/`、`media/`、`.apikey`、
   `cacert.pem` 与 `catalog/*.json` 一律保留。
2. 下载后先校验 SHA-256，再解压；zip 内路径带 `..` 或绝对路径直接拒绝。
3. 覆盖前把旧文件备份到 `updates/backup-<旧版本>/`，失败可手工回滚。
4. 纯标准库，Python 3.9 兼容。
"""

import argparse
import hashlib
import json
import os
import re
import shutil
import sys
import tempfile
import urllib.request
import zipfile
from pathlib import Path

DEFAULT_MANIFEST = ("https://raw.githubusercontent.com/kongbai679/"
                    "wb2api-hub/main/update.json")
VERSION_RE = re.compile(r"^v?(\d+)\.(\d+)\.(\d+)$")
LOCAL_VERSION_RE = re.compile(
    r'server_version\s*=\s*"wb-proxy/(\d+\.\d+\.\d+)"')
MAX_MANIFEST = 2 * 1024 * 1024
MAX_ARCHIVE = 256 * 1024 * 1024
USER_AGENT = "wb2api-selfupdate/1"

# 运行时数据：安装时绝不覆盖。
KEEP_DIRS = {"accounts", "usage", "logs", "media", "updates", "__pycache__"}
KEEP_FILES = {".apikey", "cacert.pem", "settings.json"}


class UpdateError(Exception):
    pass


def parse_version(text):
    match = VERSION_RE.match(str(text or "").strip())
    if not match:
        return None
    return tuple(int(part) for part in match.groups())


def is_newer(candidate, current):
    left, right = parse_version(candidate), parse_version(current)
    return bool(left and right and left > right)


def local_version(root):
    path = Path(root) / "wb_proxy.py"
    try:
        text = path.read_text(encoding="utf-8", errors="replace")
    except OSError as exc:
        raise UpdateError("读不到 wb_proxy.py：%s" % exc)
    match = LOCAL_VERSION_RE.search(text)
    if not match:
        raise UpdateError("wb_proxy.py 里找不到版本号")
    return match.group(1)


def safe_url(value):
    text = str(value or "").strip()
    if not text.startswith("https://github.com/"):
        raise UpdateError("清单里的下载地址不是 github.com")
    return text


def fetch_manifest(url=None, timeout=20):
    request = urllib.request.Request(
        url or os.environ.get("WB_UPDATE_MANIFEST") or DEFAULT_MANIFEST,
        headers={"User-Agent": USER_AGENT, "Accept": "application/json"})
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            body = response.read(MAX_MANIFEST)
    except Exception as exc:
        raise UpdateError("拉取更新清单失败：%s" % exc)
    try:
        document = json.loads(body.decode("utf-8", "replace"))
    except ValueError as exc:
        raise UpdateError("更新清单不是合法 JSON：%s" % exc)
    if not isinstance(document, dict):
        raise UpdateError("更新清单不是对象")
    return document


def describe(document, current):
    version = str(document.get("version") or "").strip()
    if parse_version(version) is None:
        raise UpdateError("更新清单 version 不是 X.Y.Z")
    available = is_newer(version, current)
    floor = parse_version(document.get("min_version"))
    below = bool(parse_version(current) and floor and parse_version(current) < floor)
    force = bool(document.get("force"))
    required = bool(available and (force or below))
    if str(os.environ.get("WB_FORCE_UPDATE") or "").strip().lower() in (
            "0", "false", "no", "off"):
        required = False
    return {
        "current": current,
        "latest": version,
        "update_available": available,
        "force": force,
        "required": required,
        "min_version": str(document.get("min_version") or "") or None,
        "url": str(document.get("url") or ""),
        "sha256": str(document.get("sha256") or "").strip().lower(),
        "notes": str(document.get("notes") or "")[:1000],
    }


def download(url, dest, timeout=120):
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    total = 0
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            with open(dest, "wb") as handle:
                while True:
                    chunk = response.read(1024 * 256)
                    if not chunk:
                        break
                    total += len(chunk)
                    if total > MAX_ARCHIVE:
                        raise UpdateError("更新包超过 256 MB，拒绝")
                    handle.write(chunk)
    except UpdateError:
        raise
    except Exception as exc:
        raise UpdateError("下载更新包失败：%s" % exc)
    return total


def sha256_file(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def extract_zip(archive, dest):
    dest = Path(dest)
    with zipfile.ZipFile(archive) as bundle:
        for info in bundle.infolist():
            name = info.filename
            parts = Path(name).parts
            if name.startswith("/") or ".." in parts:
                raise UpdateError("更新包里有非法路径：%s" % name)
            bundle.extract(info, dest)
            # zipfile 默认不还原 Unix 权限；TLS 桥与脚本丢了 +x 就跑不起来。
            mode = (info.external_attr >> 16) & 0o777
            if mode:
                try:
                    os.chmod(dest / name, mode)
                except OSError:
                    pass


def find_source(extracted):
    """在解压目录里找到含 wb_proxy.py 的那一层。"""
    for path in sorted(Path(extracted).rglob("wb_proxy.py")):
        if path.is_file():
            return path.parent
    raise UpdateError("更新包里没有 wb_proxy.py")


def iter_payload(source):
    for path in sorted(Path(source).rglob("*")):
        if not path.is_file():
            continue
        rel = path.relative_to(source)
        if rel.parts and rel.parts[0] in KEEP_DIRS:
            continue
        if rel.name in KEEP_FILES:
            continue
        if len(rel.parts) == 2 and rel.parts[0] == "catalog" and rel.suffix == ".json":
            continue
        yield path, rel


def apply_update(root, manifest_url=None, timeout=120):
    root = Path(root).resolve()
    current = local_version(root)
    document = fetch_manifest(manifest_url, timeout=20)
    status = describe(document, current)
    if not status["update_available"]:
        status.update({"ok": True, "installed": False, "message": "已是最新版本"})
        return status
    url = safe_url(document.get("url"))
    expected = str(document.get("sha256") or "").strip().lower()
    if expected and not re.fullmatch(r"[0-9a-f]{64}", expected):
        raise UpdateError("清单 sha256 格式不对")

    work = Path(tempfile.mkdtemp(prefix="wb2api-update-"))
    try:
        archive = work / "update.zip"
        download(url, archive, timeout=timeout)
        actual = sha256_file(archive)
        if expected and actual != expected:
            raise UpdateError("SHA-256 不匹配：期望 %s，实际 %s" % (expected, actual))
        extracted = work / "extract"
        extracted.mkdir()
        extract_zip(archive, extracted)
        source = find_source(extracted)

        backup = root / "updates" / ("backup-" + current)
        copied = 0
        for path, rel in iter_payload(source):
            target = root / rel
            if target.exists():
                keep = backup / rel
                keep.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(target, keep)
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(path, target)
            copied += 1
        (root / "VERSION").write_text(status["latest"] + "\n", encoding="utf-8")
        status.update({
            "ok": True,
            "installed": True,
            "files": copied,
            "backup": str(backup),
            "message": "已安装 %s" % status["latest"],
        })
        return status
    finally:
        shutil.rmtree(work, ignore_errors=True)


def main(argv=None):
    parser = argparse.ArgumentParser(description="wb2api 云更新")
    parser.add_argument("--check", action="store_true", help="只检查")
    parser.add_argument("--apply", action="store_true", help="下载并安装")
    parser.add_argument("--manifest", default="", help="覆盖清单地址")
    parser.add_argument("--root", default="", help="源码目录，默认当前目录")
    args = parser.parse_args(argv)
    root = Path(args.root).resolve() if args.root else Path.cwd()
    try:
        if args.apply:
            result = apply_update(root, args.manifest or None)
        else:
            current = local_version(root)
            document = fetch_manifest(args.manifest or None)
            result = describe(document, current)
        print(json.dumps(result, ensure_ascii=False, indent=2))
        return 0
    except UpdateError as exc:
        print(json.dumps({"ok": False, "error": str(exc)}, ensure_ascii=False))
        return 2
    except Exception as exc:  # 兜底：不要把栈打给面板/脚本
        print(json.dumps({"ok": False, "error": "%s: %s" % (
            type(exc).__name__, exc)}, ensure_ascii=False))
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
