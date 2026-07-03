import json
import os
import sqlite3
from contextlib import contextmanager
from typing import List, Optional

from fastapi import FastAPI, HTTPException
from fastapi.concurrency import run_in_threadpool
from fastapi.staticfiles import StaticFiles
from ping3 import ping
from pydantic import BaseModel, Field
from wakeonlan import send_magic_packet

app = FastAPI(title="HomeLink Control Room", version="1.0.0")

DB_PATH = os.getenv("DB_PATH", "/app/data/dashboard.db")
DEFAULT_DEVICE_NAME = os.getenv("DEFAULT_DEVICE_NAME", "Main PC")
DEFAULT_DEVICE_IP = os.getenv("HOST_LAN_IP", "192.168.1.100")
DEFAULT_DEVICE_MAC = os.getenv("HOST_MAC", "") or None


@contextmanager
def get_db():
    os.makedirs(os.path.dirname(DB_PATH), exist_ok=True)
    conn = sqlite3.connect(DB_PATH)
    conn.row_factory = sqlite3.Row
    try:
        yield conn
    finally:
        conn.close()


def init_db():
    with get_db() as conn:
        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS devices (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL,
                ip TEXT NOT NULL,
                mac TEXT,
                services TEXT,
                notes TEXT
            )
            """
        )
        if conn.execute("SELECT COUNT(*) FROM devices").fetchone()[0] == 0:
            conn.execute(
                "INSERT INTO devices (name, ip, mac, services, notes) VALUES (?, ?, ?, ?, ?)",
                (
                    DEFAULT_DEVICE_NAME,
                    DEFAULT_DEVICE_IP,
                    DEFAULT_DEVICE_MAC,
                    '["RDP", "SSH", "Sunshine"]',
                    "Windows host",
                ),
            )
        elif DEFAULT_DEVICE_IP != "192.168.1.100":
            conn.execute(
                """
                UPDATE devices
                SET ip = ?,
                    mac = CASE
                        WHEN mac IS NULL OR mac = '' OR mac = 'AA:BB:CC:DD:EE:FF' THEN ?
                        ELSE mac
                    END
                WHERE name = ? AND ip = '192.168.1.100'
                """,
                (DEFAULT_DEVICE_IP, DEFAULT_DEVICE_MAC, DEFAULT_DEVICE_NAME),
            )
        host = conn.execute(
            "SELECT id, services FROM devices WHERE name = ?", (DEFAULT_DEVICE_NAME,)
        ).fetchone()
        if host:
            services = json.loads(host["services"]) if host["services"] else []
            if "Sunshine" not in services:
                services.append("Sunshine")
                conn.execute(
                    "UPDATE devices SET services = ? WHERE id = ?",
                    (json.dumps(services), host["id"]),
                )
        conn.commit()


init_db()


class DeviceCreate(BaseModel):
    name: str
    ip: str
    mac: Optional[str] = None
    services: List[str] = Field(default_factory=list)
    notes: str = ""


class DeviceUpdate(BaseModel):
    name: Optional[str] = None
    ip: Optional[str] = None
    mac: Optional[str] = None
    services: Optional[List[str]] = None
    notes: Optional[str] = None


class DeviceResponse(BaseModel):
    id: int
    name: str
    ip: str
    mac: Optional[str]
    services: List[str]
    notes: str
    online: bool = False


def device_from_row(row: sqlite3.Row, online: bool = False) -> DeviceResponse:
    return DeviceResponse(
        id=row["id"],
        name=row["name"],
        ip=row["ip"],
        mac=row["mac"],
        services=json.loads(row["services"]) if row["services"] else [],
        notes=row["notes"] or "",
        online=online,
    )


@app.get("/api/devices", response_model=List[DeviceResponse])
async def get_devices():
    with get_db() as conn:
        rows = conn.execute("SELECT * FROM devices ORDER BY name").fetchall()

    result = []
    for row in rows:
        is_online = await run_in_threadpool(lambda ip=row["ip"]: ping(ip, timeout=1) is not None)
        result.append(device_from_row(row, is_online))
    return result


@app.post("/api/devices", status_code=201)
async def create_device(device: DeviceCreate):
    with get_db() as conn:
        cursor = conn.execute(
            "INSERT INTO devices (name, ip, mac, services, notes) VALUES (?, ?, ?, ?, ?)",
            (device.name, device.ip, device.mac, json.dumps(device.services), device.notes),
        )
        conn.commit()
        return {"id": cursor.lastrowid, "status": "created"}


@app.put("/api/devices/{device_id}")
async def update_device(device_id: int, update: DeviceUpdate):
    with get_db() as conn:
        existing = conn.execute("SELECT * FROM devices WHERE id = ?", (device_id,)).fetchone()
        if not existing:
            raise HTTPException(404, "Device not found")
        conn.execute(
            "UPDATE devices SET name=?, ip=?, mac=?, services=?, notes=? WHERE id=?",
            (
                update.name if update.name is not None else existing["name"],
                update.ip if update.ip is not None else existing["ip"],
                update.mac if update.mac is not None else existing["mac"],
                json.dumps(update.services) if update.services is not None else existing["services"],
                update.notes if update.notes is not None else existing["notes"],
                device_id,
            ),
        )
        conn.commit()
    return {"status": "updated"}


@app.delete("/api/devices/{device_id}")
async def delete_device(device_id: int):
    with get_db() as conn:
        cursor = conn.execute("DELETE FROM devices WHERE id = ?", (device_id,))
        conn.commit()
    if cursor.rowcount == 0:
        raise HTTPException(404, "Device not found")
    return {"status": "deleted"}


@app.post("/api/devices/{device_id}/wake")
async def wake_device(device_id: int):
    with get_db() as conn:
        row = conn.execute("SELECT mac FROM devices WHERE id = ?", (device_id,)).fetchone()
    if not row:
        raise HTTPException(404, "Device not found")
    if not row["mac"]:
        raise HTTPException(400, "MAC address required for Wake-on-LAN")

    broadcast_ip = os.getenv("WOL_BROADCAST", "192.168.1.255")
    try:
        await run_in_threadpool(send_magic_packet, row["mac"], ip_address=broadcast_ip)
        return {"status": "Magic packet sent"}
    except Exception as exc:
        raise HTTPException(500, f"WoL failed: {exc}") from exc


@app.get("/api/devices/{device_id}/ping")
async def ping_device(device_id: int):
    with get_db() as conn:
        row = conn.execute("SELECT ip FROM devices WHERE id = ?", (device_id,)).fetchone()
    if not row:
        raise HTTPException(404, "Device not found")

    result = await run_in_threadpool(ping, row["ip"], 2)
    return {
        "online": result is not None,
        "latency_ms": round(result * 1000, 2) if result is not None else None,
    }


@app.get("/api/info")
async def info():
    return {"status": "HomeLink Operational", "version": "1.0"}


@app.get("/health")
async def health():
    return {"status": "ok"}


app.mount("/", StaticFiles(directory="static", html=True), name="frontend")
