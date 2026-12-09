import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import bundle_driver
import package_app


class DependencyTests(unittest.TestCase):
    def test_install_identity_is_not_assumed_to_be_first_dependency(self):
        linked = """/build/library.dylib:
    /dependency/first.dylib (compatibility version 1.0.0, current version 1.0.0)
    @rpath/library.dylib (compatibility version 1.0.0, current version 1.0.0)
    /dependency/with spaces.dylib (compatibility version 1.0.0, current version 1.0.0)
"""
        commands = """Load command 0
          cmd LC_ID_DYLIB
      cmdsize 56
         name @rpath/library.dylib (offset 24)
Load command 1
          cmd LC_RPATH
      cmdsize 48
         path @loader_path/../other libs (offset 12)
"""
        info = bundle_driver.parse_library(linked, commands)
        self.assertEqual(info.dependencies, ("/dependency/first.dylib", "/dependency/with spaces.dylib"))
        self.assertEqual(info.rpaths, ("@loader_path/../other libs",))

    def test_images_without_install_identity_keep_first_dependency(self):
        linked = """/build/executable:
    /dependency/first.dylib (compatibility version 1.0.0, current version 1.0.0)
"""
        self.assertEqual(bundle_driver.parse_library(linked, "").dependencies, ("/dependency/first.dylib",))

    def test_rpath_uses_declared_search_locations_not_loader_directory(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary).resolve()
            origin = root / "lib/root.dylib"
            origin.parent.mkdir()
            (origin.parent / "child.dylib").write_text("wrong library")
            declared = root / "declared libs"
            declared.mkdir()
            (declared / "child.dylib").write_text("right library")
            runpath = bundle_driver.expand_path("@loader_path/../declared libs", origin, root / "MacOS")
            result = bundle_driver.resolve_dependency("@rpath/child.dylib", origin, root / "MacOS", (runpath,))
            self.assertEqual(result, declared / "child.dylib")
            with self.assertRaises(RuntimeError):
                bundle_driver.resolve_dependency("@rpath/child.dylib", origin, root / "MacOS", ())

    def test_dependency_chain_inherits_runpaths_and_copies_matching_notices(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary).resolve()
            installation = root / "driver/1.0"
            libraries = installation / "lib"
            dependencies = installation / "dependencies"
            libraries.mkdir(parents=True)
            dependencies.mkdir()
            source = libraries / "libpq.99.dylib"
            child = dependencies / "child.dylib"
            grandchild = dependencies / "grandchild.dylib"
            for path in (source, child, grandchild):
                path.write_text(path.name)
            (installation / "COPYRIGHT").write_text("driver notice")
            (dependencies / "LICENSE").write_text("dependency notice")
            inspections = {
                source: bundle_driver.MachOLibrary(None, ("@rpath/child.dylib",), ("@loader_path/../dependencies",)),
                child: bundle_driver.MachOLibrary(None, ("@rpath/grandchild.dylib",), ()),
                grandchild: bundle_driver.MachOLibrary(None, (), ()),
            }
            app = root / "DataDrip.app"
            with patch.object(bundle_driver, "inspect_library", side_effect=lambda path: inspections[path]), patch.object(bundle_driver.subprocess, "run"):
                bundle_driver.PostgresBundler(app).run(source)
            frameworks = app / "Contents/Frameworks"
            self.assertEqual({path.name for path in frameworks.iterdir()}, {"libpq.5.dylib", "child.dylib", "grandchild.dylib"})
            notices = app / "Contents/Resources/DriverNotices"
            notice_contents = {path.read_text() for path in notices.rglob("*") if path.is_file() and path.name != "manifest.json"}
            self.assertEqual(notice_contents, {"driver notice", "dependency notice"})
            manifest = json.loads((notices / "manifest.json").read_text())
            self.assertEqual(sum(len(item["libraries"]) for item in manifest), 3)

    def test_explicit_missing_driver_is_an_error(self):
        with tempfile.TemporaryDirectory() as temporary:
            with self.assertRaisesRegex(RuntimeError, "DATADRIP_LIBPQ"):
                bundle_driver.find_driver(str(Path(temporary) / "missing.dylib"))


class PackagingTests(unittest.TestCase):
    def test_repackaging_removes_stale_driver_and_resource_files(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary).resolve()
            binary = root / "DataDrip"
            binary.write_text("new executable")
            resources = root / "resources"
            resources.mkdir()
            (resources / "current.ttf").write_text("current font")
            info = root / "Info.plist"
            info.write_text("info")
            output = root / "build/DataDrip.app"
            stale = output / "Contents/Frameworks/obsolete.dylib"
            stale.parent.mkdir(parents=True)
            stale.write_text("obsolete driver")
            with patch.object(package_app, "find_driver", return_value=None), patch.object(package_app.subprocess, "run"):
                package_app.package_app(binary, resources, info, output)
            self.assertFalse(stale.exists())
            self.assertEqual((output / "Contents/Resources/current.ttf").read_text(), "current font")
            self.assertEqual((output / "Contents/MacOS/DataDrip").read_text(), "new executable")
            self.assertEqual(list(output.parent.iterdir()), [output])

    def test_failed_signing_preserves_previous_app(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary).resolve()
            binary = root / "DataDrip"
            binary.write_text("new executable")
            resources = root / "resources"
            resources.mkdir()
            info = root / "Info.plist"
            info.write_text("info")
            output = root / "build/DataDrip.app"
            output.mkdir(parents=True)
            (output / "previous").write_text("working app")
            with patch.object(package_app, "find_driver", return_value=None), patch.object(package_app.subprocess, "run", side_effect=subprocess.CalledProcessError(1, "codesign")):
                with self.assertRaises(subprocess.CalledProcessError):
                    package_app.package_app(binary, resources, info, output)
            self.assertEqual((output / "previous").read_text(), "working app")
            self.assertEqual(list(output.parent.iterdir()), [output])

    def test_explicit_missing_server_tools_fail_before_creating_cluster(self):
        script = Path(__file__).resolve().parents[1] / "test-postgres.sh"
        import os
        environment = dict(os.environ, DATADRIP_PG_BIN="/nonexistent/datadrip-test-tools")
        result = subprocess.run(["bash", str(script)], env=environment, capture_output=True, text=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("DATADRIP_PG_BIN", result.stderr)


if __name__ == "__main__":
    unittest.main()
