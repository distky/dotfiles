"""python3 tests/tools/test_java_update.py: offline tests of tools/java_update.py."""

import hashlib
import json
import sys
import unittest
from pathlib import Path
from unittest import mock

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "tools"))
sys.dont_write_bytecode = True
import java_update as tool  # noqa: E402

SOURCE = tool.CONTAINERFILE.read_text()
LUA = tool.SPRING_LUA.read_text()


def changed_lines(before, after):
    return [new for old, new in zip(before.splitlines(), after.splitlines()) if old != new]


class JavaUpdate(unittest.TestCase):
    def serve(self, pages):
        def fetch(url):
            page = pages[url]
            return page if isinstance(page, bytes) else page.encode()

        patch = mock.patch.object(tool, "fetch", fetch)
        patch.start()
        self.addCleanup(patch.stop)

    def test_reads_every_pin_of_the_real_containerfile(self):
        self.assertEqual(set(tool.survey_pinned(SOURCE)), set(tool.PIECES))
        self.assertEqual(len(tool.images_of(SOURCE)), 2)

    def test_newest_compares_numbers(self):
        self.assertEqual(tool.newest(["1.9.0", "1.10.0", "1.2.30"]), "1.10.0")

    def test_spring_skips_prereleases(self):
        versions = {"2.6.2026122400": "", "2.10.0": "", "2.9.1": "", "latest": ""}
        self.serve({tool.OPEN_VSX: json.dumps({"allVersions": versions})})
        self.assertEqual(tool.latest_version("spring"), "2.10.0")

    def test_updates_url_and_checksum_together(self):
        base = tool.MAVEN + "org/projectlombok/lombok/"
        url, jar = base + "9.9.9/lombok-9.9.9.jar", b"jar"
        self.serve(
            {
                base + "maven-metadata.xml": "<release>9.9.9</release>",
                url: jar,
                url + ".sha1": hashlib.sha1(jar).hexdigest(),
            }
        )
        lines = changed_lines(SOURCE, tool.candidate(SOURCE, {"lombok"}))
        self.assertEqual(len(lines), 2)
        self.assertIn(hashlib.sha256(jar).hexdigest(), lines[0])
        self.assertIn(url, lines[1])

    def test_refuses_a_jar_that_does_not_match(self):
        url = tool.MAVEN + "org/projectlombok/lombok/9.9.9/lombok-9.9.9.jar"
        self.serve({url: b"other", url + ".sha1": hashlib.sha1(b"jar").hexdigest()})
        with self.assertRaises(tool.Problem):
            tool.download("lombok", "9.9.9")

    def test_moves_both_images_to_another_jdk(self):
        jdk = tool.jdk_of(SOURCE) + 4
        after = tool.replace_images(SOURCE, jdk, {"": "a" * 64, "-builder": "b" * 64})
        self.assertEqual(tool.images_of(after), {str(jdk): "a" * 64, f"{jdk}-builder": "b" * 64})
        self.assertEqual(len(changed_lines(SOURCE, after)), 4)

    def test_spring_plugins_must_match(self):
        page = f"{tool.OPEN_VSX}/9.9.9/file/package.json"
        jars = tool.re.findall(r'"/opt/spring/jdtls/(.+?\.jar)"', LUA)
        for extra, fine in (([], True), (["new.jar"], False)):
            package = {"contributes": {"javaExtensions": [f"./jars/{jar}" for jar in jars + extra]}}
            self.serve({page: json.dumps(package)})
            if fine:
                tool.check_spring_plugins("9.9.9", LUA, SOURCE)
            else:
                with self.assertRaisesRegex(tool.Problem, "new.jar"):
                    tool.check_spring_plugins("9.9.9", LUA, SOURCE)

    def test_containerfile_changes_only_after_the_test_passes(self):
        for failing in ("build", "verify", None):
            with (
                mock.patch.object(tool, "candidate", lambda *_: SOURCE + "# new\n"),
                mock.patch.object(tool, "CONTAINERFILE") as file,
                mock.patch.object(tool, "build") as build,
                mock.patch.object(tool, "verify") as verify,
                mock.patch("builtins.print"),
            ):
                if failing:
                    {"build": build, "verify": verify}[failing].side_effect = tool.Problem("no")
                    with self.assertRaises(tool.Problem):
                        tool.update(SOURCE, {"lombok"}, None)
                    file.write_text.assert_not_called()
                else:
                    tool.update(SOURCE, {"lombok"}, None)
                    file.write_text.assert_called_once_with(SOURCE + "# new\n")


if __name__ == "__main__":
    unittest.main()
