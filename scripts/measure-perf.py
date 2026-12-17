#!/usr/bin/env python3
"""Mesure chargement production (Playwright) — requêtes réseau et durée."""
from __future__ import annotations

import json
import subprocess
import sys
from pathlib import Path

URLS = [
    "https://doublagetournezbobines.fr/formules/",
    "https://doublagetournezbobines.fr/",
    "https://doublagetournezbobines.fr/doublage/",
    "https://doublagetournezbobines.fr/quest-ce-que-le-doublage/",
]


def ensure_playwright() -> None:
    try:
        import playwright  # noqa: F401
    except ImportError:
        subprocess.check_call([sys.executable, "-m", "pip", "install", "playwright", "-q"])
        subprocess.check_call([sys.executable, "-m", "playwright", "install", "chromium"])


def measure(url: str) -> dict:
    from playwright.sync_api import sync_playwright

    with sync_playwright() as p:
        browser = p.chromium.launch(headless=True)
        page = browser.new_page()
        entries: list[dict] = []

        def on_response(resp):
            try:
                size = resp.headers.get("content-length")
                entries.append(
                    {
                        "url": resp.url,
                        "status": resp.status,
                        "type": resp.request.resource_type,
                        "size": int(size) if size and size.isdigit() else None,
                    }
                )
            except Exception:
                pass

        page.on("response", on_response)
        import time

        t0 = time.perf_counter()
        try:
            page.goto(url, wait_until="domcontentloaded", timeout=300_000)
            dom_ms = (time.perf_counter() - t0) * 1000
            page.wait_for_timeout(2000)
        except Exception as exc:
            dom_ms = (time.perf_counter() - t0) * 1000
            browser.close()
            return {"url": url, "error": str(exc), "domcontentloaded_ms": dom_ms, "entries": entries}

        load_ms = (time.perf_counter() - t0) * 1000
        browser.close()

    videos = [e for e in entries if ".mp4" in e["url"] or ".m4v" in e["url"]]
    total_known = sum(e["size"] or 0 for e in entries if e.get("size"))
    by_type: dict[str, int] = {}
    for e in entries:
        by_type[e["type"]] = by_type.get(e["type"], 0) + 1

    return {
        "url": url,
        "domcontentloaded_ms": round(dom_ms),
        "after_wait_ms": round(load_ms),
        "request_count": len(entries),
        "video_requests": len(videos),
        "video_urls": [v["url"] for v in videos][:30],
        "total_bytes_known": total_known,
        "by_resource_type": by_type,
        "largest": sorted(
            [e for e in entries if e.get("size")],
            key=lambda x: x["size"],
            reverse=True,
        )[:15],
    }


def main() -> None:
    ensure_playwright()
    import os

    out_name = os.environ.get("PERF_OUT", "perf-baseline.json")
    out = Path(__file__).resolve().parent / out_name
    results = [measure(u) for u in URLS]
    out.write_text(json.dumps(results, indent=2), encoding="utf-8")
    for r in results:
        print(
            r.get("url"),
            "dom_ms=",
            r.get("domcontentloaded_ms"),
            "videos=",
            r.get("video_requests"),
            "reqs=",
            r.get("request_count"),
            "known_mb=",
            round((r.get("total_bytes_known") or 0) / 1_048_576, 2),
        )
        if r.get("video_urls"):
            for v in r["video_urls"][:5]:
                print("  video:", v.split("/")[-1])
    print("written", out)


if __name__ == "__main__":
    main()