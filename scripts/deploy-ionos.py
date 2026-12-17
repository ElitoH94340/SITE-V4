#!/usr/bin/env python3
"""Déploiement SFTP IONOS — lit scripts/ionos.local.env (gitignoré)."""
from __future__ import annotations

import argparse
import os
import stat
import sys
import urllib.request
from datetime import datetime
from pathlib import Path

try:
    import paramiko
except ImportError:
    print("Installation de paramiko…", file=sys.stderr)
    import subprocess

    subprocess.check_call([sys.executable, "-m", "pip", "install", "paramiko", "-q"])
    import paramiko

ROOT = Path(__file__).resolve().parent.parent
ENV_FILE = Path(__file__).resolve().parent / "ionos.local.env"
OUT_DIR = ROOT / "out"
BACKUP_ROOT = ROOT / "backups-ionos"


def load_env() -> dict[str, str]:
    data = dict(os.environ)
    if ENV_FILE.is_file():
        for line in ENV_FILE.read_text(encoding="utf-8").splitlines():
            line = line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            key, val = line.split("=", 1)
            # Le fichier local prime (évite un IONOS_SFTP_PASSWORD vide dans le shell).
            data[key.strip()] = val.strip()
    return data


def require(cfg: dict[str, str], key: str) -> str:
    val = cfg.get(key, "").strip()
    if not val:
        raise SystemExit(f"Variable manquante : {key}")
    return val


def connect_sftp(cfg: dict[str, str]) -> paramiko.SFTPClient:
    host = require(cfg, "IONOS_SFTP_HOST")
    user = require(cfg, "IONOS_SFTP_USER")
    password = require(cfg, "IONOS_SFTP_PASSWORD")
    port = int(cfg.get("IONOS_SFTP_PORT", "22"))
    transport = paramiko.Transport((host, port))
    transport.connect(username=user, password=password)
    return paramiko.SFTPClient.from_transport(transport), transport


def list_dir(sftp: paramiko.SFTPClient, path: str) -> None:
    print(f"\n--- {path} ---")
    try:
        for attr in sorted(sftp.listdir_attr(path), key=lambda a: a.filename):
            kind = "DIR " if stat.S_ISDIR(attr.st_mode) else "FILE"
            print(f"  {kind} {attr.filename}")
    except OSError as exc:
        print(f"  (inaccessible: {exc})")


def explore(sftp: paramiko.SFTPClient, remote_path: str | None) -> None:
    print("=== Exploration SFTP ===")
    for candidate in (".", "/", "SITE", "app986040144"):
        try:
            list_dir(sftp, candidate)
        except Exception:
            pass
    if remote_path:
        list_dir(sftp, remote_path)


def ensure_remote_dir(sftp: paramiko.SFTPClient, remote_dir: str) -> None:
    remote_dir = remote_dir.replace("\\", "/")
    if remote_dir in ("", "."):
        return
    parts = [p for p in remote_dir.split("/") if p]
    current = ""
    for part in parts:
        current += f"/{part}"
        try:
            sftp.listdir(current)
        except OSError:
            sftp.mkdir(current)


def backup_deploy_collisions(
    sftp: paramiko.SFTPClient, remote_base: str, local_root: Path, dest: Path
) -> None:
    """Sauvegarde uniquement les fichiers distants écrasés par out/ (pas de récursion profonde)."""
    remote_base = remote_base if remote_base not in ("", ".") else "/"
    for item in local_root.rglob("*"):
        if item.is_dir():
            continue
        rel = item.relative_to(local_root).as_posix()
        remote_path = (
            f"/{rel}" if remote_base == "/" else f"{remote_base.rstrip('/')}/{rel}"
        )
        try:
            sftp.stat(remote_path)
        except OSError:
            continue
        local_path = dest / rel
        local_path.parent.mkdir(parents=True, exist_ok=True)
        print(f"  backup {remote_path}")
        sftp.get(remote_path, str(local_path))


