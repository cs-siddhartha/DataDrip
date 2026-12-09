#!/usr/bin/env python3
"""Build a fresh, signed app bundle and publish it only after packaging succeeds."""
from __future__ import annotations
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

from bundle_driver import MAC_ROOT, PostgresBundler, find_driver


def publish_bundle(staged: Path, destination: Path) -> None:
    previous = staged.parent / "previous.app"
    if destination.exists():
        destination.rename(previous)
    try:
        staged.rename(destination)
    except OSError:
        if previous.exists():
            previous.rename(destination)
        raise


def package_app(binary: Path, resources: Path, info: Path, destination: Path) -> None:
    destination.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".datadrip-package-", dir=destination.parent) as temporary:
        staged = Path(temporary) / destination.name
        contents = staged / "Contents"
        (contents / "MacOS").mkdir(parents=True)
        shutil.copy2(binary, contents / "MacOS/DataDrip")
        shutil.copytree(resources, contents / "Resources")
        shutil.copy2(info, contents / "Info.plist")
        source = find_driver(os.environ.get("DATADRIP_LIBPQ"))
        if source is None:
            print("PostgreSQL driver not found. This bundle supports SQLite only.")
        else:
            PostgresBundler(staged).run(source)
        subprocess.run(["codesign", "--force", "--sign", "-", str(staged)], check=True)
        subprocess.run(["codesign", "--verify", "--deep", "--strict", str(staged)], check=True)
        publish_bundle(staged, destination)
    print(f"Built {destination}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--binary", required=True, type=Path)
    parser.add_argument("--resources", type=Path, default=MAC_ROOT / "Resources")
    parser.add_argument("--info", type=Path, default=MAC_ROOT / "Configuration/Info.plist")
    parser.add_argument("--output", type=Path, default=MAC_ROOT / "build/DataDrip.app")
    args = parser.parse_args()
    package_app(args.binary.resolve(), args.resources.resolve(), args.info.resolve(), args.output.resolve())


if __name__ == "__main__":
    main()
