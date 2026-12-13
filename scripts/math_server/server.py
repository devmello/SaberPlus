#!/usr/bin/env python3
"""Self-hosted math recognition server for Saber.

Takes a PNG of handwritten math and returns LaTeX. It runs on your own
machine; images are not sent anywhere else (with `--engine ollama` they go
to the Ollama instance at --ollama-url, which defaults to this machine).

API (all responses are JSON):
  GET  /v1/health     -> {"ok": true, "api": 1, "engine": "texteller"}
  POST /v1/recognize  body: raw PNG bytes, Content-Type: image/png
                      -> {"latex": "...", "confidence": null,
                          "engine": "texteller", "elapsed_ms": 812}
  errors              -> {"error": "<code>", "message": "..."} with HTTP 4xx/5xx
                         codes: unauthorized, not_found, bad_request,
                                unsupported_media_type, payload_too_large,
                                recognition_failed

`confidence` is null unless the engine reports one (none of the bundled
engines do). An empty `latex` means nothing was recognized.

If a token is configured (--token or the SABER_MATH_TOKEN environment
variable), every request must send the header "Authorization: Bearer <token>".

Only the Python standard library is needed for the server itself; each
engine has its own requirements (see README.md).
"""

from __future__ import annotations

import argparse
import base64
import hmac
import io
import json
import logging
import os
import re
import socket
import sys
import threading
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

API_VERSION = 1
MAX_BODY_BYTES = 8 * 1024 * 1024
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"

log = logging.getLogger("saber-math")


# --------------------------------------------------------------------------
# Engines


class Engine:
    name = "base"

    def recognize(self, png: bytes) -> tuple[str, float | None]:
        """Returns (latex, confidence or None)."""
        raise NotImplementedError


class MockEngine(Engine):
    """Returns a fixed answer, for testing the app without a model."""

    name = "mock"

    def __init__(self, latex: str):
        self.latex = latex

    def recognize(self, png):
        return self.latex, None


class TexTellerEngine(Engine):
    """TexTeller, Apache-2.0: https://github.com/OleehyO/TexTeller"""

    name = "texteller"

    def __init__(self, device: str, num_beams: int, use_onnx: bool):
        import numpy as np
        from PIL import Image
        from texteller import img2latex, load_model, load_tokenizer

        self._np = np
        self._image = Image
        self._img2latex = img2latex
        self._model = load_model(use_onnx=use_onnx)
        self._tokenizer = load_tokenizer()
        # The ONNX model picks its own execution provider.
        self._device = None if use_onnx else _torch_device(device)
        self._num_beams = num_beams

    def recognize(self, png):
        image = self._image.open(io.BytesIO(png)).convert("RGB")
        latex = self._img2latex(
            self._model,
            self._tokenizer,
            [self._np.array(image)],
            device=self._device,
            out_format="latex",
            num_beams=self._num_beams,
        )[0]
        return latex, None


class Pix2TexEngine(Engine):
    """pix2tex / LaTeX-OCR, MIT: https://github.com/lukas-blecher/LaTeX-OCR"""

    name = "pix2tex"

    def __init__(self):
        from PIL import Image
        from pix2tex.cli import LatexOCR

        self._image = Image
        self._model = LatexOCR()

    def recognize(self, png):
        return self._model(self._image.open(io.BytesIO(png)).convert("RGB")), None


OLLAMA_PROMPT = (
    "Transcribe the handwritten mathematics in this image into LaTeX, exactly "
    "as written. Do not solve, simplify, correct or complete anything, and do "
    "not add steps. Reply with only the LaTeX source: no $ delimiters, no code "
    "fences, no explanation. If the image contains no mathematics, reply with "
    "an empty message."
)


class OllamaEngine(Engine):
    """A local vision-language model served by Ollama (https://ollama.com)."""

    name = "ollama"

    def __init__(self, url: str, model: str, timeout: float):
        self._url = url.rstrip("/")
        self._model = model
        self._timeout = timeout

    def recognize(self, png):
        body = json.dumps(
            {
                "model": self._model,
                "stream": False,
                "options": {"temperature": 0},
                "messages": [
                    {
                        "role": "user",
                        "content": OLLAMA_PROMPT,
                        "images": [base64.b64encode(png).decode("ascii")],
                    }
                ],
            }
        ).encode("utf-8")
        request = urllib.request.Request(
            f"{self._url}/api/chat",
            data=body,
            headers={"Content-Type": "application/json"},
        )
        with urllib.request.urlopen(request, timeout=self._timeout) as response:
            reply = json.load(response)
        return reply["message"]["content"], None


def _torch_device(name: str):
    import torch

    if name == "auto":
        return torch.device("cuda" if torch.cuda.is_available() else "cpu")
    return torch.device(name)


# --------------------------------------------------------------------------
# Output cleanup

_DELIMITERS = (("$$", "$$"), ("\\[", "\\]"), ("\\(", "\\)"), ("$", "$"))


def clean_latex(text: str) -> str:
    """Strips code fences and math delimiters that models like to add."""
    s = (text or "").strip()
    s = re.sub(r"^```[\w-]*\s*", "", s)
    s = re.sub(r"\s*```$", "", s).strip()
    for left, right in _DELIMITERS:
        if len(s) >= len(left) + len(right) and s.startswith(left) and s.endswith(right):
            s = s[len(left) : len(s) - len(right)].strip()
            break
    return s


# --------------------------------------------------------------------------
# HTTP


