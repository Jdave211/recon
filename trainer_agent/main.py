from __future__ import annotations

import argparse
import json
import os
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

from agent import coach_sync
from body_scan import BodyScanGateway, BodyScanGatewayError


body_scan_gateway = BodyScanGateway()


class Handler(BaseHTTPRequestHandler):
    def do_GET(self) -> None:
        if self.path == "/health":
            self.send_json(200, {"status": "ok"})
            return
        if self.path.startswith("/body-scans/"):
            session_id = self.path.removeprefix("/body-scans/")
            try:
                self.send_json(200, body_scan_gateway.fetch_result(session_id))
            except BodyScanGatewayError as error:
                self.send_json(404, {"error": str(error)})
            return
        self.send_json(404, {"error": "not_found"})

    def do_POST(self) -> None:
        length = int(self.headers.get("content-length", "0"))
        payload = json.loads(self.rfile.read(length).decode("utf-8"))

        if self.path == "/body-scans":
            try:
                self.send_json(201, body_scan_gateway.create_scan(payload))
            except BodyScanGatewayError as error:
                self.send_json(503, {"error": str(error)})
            return

        if self.path.startswith("/body-scans/") and self.path.endswith("/goal"):
            provider_scan_id = self.path.removeprefix("/body-scans/").removesuffix("/goal")
            try:
                self.send_json(201, body_scan_gateway.create_goal(provider_scan_id, payload))
            except BodyScanGatewayError as error:
                self.send_json(502, {"error": str(error)})
            return

        if self.path == "/plan":
            self.send_json(410, {"error": "planning_is_authoritative_in_the_recon_app"})
            return

        if self.path != "/coach":
            self.send_json(404, {"error": "not_found"})
            return

        try:
            response = coach_sync(payload)
            self.send_json(200, response.model_dump())
        except Exception as error:
            self.send_json(500, {"error": str(error)})

    def do_DELETE(self) -> None:
        if not self.path.startswith("/body-scans/"):
            self.send_json(404, {"error": "not_found"})
            return
        provider_scan_id = self.path.removeprefix("/body-scans/")
        try:
            body_scan_gateway.delete_scan(provider_scan_id)
            self.send_json(200, {})
        except BodyScanGatewayError as error:
            self.send_json(502, {"error": str(error)})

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


def run_cli(request_path: Path) -> None:
    request = json.loads(request_path.read_text())
    response = coach_sync(request)
    print(response.model_dump_json(indent=2))


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--request", type=Path, default=Path("data/sample_coach_request.json"))
    parser.add_argument("--serve", action="store_true")
    args = parser.parse_args()

    if args.serve or os.environ.get("PORT"):
        run_server()
    else:
        run_cli(args.request)


if __name__ == "__main__":
    main()
