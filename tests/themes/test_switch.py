"""python3 tests/themes/test_switch.py: switches palettes in a copy of the repo; never touches $HOME."""

import json
import os
import re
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
        shutil.copytree(REPO, self.repo, symlinks=True, ignore=shutil.ignore_patterns(".git", ".scratch", "nvim-data", "current.toml"))
        self.current = self.repo / "themes/current.toml"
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

    def test_zed_uses_the_official_theme_of_a_palette_that_has_one(self):
        def zed():
            return json.loads((self.repo / "dot_config/zed/themes/palette.json").read_text())["themes"]

        official = json.loads((self.repo / "themes/official/catppuccin/zed.json").read_text())["themes"]
        styles = {theme["name"]: theme["style"] for theme in official}
        done = self.run_switch("catppuccin")
        self.assertEqual(done.returncode, 0, done.stdout)
        self.assertEqual([(t["name"], t["appearance"]) for t in zed()], [("Palette Dark", "dark"), ("Palette Light", "light")])
        self.assertEqual([t["style"] for t in zed()], [styles["Catppuccin Mocha"], styles["Catppuccin Latte"]])
        self.assertEqual(self.run_switch("one").returncode, 0)
        self.assertEqual(zed()[0]["name"], "Palette Dark")
        self.assertIn("112233", str(zed()).lower())

    def test_the_terminal_can_have_other_colors_than_the_accents(self):
        text = (self.repo / "themes/palettes/one.toml").read_text()
        extra = 'ansi_blue = "#1357A9"\nansi_bright_blue = "#2468B1"\nansi_bright_black = "#97531F"\nshine = "bg"\n'
        text = re.sub(r"^ansi_bright_black = .*\n", "", text, flags=re.M)
        (self.repo / "themes/palettes/other.toml").write_text(re.sub(r"^(name = .*\n)", r"\1" + extra, text, flags=re.M))
        done = self.run_switch("other")
        self.assertEqual(done.returncode, 0, done.stdout)
        slots = dict(re.findall(r"^PALETTE = (\d+)=(#\w+)$", self.ghostty(), re.M))
        self.assertEqual([slots["4"], slots["12"], slots["8"]], ["#1357A9", "#2468B1", "#97531F"])
        # Claude's theme finds the accent in another slot.
        claude = json.loads((self.repo / "dot_claude/themes/palette-auto.json").read_text())["overrides"]
        dark = json.loads((self.repo / "dot_claude/themes/palette-dark.json").read_text())["overrides"]
        for token, color in dark.items():
            if color.startswith("#"):
                self.assertEqual(slots[re.fullmatch(r"ansi256\((\d+)\)", claude[token]).group(1)].lower(), color)

    def test_the_shell_command_works_in_any_folder(self):
        self.stub("chezmoi", f'case $1 in source-path) echo "{self.repo}";; target-path) shift; printf "%s\\n" "$@";; esac')
        env = {**os.environ, "PATH": f"{self.bin}:/usr/bin:/bin", "HOME": str(self.repo.parent), "BLING_SOURCED": "0"}
        for shell in filter(shutil.which, ("bash", "zsh")):
            for name in ("one", "two"):
                done = subprocess.run([shell, "-c", '. "$1"; palette "$2"', shell, str(self.repo / "bling.sh"), name],
                                      cwd="/", env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
                self.assertEqual(done.returncode, 0, done.stdout)
                self.assertEqual(os.readlink(self.current), f"palettes/{name}.toml")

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

    def git(self, *args):
        return subprocess.check_output(["git", "-c", "user.name=t", "-c", "user.email=t@example.invalid", *args],
                                       cwd=self.repo, text=True)

    def commit_all(self):
        # The copy came with the palette in use here; a commit holds the committed one.
        subprocess.run([sys.executable, "themes/render.py"], cwd=self.repo, check=True, stdout=subprocess.DEVNULL)
        self.git("init", "-q")
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "start")

    def test_git_does_not_see_a_switch(self):
        self.commit_all()
        committed = self.ghostty()
        for name in ("one", "two"):
            self.assertEqual(self.run_switch(name).returncode, 0)
            self.assertNotEqual(self.ghostty(), committed)
            self.assertEqual(self.git("status", "--porcelain"), "")
        archived = self.git("archive", "HEAD", "dot_config/ghostty/themes/palette-dark")
        self.assertIn(committed.splitlines()[-1], archived.upper())

    def test_git_need_not_filter_again_after_a_render(self):
        self.commit_all()
        self.assertEqual(self.run_switch("one").returncode, 0)
        self.assertEqual(self.git("diff-files", "--name-only"), "")
        subprocess.run([sys.executable, "themes/render.py"], cwd=self.repo, check=True, stdout=subprocess.DEVNULL)
        self.assertEqual(self.git("diff-files", "--name-only"), "")

    def test_a_render_starts_one_filter_for_all_files(self):
        self.commit_all()
        trace = self.repo.parent / "trace"
        env = {**os.environ, "GIT_TRACE": str(trace)}
        subprocess.run([sys.executable, "themes/render.py"], cwd=self.repo, env=env, check=True, stdout=subprocess.DEVNULL)
        started = [l for l in trace.read_text().splitlines() if "run_command:" in l and "render.py" in l]
        self.assertEqual(len(started), 1, started)
        self.assertIn("--clean-all", started[0])

    def test_a_render_stages_no_edits(self):
        self.commit_all()
        config = self.repo / "dot_config/herdr/config.toml"
        config.write_text(config.read_text() + "# mine\n")
        self.assertEqual(self.run_switch("one").returncode, 0)
        self.assertEqual(self.git("diff", "--cached", "--name-only"), "")
        self.assertEqual(self.git("diff-files", "--name-only").split(), ["dot_config/herdr/config.toml"])

    def test_the_filter_is_quiet_when_git_goes_away(self):
        reader, writer = os.pipe()
        os.close(reader)
        rel = "dot_config/ghostty/themes/palette-dark"
        with os.fdopen(writer, "w") as gone:
            done = subprocess.run([sys.executable, "themes/render.py", "--clean", rel], cwd=self.repo, stdout=gone,
                                  input=(self.repo / rel).read_text(), stderr=subprocess.PIPE, text=True)
        self.assertEqual((done.returncode, done.stderr), (1, ""))

    def test_git_still_sees_edits_around_a_rendered_block(self):
        self.commit_all()
        self.run_switch("one")
        config = self.repo / "dot_config/herdr/config.toml"
        config.write_text(config.read_text() + "# mine\n")
        changed = [l for l in self.git("diff", "-U0").splitlines() if l[0] in "+-" and l[:3] not in ("+++", "---")]
        self.assertEqual(changed, ["+# mine"])

    def test_git_sees_a_change_of_the_committed_palette_while_another_is_in_use(self):
        self.commit_all()
        self.run_switch("one")
        self.git("status")
        (self.repo / "themes/palette.toml").unlink()
        (self.repo / "themes/palette.toml").symlink_to("palettes/two.toml")
        subprocess.run([sys.executable, "themes/render.py"], cwd=self.repo, check=True, stdout=subprocess.DEVNULL)
        self.assertIn("112233", self.ghostty())
        self.assertIn("445566", self.git("diff", "dot_config/ghostty/themes/palette-dark").upper())

    def test_a_palette_that_does_not_render_changes_nothing(self):
        self.run_switch("one")
        before = self.ghostty()
        (self.repo / "themes/palettes/broken.toml").write_text('[dark]\nname = "x"\n[light]\nname = "y"\n')
        self.assertEqual(self.run_switch("broken").returncode, 1)
        self.assertEqual(os.readlink(self.current), "palettes/one.toml")
        self.assertEqual(self.ghostty(), before)

    def test_refuses_an_unknown_palette_and_one_that_would_be_lost(self):
        self.assertIn("there are:", self.run_switch("nope").stdout)
        self.current.unlink(missing_ok=True)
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
