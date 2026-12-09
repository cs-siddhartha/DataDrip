#!/usr/bin/env python3
"""Relocate libpq and its dependency graph into an application bundle."""
from __future__ import annotations
import argparse
from dataclasses import dataclass
import json
import os
from pathlib import Path
import re
import shutil
import subprocess


MAC_ROOT = Path(__file__).resolve().parents[1]
DEFAULT_PATHS = MAC_ROOT / "Sources/CDatabase/PostgresLibraryPaths.inc"
SYSTEM_PREFIXES = ("/usr/lib/", "/System/Library/")


@dataclass(frozen=True)
class MachOLibrary:
    identity: str | None
    dependencies: tuple[str, ...]
    rpaths: tuple[str, ...]


def parse_library(linked_output: str, load_commands: str) -> MachOLibrary:
    command = None
    identity = None
    rpaths = []
    for line in load_commands.splitlines():
        line = line.strip()
        if line.startswith("cmd "):
            command = line.split(maxsplit=1)[1]
        elif command == "LC_ID_DYLIB" and line.startswith("name "):
            identity = line[5:].rsplit(" (offset ", 1)[0]
        elif command == "LC_RPATH" and line.startswith("path "):
            rpaths.append(line[5:].rsplit(" (offset ", 1)[0])
    dependencies = []
    for line in linked_output.splitlines():
        match = re.match(r"^\s+(.+?)\s+\(compatibility version ", line)
        if match and match[1] != identity:
            dependencies.append(match[1])
    return MachOLibrary(identity, tuple(dependencies), tuple(rpaths))


def inspect_library(path: Path) -> MachOLibrary:
    linked = subprocess.check_output(["otool", "-L", str(path)], text=True)
    commands = subprocess.check_output(["otool", "-l", str(path)], text=True)
    return parse_library(linked, commands)


def default_library_paths() -> list[Path]:
    return [Path(path) for path in json.loads("[" + DEFAULT_PATHS.read_text() + "]")]


def find_driver(override: str | None) -> Path | None:
    if override is not None:
        path = Path(override).expanduser()
        if not path.is_file():
            raise RuntimeError(f"DATADRIP_LIBPQ does not name a library file: {override!r}")
        return path
    return next((path for path in default_library_paths() if path.is_file()), None)


def expand_path(path: str, origin: Path, executable_directory: Path) -> Path:
    if path.startswith("@loader_path/"):
        return origin.parent / path.removeprefix("@loader_path/")
    if path == "@loader_path":
        return origin.parent
    if path.startswith("@executable_path/"):
        return executable_directory / path.removeprefix("@executable_path/")
    if path == "@executable_path":
        return executable_directory
    result = Path(path)
    if result.is_absolute():
        return result
    raise RuntimeError(f"Unsupported relative Mach-O path {path!r} in {origin}")


def resolve_dependency(dependency: str, origin: Path, executable_directory: Path, runpaths: tuple[Path, ...]) -> Path:
    if dependency.startswith("@rpath/"):
        suffix = dependency.removeprefix("@rpath/")
        candidates = [directory / suffix for directory in runpaths]
    else:
        candidates = [expand_path(dependency, origin, executable_directory)]
    found = next((path for path in candidates if path.is_file()), None)
    if found is None:
        searched = ", ".join(str(path) for path in candidates) or "no LC_RPATH entries"
        raise RuntimeError(f"Cannot resolve {dependency!r} in {origin}; searched {searched}")
    return found.resolve()


def installation_root(library: Path) -> Path:
    return library.parent.parent if library.parent.name in ("lib", "lib64") else library.parent


def installation_notices(root: Path) -> list[Path]:
    names = ("COPYRIGHT", "LICENSE", "LICENSE.txt", "LICENSE.md", "NOTICE", "server_license.txt")
    return [root / name for name in names if (root / name).is_file()]


class PostgresBundler:
    def __init__(self, app: Path):
        self.frameworks = app / "Contents/Frameworks"
        self.resources = app / "Contents/Resources"
        self.executable_directory = app / "Contents/MacOS"
        self.bundled: dict[Path, str] = {}
        self.names: dict[str, Path] = {}

    def bundle(self, origin: Path, inherited_runpaths: tuple[Path, ...] = (), destination_name: str | None = None) -> str:
        origin = origin.resolve()
        if origin in self.bundled:
            return self.bundled[origin]
        name = destination_name or origin.name
        if name in self.names and self.names[name] != origin:
            raise RuntimeError(f"Conflicting dynamic library names: {origin} and {self.names[name]}")
        self.bundled[origin] = name
        self.names[name] = origin
        self.frameworks.mkdir(parents=True, exist_ok=True)
        destination = self.frameworks / name
        shutil.copy2(origin, destination)
        destination.chmod(0o755)
        info = inspect_library(origin)
        runpaths = tuple(expand_path(path, origin, self.executable_directory) for path in info.rpaths) + inherited_runpaths
        for dependency in info.dependencies:
            if dependency.startswith(SYSTEM_PREFIXES):
                continue
            resolved = resolve_dependency(dependency, origin, self.executable_directory, runpaths)
            bundled_name = self.bundle(resolved, runpaths)
            subprocess.run(["install_name_tool", "-change", dependency, f"@loader_path/{bundled_name}", str(destination)], check=True)
        subprocess.run(["install_name_tool", "-id", f"@rpath/{name}", str(destination)], check=True)
        subprocess.run(["codesign", "--force", "--sign", "-", str(destination)], check=True)
        return name

    def copy_notices(self) -> None:
        notice_directory = self.resources / "DriverNotices"
        manifest = []
        for root in sorted({installation_root(path) for path in self.bundled}):
            notices = installation_notices(root)
            if not notices:
                raise RuntimeError(f"No redistribution notice found in bundled library installation {root}")
            label = re.sub(r"[^A-Za-z0-9_.-]", "_", root.parent.name + "-" + root.name)
            destination = notice_directory / label
            destination.mkdir(parents=True, exist_ok=True)
            for notice in notices:
                shutil.copy2(notice, destination / notice.name)
            manifest.append({"installation": label, "libraries": [name for path, name in self.bundled.items() if installation_root(path) == root], "notices": [str(Path(label) / notice.name) for notice in notices]})
        notice_directory.mkdir(parents=True, exist_ok=True)
        (notice_directory / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")

    def run(self, source: Path) -> None:
        self.bundle(source, destination_name="libpq.5.dylib")
        self.copy_notices()
        print(f"Bundled PostgreSQL driver and {len(self.bundled) - 1} dependent libraries.")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    args = parser.parse_args()
    source = find_driver(os.environ.get("DATADRIP_LIBPQ"))
    if source is None:
        print("PostgreSQL driver not found. This bundle supports SQLite only.")
        return
    PostgresBundler(args.app).run(source)


if __name__ == "__main__":
    main()
