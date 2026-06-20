#!/usr/bin/env python3
"""Download and parse OpenStreetMap data for a slice of New York.

Fetches roads and buildings from the OpenStreetMap Overpass API for a
bounding box (default: a block near Times Square) and writes a compact JSON
file that ``CityGenerator.gd`` consumes to extrude the 3D city block.

The output schema is intentionally simple so the Godot side does not have to
understand raw Overpass output:

    {
      "meta": {"bbox": [...], "center": {"lat": ..., "lon": ...}, ...},
      "buildings": [
        {"id": 123, "height": 24.0, "footprint": [[lat, lon], ...]},
        ...
      ],
      "roads": [
        {"id": 456, "highway": "primary", "path": [[lat, lon], ...]},
        ...
      ]
    }

Usage:
    python download_osm.py
    python download_osm.py --bbox 40.756 -73.988 40.760 -73.983 --out data/city_block.json

No third-party dependencies are required; only the Python standard library.
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

# A small bounding box centred on Times Square, New York.
# Order: (south_lat, west_lon, north_lat, east_lon)
DEFAULT_BBOX = (40.7570, -73.9890, 40.7600, -73.9840)

OVERPASS_ENDPOINTS = [
    "https://overpass-api.de/api/interpreter",
    "https://overpass.kumi.systems/api/interpreter",
    "https://maps.mail.ru/osm/tools/overpass/api/interpreter",
]

# Rough metres-per-storey, used to estimate a height when an explicit
# ``height`` / ``building:levels`` tag is missing.
METRES_PER_LEVEL = 3.2
DEFAULT_BUILDING_HEIGHT = 12.0


def build_query(bbox: tuple[float, float, float, float]) -> str:
    """Build an Overpass QL query for buildings and roads inside ``bbox``."""
    south, west, north, east = bbox
    bbox_str = f"{south},{west},{north},{east}"
    return f"""
