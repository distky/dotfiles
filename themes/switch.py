#!/usr/bin/env python3
"""Switch every tool to another palette.

    python3 themes/switch.py          pick one, with a preview (needs fzf)
    python3 themes/switch.py NAME     switch to it directly
    python3 themes/switch.py --list   name them; * is the one in use

A palette is one file in themes/palettes/, and themes/current.toml is a link to
the one in use on this machine. Switching moves that link, renders the themes,
applies only those files with chezmoi and reloads the running tools that can be
told to. Git ignores the link and, through a filter, sees the rendered themes in
the committed palette (themes/palette.toml), so a switch changes nothing there.
"""

from __future__ import annotations

import os
import shutil
import subprocess
import sys
from pathlib import Path

sys.dont_write_bytecode = True
import render  # noqa: E402

REPO = render.REPO
CURRENT = render.CURRENT
# public/ exists only in the private repo.
FOLDERS = (render.THEMES / "palettes", REPO / "public" / "paid")
ACCENTS = ("red", "orange", "yellow", "green", "cyan", "purple", "pink", "comment")


class SwitchError(Exception):
    pass


def palettes() -> dict[str, Path]:
    return {path.stem: path for folder in FOLDERS for path in sorted(folder.glob("*.toml"))}


def in_use() -> str | None:
    used = render.in_use()
    if not used.exists():
        return None
    return next((name for name, path in palettes().items() if path.samefile(used)), None)


# --- picker ---------------------------------------------------------------


def contrast(a: render.Color, b: render.Color) -> float:
    def luminance(c: render.Color) -> float:
        r, g, b = (v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in (c.r / 255, c.g / 255, c.b / 255))
        return 0.2126 * r + 0.7152 * g + 0.0722 * b

    low, high = sorted((luminance(a), luminance(b)))
    return (high + 0.05) / (low + 0.05)


def preview(path: Path) -> str:
    out = []
    for appearance, table in render.parse_toml(path.read_text()).items():
        color = {k: render.Color.parse(v) for k, v in table.items() if k not in render.TEXT_KEYS}
        bg = color["bg"]

        def row(role: str, text: str) -> str:
            c = color[role]
            return f"\x1b[48;2;{bg.r};{bg.g};{bg.b}m\x1b[38;2;{c.r};{c.g};{c.b}m  {text:<30}\x1b[0m"

        out += [f"{table['name']} ({appearance})", row("fg", "The quick brown fox")]
        out += [row(role, f"██ {role:<10} {contrast(color[role], bg):>4.1f}:1") for role in ACCENTS]
        out.append("")
    return "\n".join(out + ["Text is easy to read from 4.5:1."])


def pick() -> str | None:
    if not shutil.which("fzf"):
        raise SwitchError(f"the picker needs fzf; or name one: {', '.join(palettes())}")
    used = in_use()
    lines = "\n".join(f"{name}\t{'*' if name == used else ' '} {name}" for name in palettes())
    done = subprocess.run(
        ["fzf", "--delimiter=\t", "--with-nth=2", "--reverse", "--prompt=palette> ", "--header=enter: switch, esc: leave it",
         "--preview-window=right,60%", f"--preview='{sys.executable}' '{Path(__file__).resolve()}' --preview {{1}}"],
        input=lines, stdout=subprocess.PIPE, text=True,
    )
    if done.returncode in (1, 130):  # nothing matched, or left with esc
        return None
    if done.returncode:
        raise SwitchError("fzf failed")
    return done.stdout.split("\t")[0]


# --- switch ---------------------------------------------------------------


def link(path: Path) -> None:
    new = CURRENT.with_name("current.toml.new")
    new.unlink(missing_ok=True)
    new.symlink_to(os.path.relpath(path, CURRENT.parent))
    new.replace(CURRENT)


def switch(name: str) -> None:
    found = palettes()
    if name not in found:
        raise SwitchError(f"no palette {name!r}; there are: {', '.join(found)}")
    if CURRENT.exists() and not CURRENT.is_symlink():
        raise SwitchError("themes/current.toml is a file, not a link; move it to themes/palettes/ first so it isn't lost")
    before = CURRENT.resolve() if CURRENT.exists() else None
    link(found[name])
    render.install_filter()
    if render.main([]):
        if before:
            link(before)
        else:
            CURRENT.unlink()
        raise SwitchError(f"{name} doesn't render, so nothing was switched")


def quiet(*args: str) -> bool:
    """Run a command that may be missing or have nothing to do."""
    if not shutil.which(args[0]):
        return False
    return subprocess.run(args, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0


def is_chezmoi_source() -> bool:
    if not shutil.which("chezmoi"):
        return False
    done = subprocess.run(["chezmoi", "source-path"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
    return done.returncode == 0 and Path(done.stdout.strip()).resolve() == REPO


def apply() -> None:
    """Write the rendered themes, and nothing else, to the home folder."""
    sources = [str(REPO / rel) for rel in render.render_all() if rel.startswith("dot_")]
    targets = subprocess.run(["chezmoi", "target-path", *sources], stdout=subprocess.PIPE, text=True, check=True)
    # chezmoi itself asks before it overwrites a file that was changed there.
    if subprocess.run(["chezmoi", "apply", *targets.stdout.splitlines()]).returncode:
        raise SwitchError("chezmoi didn't apply every theme; see `chezmoi status`")


def reload() -> None:
    quiet("bat", "cache", "--build")
    quiet("pkill", "-USR1", "-x", "kitty")
    quiet("herdr", "server", "reload-config")
    if quiet("tmux", "list-sessions"):
        theme = subprocess.run(["tmux", "show", "-gqv", "@palette_theme"], stdout=subprocess.PIPE, text=True).stdout.strip()
        # apply-theme.sh does nothing when the theme's name stays the same.
        quiet("tmux", "set", "-gu", "@palette_theme")
        quiet("sh", str(Path.home() / ".config/tmux/apply-theme.sh"), theme or "palette-dark")


def main(argv: list[str]) -> int:
    try:
        if argv[:1] == ["--preview"]:
            print(preview(palettes()[argv[1]]))
            return 0
        if argv == ["--list"]:
            used = in_use()
            for name in palettes():
                print("*" if name == used else " ", name)
            return 0
        if len(argv) > 1 or argv and argv[0].startswith("-"):
            print(__doc__, file=sys.stderr)
            return 2
        name = argv[0] if argv else pick()
        if name is None:
            return 0
        switch(name)
        if not is_chezmoi_source():
            print("Rendered only: chezmoi doesn't use this folder, so nothing was applied.")
            return 0
        apply()
        reload()
    except SwitchError as e:
        print(f"error: {e}", file=sys.stderr)
        return 1
    print(f"Switched to {name}. Reload Ghostty's config, and restart Neovim and anything else that still has the old colors.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