def backup_tree(sftp: paramiko.SFTPClient, remote: str, local: Path) -> None:
    local.mkdir(parents=True, exist_ok=True)
    for entry in sftp.listdir_attr(remote):
        name = entry.filename
        remote_path = f"{remote.rstrip('/')}/{name}"
        local_path = local / name
        if stat.S_ISDIR(entry.st_mode):
            backup_tree(sftp, remote_path, local_path)
        else:
            print(f"  dl {remote_path}")
            sftp.get(remote_path, str(local_path))


def upload_tree(sftp: paramiko.SFTPClient, local_root: Path, remote_base: str) -> None:
    remote_base = remote_base if remote_base not in ("", ".") else "/"
    ensure_remote_dir(sftp, remote_base.rstrip("/") or "/")
    for path in sorted(local_root.rglob("*")):
        if not path.is_file() or path.name == ".DS_Store":
            continue
        rel = path.relative_to(local_root).as_posix()
        remote_file = f"{remote_base.rstrip('/')}/{rel}" if remote_base != "/" else f"/{rel}"
        remote_dir = str(Path(remote_file).parent).replace("\\", "/")
        ensure_remote_dir(sftp, remote_dir)
        local_size = path.stat().st_size
        try:
            if sftp.stat(remote_file).st_size == local_size:
                continue
        except OSError:
            pass
        print(f"  up {remote_file}", flush=True)
        sftp.put(str(path), remote_file)


def smoke_test(site_url: str) -> None:
    print(f"\n=== Tests HTTP {site_url} ===\n")
    paths = [
        "/",
        "/doublage/",
        "/evenements/",
        "/fabrique/",
        "/formules/",
        "/quest-ce-que-le-doublage/",
        "/TB_VIDEO_PRESENTATION.mp4",
        "/Doublage-Pour-Tous.mp4",
    ]
    for path in paths:
        url = site_url.rstrip("/") + path
        req = urllib.request.Request(url, method="HEAD")
        try:
            with urllib.request.urlopen(req, timeout=60) as resp:
                print(f"{resp.status} {url}")
        except Exception as exc:
            print(f"ERR {url} ({exc})")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--list", action="store_true")
    parser.add_argument("--backup", action="store_true")
    parser.add_argument("--deploy", action="store_true")
    parser.add_argument("--smoke", action="store_true")
    parser.add_argument("--confirm", action="store_true")
    args = parser.parse_args()

    cfg = load_env()
    remote_path = cfg.get("IONOS_SFTP_REMOTE_PATH", "").strip()

    if args.smoke and not (args.list or args.backup or args.deploy):
        smoke_test(require(cfg, "IONOS_SITE_URL"))
        return

    sftp, transport = connect_sftp(cfg)
    try:
        if args.list or not (args.backup or args.deploy):
            explore(sftp, remote_path or None)

        if args.backup:
            if not remote_path:
                raise SystemExit("IONOS_SFTP_REMOTE_PATH requis pour la sauvegarde.")
            if not OUT_DIR.is_dir():
                raise SystemExit(f"Dossier introuvable : {OUT_DIR}")
            stamp = datetime.now().strftime("%Y%m%d-%H%M%S")
            dest = BACKUP_ROOT / stamp
            print(f"Sauvegarde ciblée (collisions out/) {remote_path} -> {dest}")
            backup_deploy_collisions(sftp, remote_path, OUT_DIR, dest)
            print(f"Sauvegarde terminée : {dest}")

        if args.deploy:
            if not args.confirm:
                raise SystemExit("Ajoutez --confirm après validation du chemin et de la sauvegarde.")
            if not remote_path:
                raise SystemExit("IONOS_SFTP_REMOTE_PATH requis pour le déploiement.")
            if not OUT_DIR.is_dir():
                raise SystemExit(f"Dossier introuvable : {OUT_DIR}")
            print(f"Upload {OUT_DIR} -> {remote_path}")
            upload_tree(sftp, OUT_DIR, remote_path)
            print("Upload terminé.")
    finally:
        sftp.close()
        transport.close()

    if args.smoke:
        smoke_test(require(cfg, "IONOS_SITE_URL"))


if __name__ == "__main__":
    main()