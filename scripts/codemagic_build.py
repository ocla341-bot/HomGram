#!/usr/bin/env python3
"""Start and monitor a HomGram build through the Codemagic REST API.

Usage (from the Telegram-iOS repository root):
    python scripts/codemagic_build.py

Required environment:
    CODEMAGIC_TOKEN   Codemagic API token (User settings -> Integrations -> Codemagic API)
    CODEMAGIC_APP_ID  optional override; otherwise app_id from codemagic_config.json

Example config (copy scripts/codemagic_config.example.json to
scripts/codemagic_config.json, which is gitignored):
    {"app_id": "...", "workflow_id": "homgram-ipa", "branch": "main"}

The real token must never be committed. The comment below is only a placeholder:
    # CODEMAGIC_TOKEN=yJnpVyGG4uaqeq3TS9JBm9GK5LzJNZxF4eD8ZRMBeCU
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

API_ROOT = "https://api.codemagic.io"
DEFAULT_CONFIG = Path(__file__).resolve().parent / "codemagic_config.json"
DEFAULT_ARTIFACTS_DIR = Path(__file__).resolve().parent / "artifacts"


def request_json(method: str, url: str, token: str, payload: dict | None = None) -> dict:
    data = None if payload is None else json.dumps(payload).encode("utf-8")
    request = urllib.request.Request(
        url,
        data=data,
        method=method,
        headers={
            "Content-Type": "application/json",
            "Accept": "application/json",
            "x-auth-token": token,
        },
    )
    with urllib.request.urlopen(request, timeout=60) as response:
        body = response.read().decode("utf-8")
    if not body:
        return {}
    return json.loads(body)


def load_config(path: Path) -> dict:
    config = {}
    if path.exists():
        config = json.loads(path.read_text(encoding="utf-8"))
    return {
        "app_id": os.environ.get("CODEMAGIC_APP_ID") or config.get("app_id", ""),
        "workflow_id": os.environ.get("CODEMAGIC_WORKFLOW_ID")
        or config.get("workflow_id", "homgram-ipa"),
        "branch": os.environ.get("CODEMAGIC_BRANCH") or config.get("branch", "main"),
    }


def poll_build(build_id: str, token: str, timeout: float) -> dict:
    deadline = time.time() + timeout
    last_status = None
    while True:
        response = request_json("GET", f"{API_ROOT}/builds/{build_id}", token)
        build = response.get("build", response)
        status = str(build.get("status", "unknown"))
        build_status = str(build.get("buildStatus", ""))
        line = f"status={status}" + (f" buildStatus={build_status}" if build_status else "")
        if line != last_status:
            print(line, flush=True)
            last_status = line
        if status.lower() in ("finished", "failed", "canceled", "cancelled", "skipped"):
            return build
        if build_status.lower() in ("success", "failed", "canceled", "cancelled"):
            return build
        if time.time() > deadline:
            raise TimeoutError(f"Build {build_id} is still {line}")
        time.sleep(20)


def fetch_artifacts(build_id: str, token: str, build: dict) -> list[dict]:
    try:
        response = request_json("GET", f"{API_ROOT}/builds/{build_id}/artifacts", token)
        artifacts = response.get("artifacts", [])
        if artifacts:
            return artifacts
    except (urllib.error.HTTPError, urllib.error.URLError, ValueError):
        pass
    return build.get("artifacts", []) or []


def download_artifacts(artifacts: list[dict], destination: Path, token: str) -> None:
    destination.mkdir(parents=True, exist_ok=True)
    for artifact in artifacts:
        url = artifact.get("url") or artifact.get("path")
        name = artifact.get("name") or Path(url or "artifact").name
        if not url:
            continue
        target = destination / name
        request = urllib.request.Request(url, headers={"x-auth-token": token})
        with urllib.request.urlopen(request, timeout=600) as response:
            target.write_bytes(response.read())
        print(f"downloaded {target}", flush=True)


def main() -> int:
    parser = argparse.ArgumentParser(description="Start a Codemagic HomGram build")
    parser.add_argument("--config", type=Path, default=DEFAULT_CONFIG)
    parser.add_argument("--artifacts-dir", type=Path, default=DEFAULT_ARTIFACTS_DIR)
    parser.add_argument("--timeout", type=float, default=3 * 60 * 60, help="seconds to wait")
    parser.add_argument("--no-wait", action="store_true")
    args = parser.parse_args()

    token = os.environ.get("CODEMAGIC_TOKEN", "").strip()
    if not token:
        print("CODEMAGIC_TOKEN is not set. See scripts/README.md.", file=sys.stderr)
        return 2
    config = load_config(args.config)
    if not config["app_id"]:
        print(f"app_id is missing. Set it in {args.config} or CODEMAGIC_APP_ID.", file=sys.stderr)
        return 2

    print(
        f"Starting Codemagic build: app_id={config['app_id']} "
        f"workflow_id={config['workflow_id']} branch={config['branch']}",
        flush=True,
    )
    response = request_json(
        "POST",
        f"{API_ROOT}/builds",
        token,
        {
            "app_id": config["app_id"],
            "workflow_id": config["workflow_id"],
            "branch": config["branch"],
        },
    )
    build_id = response.get("buildId") or response.get("build_id")
    if not build_id:
        print(f"Unexpected Codemagic response: {response}", file=sys.stderr)
        return 1
    print(f"build_id={build_id}", flush=True)
    if args.no_wait:
        return 0

    build = poll_build(build_id, token, args.timeout)
    status = str(build.get("status", "")).lower()
    build_status = str(build.get("buildStatus", "")).lower()
    print(f"Finished: status={status or '-'} buildStatus={build_status or '-'}", flush=True)
    if status == "failed" or build_status == "failed":
        print(f"Build failed. Logs: {API_ROOT.replace('api.', '')}/apps/{config['app_id']}/build/{build_id}", file=sys.stderr)
        return 1
    if status in ("canceled", "cancelled") or build_status in ("canceled", "cancelled"):
        return 1

    artifacts = fetch_artifacts(build_id, token, build)
    if not artifacts:
        print("Build succeeded but Codemagic returned no artifacts.", file=sys.stderr)
        return 1
    download_artifacts(artifacts, args.artifacts_dir / str(build_id), token)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
