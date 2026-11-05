#!/usr/bin/env python3
"""Probe Google search/reverse-geocoding without modifying the app or storing results.

Set GOOGLE_MAPS_PROBE_KEY locally. Enable Geocoding API and Places API (New)
and billing first. This makes one request to each API and may incur charges.
The API key, response content and addresses are never printed or saved.
This does not test Maps SDK for iOS rendering or device network access.
"""
import argparse
import json
import os
import time
import urllib.error
import urllib.parse
import urllib.request


def request(label, url, *, headers=None, body=None):
    started = time.monotonic()
    req = urllib.request.Request(url, data=body, headers=headers or {})
    try:
        with urllib.request.urlopen(req, timeout=20) as response:
            status = response.status
            payload = json.load(response)
    except urllib.error.HTTPError as error:
        # Never print exceptions or URLs: the geocoding URL contains the key.
        try:
            payload = json.loads(error.read())
        except (ValueError, OSError):
            payload = {}
        code = payload.get("error", {}).get("status", "HTTP_ERROR")
        print(f"{label}: HTTP {error.code}, status={code}")
        return False
    except (urllib.error.URLError, TimeoutError, OSError, ValueError) as error:
        print(f"{label}: transport/decoding failure ({type(error).__name__})")
        return False
    elapsed = time.monotonic() - started
    if label == "reverse":
        code = payload.get("status", "UNKNOWN")
        results = payload.get("results", [])
        count = sum(bool(item.get("formatted_address")) for item in results)
        print(f"reverse: HTTP {status}, status={code}, addresses={count}, seconds={elapsed:.2f}")
        return code == "OK" and count > 0
    places = payload.get("places", [])
    print(f"search: HTTP {status}, places={len(places)}, seconds={elapsed:.2f}")
    return bool(places)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.parse_args()
    key = os.environ.get("GOOGLE_MAPS_PROBE_KEY", "").strip()
    if not key:
        print("Missing GOOGLE_MAPS_PROBE_KEY. Set it locally; do not pass the key as a CLI argument.")
        return 2
    reverse_url = "https://maps.googleapis.com/maps/api/geocode/json?" + urllib.parse.urlencode({
        "latlng": "35.681324,139.76562", "language": "ja", "key": key,
    })
    reverse = request("reverse", reverse_url)
    search = request("search", "https://places.googleapis.com/v1/places:searchText", headers={
        "Content-Type": "application/json", "X-Goog-Api-Key": key,
        "X-Goog-FieldMask": "places.id,places.displayName,places.formattedAddress,places.location",
    }, body=json.dumps({"textQuery": "東京駅 日本", "languageCode": "ja"}).encode())
    print("Maps SDK rendering and Simulator/device connectivity: NOT TESTED")
    return 0 if reverse and search else 1


if __name__ == "__main__":
    raise SystemExit(main())