class Handler(BaseHTTPRequestHandler):
    server_version = f"SaberMath/{API_VERSION}"
    protocol_version = "HTTP/1.1"

    # Set by make_server().
    engine: Engine
    token: str | None
    lock: threading.Lock

    def do_GET(self):
        if self.path != "/v1/health":
            return self._error(404, "not_found", f"Unknown path {self.path}")
        if not self._authorized():
            return
        self._json(200, {"ok": True, "api": API_VERSION, "engine": self.engine.name})

    def do_POST(self):
        if self.path != "/v1/recognize":
            return self._error(404, "not_found", f"Unknown path {self.path}")
        if not self._authorized():
            return

        content_type = (self.headers.get("Content-Type") or "").split(";")[0]
        if content_type.strip().lower() != "image/png":
            return self._error(
                415, "unsupported_media_type", "Send the image as image/png"
            )

        try:
            length = int(self.headers.get("Content-Length", ""))
        except ValueError:
            return self._error(400, "bad_request", "Content-Length is required")
        if length <= 0:
            return self._error(400, "bad_request", "Empty body")
        if length > MAX_BODY_BYTES:
            return self._error(
                413, "payload_too_large", f"Images are limited to {MAX_BODY_BYTES} bytes"
            )

        png = self.rfile.read(length)
        if not png.startswith(PNG_SIGNATURE):
            return self._error(415, "unsupported_media_type", "Body is not a PNG")

        started = time.perf_counter()
        try:
            with self.lock:  # models are not thread-safe
                latex, confidence = self.engine.recognize(png)
        except Exception as e:  # noqa: BLE001 - report any engine failure
            log.exception("Recognition failed")
            return self._error(500, "recognition_failed", str(e) or type(e).__name__)
        elapsed_ms = round((time.perf_counter() - started) * 1000)

        latex = clean_latex(latex)
        log.info("Recognized %d bytes in %d ms: %r", len(png), elapsed_ms, latex)
        self._json(
            200,
            {
                "latex": latex,
                "confidence": confidence,
                "engine": self.engine.name,
                "elapsed_ms": elapsed_ms,
            },
        )

    def _authorized(self) -> bool:
        if not self.token:
            return True
        header = self.headers.get("Authorization") or ""
        expected = f"Bearer {self.token}"
        if hmac.compare_digest(header.encode("utf-8"), expected.encode("utf-8")):
            return True
        self._error(401, "unauthorized", "Missing or wrong token")
        return False

    def _error(self, status: int, code: str, message: str):
        # The request body may be unread (e.g. 413), so don't reuse the connection.
        self.close_connection = True
        self._json(status, {"error": code, "message": message})

    def _json(self, status: int, payload: dict):
        body = json.dumps(payload).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        if status == 401:
            self.send_header("WWW-Authenticate", "Bearer")
        if self.close_connection:
            self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, format, *args):
        log.debug("%s - %s", self.address_string(), format % args)


def make_server(engine: Engine, host: str, port: int, token: str | None):
    handler = type(
        "BoundHandler",
        (Handler,),
        {"engine": engine, "token": token or None, "lock": threading.Lock()},
    )
    return ThreadingHTTPServer((host, port), handler)


def build_engine(args) -> Engine:
    if args.engine == "mock":
        return MockEngine(args.mock_latex)
    if args.engine == "texteller":
        return TexTellerEngine(args.device, args.beams, args.onnx)
    if args.engine == "pix2tex":
        return Pix2TexEngine()
    if args.engine == "ollama":
        return OllamaEngine(args.ollama_url, args.ollama_model, args.ollama_timeout)
    raise ValueError(args.engine)


def lan_address() -> str | None:
    """Best guess at this machine's LAN IP. A UDP connect sends no packets."""
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        sock.connect(("10.255.255.255", 1))
        return sock.getsockname()[0]
    except OSError:
        return None
    finally:
        sock.close()


def main(argv=None):
    parser = argparse.ArgumentParser(description="Saber math recognition server")
    parser.add_argument(
        "--engine", choices=["texteller", "pix2tex", "ollama", "mock"], default="texteller"
    )
    parser.add_argument("--host", default="0.0.0.0", help="default: all interfaces")
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument(
        "--token",
        default=os.environ.get("SABER_MATH_TOKEN"),
        help="require 'Authorization: Bearer <token>' (default: $SABER_MATH_TOKEN)",
    )
    parser.add_argument("--device", default="auto", help="texteller: auto, cpu, cuda or mps")
    parser.add_argument("--beams", type=int, default=1, help="texteller: beam search width")
    parser.add_argument("--onnx", action="store_true", help="texteller: use the ONNX model")
    parser.add_argument("--ollama-url", default="http://127.0.0.1:11434")
    parser.add_argument("--ollama-model", default="qwen2.5vl:7b")
    parser.add_argument("--ollama-timeout", type=float, default=120)
    parser.add_argument("--mock-latex", default=r"\frac{a}{b}")
    parser.add_argument("--verbose", action="store_true")
    args = parser.parse_args(argv)

    logging.basicConfig(
        level=logging.DEBUG if args.verbose else logging.INFO,
        format="%(asctime)s %(levelname)s %(message)s",
    )

    log.info("Loading engine %s ...", args.engine)
    engine = build_engine(args)
    server = make_server(engine, args.host, args.port, args.token)

    port = server.server_address[1]
    lan = lan_address()
    log.info("Listening on http://%s:%d", args.host, port)
    if lan and args.host in ("0.0.0.0", ""):
        log.info("Server URL for Saber: http://%s:%d", lan, port)
    if not args.token:
        log.warning("No token set: anyone on your network can use this server.")

    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    sys.exit(main())
