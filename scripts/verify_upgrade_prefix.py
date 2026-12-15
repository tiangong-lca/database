"""Materialize the exact archived SQL prefix for an isolated, populated upgrade test."""
from __future__ import annotations

import hashlib
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
SEARCH = "20260810210000_search_text_array_and_review_guard.sql"
ARCHIVED = "de0b3fdfa2e4afae7cff07ef3425e7d7388a08b54084b861b857e4dc90686037"
REPLAY = "f54eff2a72ed2926c5b142c091fdfad493f75e61fc90a27f7ae241983d8c15ab"


def blob_id(data: bytes) -> str:
    return hashlib.sha1(f"blob {len(data)}\0".encode() + data, usedforsecurity=False).hexdigest()


def source_bytes(name: str, current: bytes, original: bytes) -> bytes:
    if current == original:
        return original
    if (name == SEARCH and hashlib.sha256(original).hexdigest() == ARCHIVED
            and hashlib.sha256(current).hexdigest() == REPLAY):
        return original
    raise ValueError(f"Unexpected change to canonical migration {name}")


def verify_prefix(base: str, version: str, destination: Path | None = None) -> None:
    """Compare every historical blob, including the exact before/after replay pair."""
    def git(*args: str) -> bytes:
        return subprocess.check_output(["git", *args], cwd=ROOT)

    directory = ROOT / "supabase/migrations"
    archived = {}
    for line in git("ls-tree", "-r", base, "--", "supabase/migrations").decode().splitlines():
        meta, path = line.split("\t", 1)
        mode, kind, oid = meta.split()
        if not path.endswith(".sql"):
            continue
        if mode != "100644" or kind != "blob" or Path(path).parent != Path("supabase/migrations"):
            raise ValueError(f"Unexpected canonical path {path}")
        archived[Path(path).name] = oid
    current = {p.name for p in directory.glob("*.sql") if p.name.split("_", 1)[0] <= version}
    if current != archived.keys() or max(name.split("_", 1)[0] for name in current) != version:
        raise ValueError("Canonical migration inventory or version mismatch")

    if destination is not None:
        if destination.is_symlink() or not destination.is_dir() or any(destination.iterdir()):
            raise ValueError("Expected a new empty upgrade directory")
        target = destination / "supabase/migrations"
        target.mkdir(parents=True)
        # Retain the running isolated project's ID, ports and local settings.
        for relative in ("supabase/config.toml", "supabase/templates/recovery.html"):
            source = ROOT / relative
            if source.is_symlink() or not source.is_file():
                raise ValueError(f"Expected a regular Supabase project input {relative}")
            copy = destination / relative
            copy.parent.mkdir(parents=True, exist_ok=True)
            copy.write_bytes(source.read_bytes())

    for name, oid in archived.items():
        path = directory / name
        if path.is_symlink() or not path.is_file() or path.stat().st_mode & 0o111:
            raise ValueError(f"Unexpected migration file {name}")
        actual = path.read_bytes()
        # Compare the Git blob identity and avoid spawning a process per unchanged file.
        original = actual if blob_id(actual) == oid else git("cat-file", "blob", oid)
        payload = source_bytes(name, actual, original)
        if blob_id(payload) != oid:
            raise ValueError(f"Canonical blob mismatch for {name}")
        if destination is not None:
            dest = target / name
            dest.write_bytes(payload)
            if blob_id(dest.read_bytes()) != oid:
                raise ValueError(f"Materialized prefix mismatch for {name}")
    print(f"Verified {len(archived)} canonical migrations through {version} at {base}")
