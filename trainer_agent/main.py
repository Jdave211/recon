from __future__ import annotations

import argparse
import json
import os
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

from agent import create_plan_sync


class Handler(BaseHTTPRequestHandler):
    def do_GET(self) -> None:
        if self.path == "/health":
            self.send_json(200, {"status": "ok"})
            return
        self.send_json(404, {"error": "not_found"})

    def do_POST(self) -> None:
        if self.path != "/plan":
            self.send_json(404, {"error": "not_found"})
            return

        length = int(self.headers.get("content-length", "0"))
        payload = json.loads(self.rfile.read(length).decode("utf-8"))
        try:
            plan = create_plan_sync(payload)
            self.send_json(200, plan.model_dump())
        except Exception as error:
            self.send_json(500, {"error": str(error)})

    def send_json(self, status: int, payload: dict) -> None:
        body = json.dumps(payload, indent=2).encode("utf-8")
        self.send_response(status)
        self.send_header("content-type", "application/json")
        self.send_header("content-length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


def run_server() -> None:
    port = int(os.environ.get("PORT", "8765"))
    server = HTTPServer(("127.0.0.1", port), Handler)
    print(f"Recon trainer agent listening on http://127.0.0.1:{port}")
    server.serve_forever()


def run_cli(profile_path: Path) -> None:
    profile = json.loads(profile_path.read_text())
    plan = create_plan_sync(profile)
    print(plan.model_dump_json(indent=2))


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--profile", type=Path, default=Path("data/sample_profile.json"))
    parser.add_argument("--serve", action="store_true")
    args = parser.parse_args()

    if args.serve or os.environ.get("PORT"):
        run_server()
    else:
        run_cli(args.profile)


if __name__ == "__main__":
    main()
