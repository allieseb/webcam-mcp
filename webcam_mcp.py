#!/usr/bin/env python3
"""MCP server that exposes a webcam capture tool.

Implements the MCP stdio protocol (JSON-RPC 2.0) manually.
Calls a compiled Swift binary to capture frames via AVFoundation.
"""

import base64
import json
import os
import subprocess
import sys
import tempfile

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
APP_BUNDLE = os.path.join(SCRIPT_DIR, "WebcamCapture.app")
CAPTURE_BIN = os.path.join(APP_BUNDLE, "Contents", "MacOS", "webcam_capture")

SERVER_INFO = {
    "name": "webcam",
    "version": "1.0.0",
}

TOOLS = [
    {
        "name": "capture_webcam",
        "description": (
            "Capture a photo from the connected webcam. "
            "Returns the image as JPEG. Use this to see what the camera sees."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "warmup_frames": {
                    "type": "integer",
                    "description": "Number of warmup frames to skip for auto-exposure (default 15)",
                    "default": 15,
                }
            },
            "required": [],
        },
    }
]


def write_message(msg):
    """Write a JSON-RPC message to stdout."""
    data = json.dumps(msg)
    sys.stdout.write(data + "\n")
    sys.stdout.flush()


def handle_initialize(req):
    return {
        "protocolVersion": "2024-11-05",
        "capabilities": {"tools": {}},
        "serverInfo": SERVER_INFO,
    }


def handle_tools_list(req):
    return {"tools": TOOLS}


def handle_tools_call(req):
    params = req.get("params", {})
    tool_name = params.get("name")

    if tool_name != "capture_webcam":
        return {
            "isError": True,
            "content": [{"type": "text", "text": f"Unknown tool: {tool_name}"}],
        }

    args = params.get("arguments", {})
    warmup = args.get("warmup_frames", 15)

    # Check binary exists
    if not os.path.isfile(CAPTURE_BIN):
        return {
            "isError": True,
            "content": [
                {
                    "type": "text",
                    "text": f"webcam_capture binary not found at {CAPTURE_BIN}. Run build.sh first.",
                }
            ],
        }

    # Capture to temp file
    with tempfile.NamedTemporaryFile(suffix=".jpg", delete=False) as tmp:
        tmp_path = tmp.name

    try:
        # Must use 'open' to launch as macOS app (gets camera permission)
        # Remove old file first so we can detect when the new one appears
        try:
            os.unlink(tmp_path)
        except OSError:
            pass

        result = subprocess.run(
            ["open", "-W", APP_BUNDLE, "--args", tmp_path, str(warmup)],
            capture_output=True,
            text=True,
            timeout=20,
        )

        if result.returncode != 0:
            return {
                "isError": True,
                "content": [
                    {
                        "type": "text",
                        "text": f"Capture failed (exit {result.returncode}): {result.stderr}",
                    }
                ],
            }

        if not os.path.isfile(tmp_path):
            return {
                "isError": True,
                "content": [
                    {
                        "type": "text",
                        "text": "Capture completed but no image file was created",
                    }
                ],
            }

        # Read and encode image
        with open(tmp_path, "rb") as f:
            image_data = f.read()

        if len(image_data) == 0:
            return {
                "isError": True,
                "content": [{"type": "text", "text": "Capture produced empty file"}],
            }

        b64 = base64.b64encode(image_data).decode("ascii")

        return {
            "content": [
                {
                    "type": "image",
                    "data": b64,
                    "mimeType": "image/jpeg",
                }
            ]
        }

    except subprocess.TimeoutExpired:
        return {
            "isError": True,
            "content": [{"type": "text", "text": "Capture timed out after 15s"}],
        }
    finally:
        try:
            os.unlink(tmp_path)
        except OSError:
            pass


HANDLERS = {
    "initialize": handle_initialize,
    "tools/list": handle_tools_list,
    "tools/call": handle_tools_call,
}


def main():
    """Main loop: read JSON-RPC from stdin, dispatch, write responses."""
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue

        try:
            req = json.loads(line)
        except json.JSONDecodeError:
            continue

        method = req.get("method", "")
        req_id = req.get("id")

        # Notifications (no id) — just handle initialized
        if req_id is None:
            if method == "notifications/initialized":
                pass  # acknowledged
            continue

        handler = HANDLERS.get(method)
        if handler:
            result = handler(req)
            write_message({"jsonrpc": "2.0", "id": req_id, "result": result})
        else:
            write_message(
                {
                    "jsonrpc": "2.0",
                    "id": req_id,
                    "error": {
                        "code": -32601,
                        "message": f"Method not found: {method}",
                    },
                }
            )


if __name__ == "__main__":
    main()
