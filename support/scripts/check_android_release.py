"""Reject accidental plaintext online routing data. Never print matched values."""
import argparse
from pathlib import Path
from urllib.parse import urlsplit
from zipfile import ZipFile


def check(apk):
    config = Path(__file__).resolve().parents[2] / "app/android/online.properties"
    fields = {}
    for line in config.read_text(encoding="utf-8-sig").splitlines():
        key, _, value = line.partition("=")
        fields[key.strip()] = value.strip()
    endpoint, hub, pin = (fields.get(k) for k in ("onlineEndpoint", "onlineHub", "onlinePin"))
    if not all((endpoint, hub, pin)):
        raise SystemExit("Missing local comparison values")
    values = {endpoint, hub, pin, urlsplit(endpoint).hostname, urlsplit("//" + hub).hostname}
    if not all(values):
        raise SystemExit("Invalid local comparison values")
    needles = [v.lower().encode(enc) for v in values for enc in ("utf8", "utf-16le")]
    with ZipFile(apk) as archive:
        if "classes.dex" not in archive.namelist():
            raise SystemExit("Missing Android code")
        for entry in archive.infolist():
            data = archive.read(entry).lower()
            if any(n in data for n in needles):
                raise SystemExit("Blocked: plaintext connection metadata in APK")
            if Path(entry.filename).name.lower() in {"key.properties", "online.properties", "online_session.json"}:
                raise SystemExit("Blocked: private configuration in APK")
    print("Android plaintext check passed")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("apk", type=Path)
    check(parser.parse_args().apk)
