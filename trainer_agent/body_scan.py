from __future__ import annotations

import hashlib
import base64
import os
import uuid
from dataclasses import dataclass, field
from typing import Any

import httpx


class BodyScanGatewayError(RuntimeError):
    pass


@dataclass
class BodyScanGateway:
    base_url: str = "https://platform.bodygram.com"
    timeout_seconds: float = 90
    results: dict[str, dict[str, Any]] = field(default_factory=dict)
    weights: dict[str, float] = field(default_factory=dict)

    @property
    def organization_id(self) -> str:
        return os.environ.get("BODYGRAM_ORG_ID", "").strip()

    @property
    def api_key(self) -> str:
        return os.environ.get("BODYGRAM_API_KEY", "").strip()

    def create_scan(self, payload: dict[str, Any]) -> dict[str, Any]:
        self._require_credentials()
        body = self._bodygram_scan_payload(payload)
        response = self._request(
            "POST",
            f"/api/orgs/{self.organization_id}/scans",
            json=body,
        )
        result = self._normalize_entry(response.get("entry"), session_id=f"scan-{uuid.uuid4()}")
        self.results[result["sessionID"]] = result
        self.weights[result["providerScanID"]] = float(payload["weightPounds"])
        return {"id": result["sessionID"], "status": result["status"]}

    def fetch_result(self, session_id: str) -> dict[str, Any]:
        try:
            return self.results[session_id]
        except KeyError as error:
            raise BodyScanGatewayError("Scan session was not found or has expired.") from error

    def create_goal(self, provider_scan_id: str, payload: dict[str, Any]) -> dict[str, Any]:
        self._require_credentials()
        source_weight = self.weights.get(provider_scan_id)
        target_weight = float(payload["targetWeightPounds"])
        parameters = list(payload.get("adjustments", []))
        if source_weight and source_weight > 0:
            parameters.append(
                {
                    "name": "weight",
                    "percentage": (target_weight / source_weight - 1) * 100,
                }
            )
        response = self._request(
            "POST",
            f"/api/orgs/{self.organization_id}/scans/{provider_scan_id}/adjust",
            json={
                "customScanId": f"recon-goal-{uuid.uuid4()}",
                "parameters": parameters,
            },
        )
        result = self._normalize_entry(response.get("entry"), session_id=f"goal-{uuid.uuid4()}")
        self.results[result["sessionID"]] = result
        self.weights[result["providerScanID"]] = target_weight
        return result

    def delete_scan(self, provider_scan_id: str) -> None:
        self._require_credentials()
        self._request(
            "DELETE",
            f"/api/orgs/{self.organization_id}/scans/{provider_scan_id}",
        )
        self.results = {
            session_id: result
            for session_id, result in self.results.items()
            if result.get("providerScanID") != provider_scan_id
        }
        self.weights.pop(provider_scan_id, None)

    def _bodygram_scan_payload(self, payload: dict[str, Any]) -> dict[str, Any]:
        inputs = {
            "age": int(payload["age"]),
            "gender": payload["sex"],
            "height": round(float(payload["heightInches"]) * 25.4),
            "weight": round(float(payload["weightPounds"]) * 453.59237),
        }
        front = payload.get("frontImageData")
        side = payload.get("sideImageData")
        if front and side:
            inputs["frontPhoto"] = front
            inputs["rightPhoto"] = side
            return {"photoScan": inputs}
        return {"statsEstimations": inputs}

    def _normalize_entry(self, entry: Any, session_id: str) -> dict[str, Any]:
        if not isinstance(entry, dict):
            raise BodyScanGatewayError("Bodygram returned an incomplete scan response.")
        status = entry.get("status")
        if status != "success":
            message = entry.get("message") or "Bodygram could not create an anatomy model from this scan."
            raise BodyScanGatewayError(message)
        avatar = entry.get("avatar") or {}
        geometry = avatar.get("data")
        return {
            "sessionID": session_id,
            "providerScanID": entry["id"],
            "provider": "bodygram",
            "status": "ready",
            "measurements": entry.get("measurements") or [],
            "geometryData": geometry,
            "topologySignature": self._topology_signature(geometry),
            "failureMessage": None,
        }

    def _topology_signature(self, geometry: str | None) -> str | None:
        if not geometry:
            return None
        try:
            obj = base64.b64decode(geometry).decode("utf-8", errors="ignore")
        except (ValueError, TypeError):
            obj = geometry
        vertex_count = 0
        faces: list[str] = []
        for line in obj.splitlines():
            stripped = line.strip()
            if stripped.startswith("v "):
                vertex_count += 1
            elif stripped.startswith("f "):
                faces.append(" ".join(stripped.split()))
        if not vertex_count or not faces:
            return None
        topology = f"{vertex_count}|{len(faces)}|" + "\n".join(faces)
        digest = hashlib.sha256(topology.encode("utf-8")).hexdigest()[:20]
        return f"obj-{vertex_count}-{len(faces)}-{digest}"

    def _request(self, method: str, path: str, json: dict[str, Any] | None = None) -> dict[str, Any]:
        try:
            with httpx.Client(base_url=self.base_url, timeout=self.timeout_seconds) as client:
                response = client.request(
                    method,
                    path,
                    headers={"Authorization": self.api_key, "Accept": "application/json"},
                    json=json,
                )
            response.raise_for_status()
            if response.status_code == 204 or not response.content:
                return {}
            return response.json()
        except (httpx.HTTPError, ValueError) as error:
            raise BodyScanGatewayError(f"Bodygram request failed: {error}") from error

    def _require_credentials(self) -> None:
        if not self.organization_id or not self.api_key:
            raise BodyScanGatewayError(
                "Live body scanning is not configured. Set BODYGRAM_ORG_ID and BODYGRAM_API_KEY."
            )
