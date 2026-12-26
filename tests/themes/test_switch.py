"""python3 tests/themes/test_switch.py: switches palettes in a copy of the repo; never touches $HOME."""

import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]


class Switch(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.repo = Path(tmp.name).resolve() / "repo"
        shutil.copytree(REPO, self.repo, symlinks=True, ignore=shutil.ignore_patterns(".git", ".scratch", "nvim-data"))
        self.current = self.repo / "themes/palette.toml"
        # Records what would be run, instead of running it.
        self.bin = self.repo.parent / "bin"
        self.bin.mkdir()
        self.log = self.repo.parent / "log"
        self.log.touch()
        for tool in ("chezmoi", "bat", "pkill", "herdr", "tmux"):
            self.stub(tool, "")
        self.source = self.repo.parent
        self.add("one", "#112233")
        self.add("two", "#445566")

    def stub(self, tool, body):
        path = self.bin / tool
        path.write_text(f'#!/bin/sh\necho "{tool} $*" >> "{self.log}"\n{body}\n')
        path.chmod(0o755)

    def add(self, name, purple):
        text = (REPO / "themes/palettes/catppuccin.toml").read_text()
        (self.repo / f"themes/palettes/{name}.toml").write_text(text.replace("#CBA6F7", purple))

    def run_switch(self, *args):
        env = {**os.environ, "PATH": f"{self.bin}:/usr/bin:/bin", "HOME": str(self.repo.parent)}
        return subprocess.run([sys.executable, "themes/switch.py", *args], cwd=self.repo, env=env,
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)

    def ghostty(self):
        return (self.repo / "dot_config/ghostty/themes/palette-dark").read_text().upper()

    def test_switches_by_moving_the_link_and_keeps_every_palette(self):
        kept = {p: p.read_text() for p in (self.repo / "themes/palettes").iterdir()}
        for name, color in (("one", "112233"), ("two", "445566")):
            done = self.run_switch(name)
            self.assertEqual(done.returncode, 0, done.stdout)
            self.assertEqual(os.readlink(self.current), f"palettes/{name}.toml")
            self.assertIn(color, self.ghostty())
            self.assertIn(f"* {name}", self.run_switch("--list").stdout)
        self.assertEqual(kept, {p: p.read_text() for p in (self.repo / "themes/palettes").iterdir()})

    def test_applies_nothing_when_chezmoi_uses_another_folder(self):
        self.stub("chezmoi", 'echo /somewhere/else')
        self.assertIn("Rendered only", self.run_switch("one").stdout)
        self.assertNotIn("apply", self.log.read_text())
        self.assertNotIn("pkill", self.log.read_text())

    def test_applies_only_the_rendered_themes(self):
        self.stub("chezmoi", f'case $1 in source-path) echo "{self.repo}";; target-path) shift; printf "%s\\n" "$@";; esac')
        done = self.run_switch("one")
        self.assertEqual(done.returncode, 0, done.stdout)
        applied = next(l for l in self.log.read_text().splitlines() if l.startswith("chezmoi apply")).split()[2:]
        self.assertIn(str(self.repo / "dot_config/ghostty/config"), applied)
        self.assertFalse([p for p in applied if p.endswith(("btop.conf", "PALETTE.md"))])
        self.assertIn("bat cache --build", self.log.read_text())

    def test_a_palette_that_does_not_render_changes_nothing(self):
        self.run_switch("one")
        before = self.ghostty()
        (self.repo / "themes/palettes/broken.toml").write_text('[dark]\nname = "x"\n[light]\nname = "y"\n')
        self.assertEqual(self.run_switch("broken").returncode, 1)
        self.assertEqual(os.readlink(self.current), "palettes/one.toml")
        self.assertEqual(self.ghostty(), before)

    def test_refuses_an_unknown_palette_and_one_that_would_be_lost(self):
        self.assertIn("there are:", self.run_switch("nope").stdout)
        self.current.unlink()
        self.current.write_text("mine")
        self.assertEqual(self.run_switch("one").returncode, 1)
        self.assertEqual(self.current.read_text(), "mine")

    def test_previews_every_palette(self):
        for line in self.run_switch("--list").stdout.splitlines():
            done = self.run_switch("--preview", line[2:])
            self.assertEqual(done.returncode, 0, done.stdout)
            self.assertIn("(light)", done.stdout)


if __name__ == "__main__":
    unittest.main()