[out:json][timeout:60];
(
  way["building"]({bbox_str});
  way["highway"]({bbox_str});
);
(._;>;);
out body;
""".strip()


def fetch_overpass(query: str) -> dict:
    """POST ``query`` to the Overpass API, trying mirrors with backoff."""
    data = urllib.parse.urlencode({"data": query}).encode("utf-8")
    last_error: Exception | None = None

    for endpoint in OVERPASS_ENDPOINTS:
        for attempt in range(3):
            try:
                print(f"  -> querying {endpoint} (attempt {attempt + 1})")
                req = urllib.request.Request(
                    endpoint,
                    data=data,
                    headers={"User-Agent": "GothamBlues/0.1 (city-generator)"},
                )
                with urllib.request.urlopen(req, timeout=90) as resp:
                    return json.loads(resp.read().decode("utf-8"))
            except (urllib.error.URLError, urllib.error.HTTPError, TimeoutError) as exc:
                last_error = exc
                wait = 2 ** attempt
                print(f"     failed: {exc}; retrying in {wait}s")
                time.sleep(wait)
        print(f"     giving up on {endpoint}, trying next mirror")

    raise RuntimeError(f"All Overpass endpoints failed. Last error: {last_error}")


def estimate_height(tags: dict) -> float:
    """Estimate a building height in metres from OSM tags."""
    if "height" in tags:
        try:
            # ``height`` may be e.g. "24" or "24 m".
            return float(str(tags["height"]).split()[0])
        except (ValueError, IndexError):
            pass
    if "building:levels" in tags:
        try:
            return float(tags["building:levels"]) * METRES_PER_LEVEL
        except ValueError:
            pass
    return DEFAULT_BUILDING_HEIGHT


def parse_elements(raw: dict, bbox: tuple[float, float, float, float]) -> dict:
    """Convert raw Overpass output into the compact Gotham Blues schema."""
    nodes: dict[int, tuple[float, float]] = {}
    ways: list[dict] = []

    for element in raw.get("elements", []):
        if element["type"] == "node":
            nodes[element["id"]] = (element["lat"], element["lon"])
        elif element["type"] == "way":
            ways.append(element)

    buildings: list[dict] = []
    roads: list[dict] = []

    for way in ways:
        tags = way.get("tags", {})
        coords = [
            [nodes[n][0], nodes[n][1]]
            for n in way.get("nodes", [])
            if n in nodes
        ]
        if len(coords) < 2:
            continue

        if "building" in tags:
            buildings.append(
                {
                    "id": way["id"],
                    "height": estimate_height(tags),
                    "footprint": coords,
                }
            )
        elif "highway" in tags:
            roads.append(
                {
                    "id": way["id"],
                    "highway": tags["highway"],
                    "name": tags.get("name", ""),
                    "path": coords,
                }
            )

    south, west, north, east = bbox
    center = {"lat": (south + north) / 2.0, "lon": (west + east) / 2.0}

    return {
        "meta": {
            "source": "OpenStreetMap via Overpass API",
            "bbox": list(bbox),
            "center": center,
            "node_count": len(nodes),
            "building_count": len(buildings),
            "road_count": len(roads),
            "generated_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        },
        "buildings": buildings,
        "roads": roads,
    }


def generate_sample(bbox: tuple[float, float, float, float]) -> dict:
    """Build a small synthetic city block without any network access.

    Useful for offline development / CI where the Overpass API is
    unreachable. Lays out a grid of buildings between simple cross streets.
    """
    south, west, north, east = bbox
    buildings: list[dict] = []
    roads: list[dict] = []

    rows, cols = 5, 5
    lat_step = (north - south) / (rows + 1)
    lon_step = (east - west) / (cols + 1)
    pad = 0.15  # fraction of a cell left as street between footprints

    next_id = 1
    for r in range(rows):
        for c in range(cols):
            b_south = south + (r + 1 + pad) * lat_step
            b_north = south + (r + 2 - pad) * lat_step
            b_west = west + (c + 1 + pad) * lon_step
            b_east = west + (c + 2 - pad) * lon_step
            height = 10.0 + ((r * 7 + c * 13) % 9) * 7.0
            buildings.append(
                {
                    "id": next_id,
                    "height": height,
                    "footprint": [
                        [b_south, b_west],
                        [b_south, b_east],
                        [b_north, b_east],
                        [b_north, b_west],
                        [b_south, b_west],
                    ],
                }
            )
            next_id += 1

    for r in range(rows + 1):
        lat = south + (r + 1) * lat_step
        roads.append(
            {"id": next_id, "highway": "secondary", "name": "Cross St", "path": [[lat, west], [lat, east]]}
        )
        next_id += 1
    for c in range(cols + 1):
        lon = west + (c + 1) * lon_step
        roads.append(
            {"id": next_id, "highway": "primary", "name": "Avenue", "path": [[south, lon], [north, lon]]}
        )
        next_id += 1

    center = {"lat": (south + north) / 2.0, "lon": (west + east) / 2.0}
    return {
        "meta": {
            "source": "synthetic sample (offline)",
            "bbox": list(bbox),
            "center": center,
            "node_count": 0,
            "building_count": len(buildings),
            "road_count": len(roads),
            "generated_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        },
        "buildings": buildings,
        "roads": roads,
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--bbox",
        nargs=4,
        type=float,
        metavar=("SOUTH", "WEST", "NORTH", "EAST"),
        default=list(DEFAULT_BBOX),
        help="Bounding box as south west north east (lat lon lat lon).",
    )
    parser.add_argument(
        "--out",
        default=os.path.join(
            os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
            "data",
            "city_block.json",
        ),
        help="Output JSON path (default: ../data/city_block.json).",
    )
    parser.add_argument(
        "--sample",
        action="store_true",
        help="Generate a synthetic block offline instead of querying Overpass.",
    )
    args = parser.parse_args(argv)

    bbox = tuple(args.bbox)  # type: ignore[assignment]

    if args.sample:
        print(f"Gotham Blues :: generating SAMPLE city block for bbox {bbox}")
        city = generate_sample(bbox)
    else:
        print(f"Gotham Blues :: fetching OSM data for bbox {bbox}")
        query = build_query(bbox)
        raw = fetch_overpass(query)
        city = parse_elements(raw, bbox)

    os.makedirs(os.path.dirname(args.out), exist_ok=True)
    with open(args.out, "w", encoding="utf-8") as fh:
        json.dump(city, fh, indent=2)

    meta = city["meta"]
    print(
        f"Wrote {args.out}: "
        f"{meta['building_count']} buildings, "
        f"{meta['road_count']} roads, "
        f"{meta['node_count']} nodes."
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
