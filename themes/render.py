#!/usr/bin/env python3
"""Render every theme template against the palette.

    python3 themes/render.py           write the rendered themes
    python3 themes/render.py --check   fail if anything is stale or a template
                                       hard-codes a color

Templates live in themes/templates/. A template is the tool's own config file
with each color replaced by an expression in double braces:

    {{purple}}                       a palette role
    {{mix(bg, green, 0.25)}}         blend two roles (0 = first, 1 = second)
    {{mix(bg, black, pick(0.33, 0.06))}}  pick(dark, light): a value per appearance
    {{comment|lower}}                filters: lower, bare (no '#'), rgb, hsl, ansi256
    {{name}}                         the palette's own name for the appearance
    {{appearance}} {{slug}} {{label}}   dark, palette-dark, Palette Dark

Only palette.toml knows which palette this is. Rendered files, and the configs
that load them, are named by slug or label, so replacing palette.toml and
rendering again is all it takes to change palettes.

Rendered files are committed as plain chezmoi `dot_*` files, so chezmoi still
copies everything verbatim.
"""

from __future__ import annotations

import ast
import colorsys
import json
import re
import sys
from dataclasses import dataclass
from pathlib import Path

try:
    import tomllib
except ModuleNotFoundError:  # Python < 3.11 (stock macOS python3 is 3.9)
    tomllib = None

THEMES = Path(__file__).resolve().parent
REPO = THEMES.parent
TEMPLATES = THEMES / "templates"

DARK, LIGHT = "dark", "light"


# --- palette --------------------------------------------------------------


@dataclass(frozen=True)
class Color:
    r: int
    g: int
    b: int

    @classmethod
    def parse(cls, text: str) -> "Color":
        h = text.lstrip("#")
        return cls(int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16))

    def __str__(self) -> str:
        return f"#{self.r:02X}{self.g:02X}{self.b:02X}"


def mix(a: Color, b: Color, t: float) -> Color:
    def ch(x: int, y: int) -> int:
        return int(round(x + (y - x) * t))

    return Color(ch(a.r, b.r), ch(a.g, b.g), ch(a.b, b.b))


TEXT_KEYS = ("name",)


def parse_toml(text: str) -> dict[str, dict[str, str]]:
    """The subset palette.toml uses: [tables] of `key = "string"` lines."""
    if tomllib:
        return tomllib.loads(text)
    tables: dict[str, dict[str, str]] = {}
    current = None
    for lineno, line in enumerate(text.splitlines(), 1):
        line = line.split("#", 1)[0].strip() if not re.search(r'"#', line) else line.strip()
        if not line or line.startswith("#"):
            continue
        if m := re.fullmatch(r"\[([\w-]+)\]", line):
            current = tables.setdefault(m.group(1), {})
        elif (m := re.fullmatch(r'([\w-]+)\s*=\s*"([^"]*)"', line)) and current is not None:
            current[m.group(1)] = m.group(2)
        else:
            raise TemplateError(f"palette.toml:{lineno}: unsupported line {line!r}")
    return tables


def load_palette() -> dict[str, dict[str, object]]:
    raw = parse_toml((THEMES / "palette.toml").read_text())
    palette = {}
    if set(raw) != {DARK, LIGHT}:
        raise TemplateError(f"palette.toml: expected [{DARK}] and [{LIGHT}], found {sorted(raw)}")
    for appearance, table in raw.items():
        scope: dict[str, object] = {
            "appearance": appearance,
            "slug": f"palette-{appearance}",
            "label": f"Palette {appearance.title()}",
        }
        for key, value in table.items():
            scope[key] = value if key in TEXT_KEYS else Color.parse(value)
        palette[appearance] = scope
    return palette


# --- filters --------------------------------------------------------------


def _ansi256(c: Color) -> int:
    levels = [0, 95, 135, 175, 215, 255]

    def nearest(v: int) -> int:
        return min(range(6), key=lambda i: abs(levels[i] - v))

    cube = Color(*(levels[nearest(v)] for v in (c.r, c.g, c.b)))
    cube_i = 16 + 36 * nearest(c.r) + 6 * nearest(c.g) + nearest(c.b)
    grey_i = min(range(24), key=lambda i: abs(8 + 10 * i - (c.r + c.g + c.b) / 3))
    grey = Color(*(8 + 10 * grey_i,) * 3)

    def dist(x: Color) -> int:
        return (x.r - c.r) ** 2 + (x.g - c.g) ** 2 + (x.b - c.b) ** 2

    return cube_i if dist(cube) <= dist(grey) else 232 + grey_i


def _hsl(c: Color) -> str:
    h, l, s = colorsys.rgb_to_hls(c.r / 255, c.g / 255, c.b / 255)
    return f"{round(h * 360)}° {round(s * 100)}% {round(l * 100)}%"


FILTERS = {
    "lower": lambda v: str(v).lower(),
    "upper": lambda v: str(v).upper(),
    "bare": lambda v: str(v).lstrip("#"),
    "rgb": lambda c: f"{c.r}, {c.g}, {c.b}",
    "hsl": _hsl,
    "ansi256": _ansi256,
}


# --- templates ------------------------------------------------------------

EXPR = re.compile(r"\{\{\s*(.+?)\s*\}\}")
# A literal color in a template: #RRGGBB, or a bare 6-hex token mixing digits
# and letters (ghostty writes colors without the #). Either may end in alpha.
LITERAL = re.compile(
    r"#[0-9A-Fa-f]{6}(?:[0-9A-Fa-f]{2})?\b|(?<![\w#{.])(?=[0-9A-Fa-f]*\d)(?=[0-9A-Fa-f]*[A-Fa-f])[0-9A-Fa-f]{6}(?:[0-9A-Fa-f]{2})?(?![\w])"
)
FUNCTIONS = ("mix", "pick")
ALLOWED_NODES = (ast.Expression, ast.Name, ast.Call, ast.Constant, ast.Load)


class TemplateError(Exception):
    pass


def evaluate(expr: str, scope: dict[str, object], where: str):
    body, *filters = [part.strip() for part in expr.split("|")]
    try:
        tree = ast.parse(body, mode="eval")
    except SyntaxError as e:
        raise TemplateError(f"{where}: cannot parse {{{{{expr}}}}}: {e.msg}")
    for node in ast.walk(tree):
        if not isinstance(node, ALLOWED_NODES):
            raise TemplateError(f"{where}: {{{{{expr}}}}} uses unsupported syntax")
        if isinstance(node, ast.Name) and node.id not in scope and node.id not in FUNCTIONS:
            raise TemplateError(f"{where}: unknown role {node.id!r} in {{{{{expr}}}}}")
    functions = {
        "mix": mix,
        "pick": lambda dark, light: dark if scope.get("appearance") == "dark" else light,
    }
    value = eval(compile(tree, where, "eval"), {"__builtins__": {}, **functions}, scope)
    for name in filters:
        if name not in FILTERS:
            raise TemplateError(f"{where}: unknown filter {name!r}")
        value = FILTERS[name](value)
    return str(value)


def render_template(name: str, scope: dict[str, object]) -> str:
    text = (TEMPLATES / name).read_text()
    out = []
    for lineno, line in enumerate(text.splitlines(keepends=True), 1):
        where = f"templates/{name}:{lineno}"
        out.append(EXPR.sub(lambda m: evaluate(m.group(1), scope, where), line))
    return "".join(out)


# --- targets --------------------------------------------------------------


@dataclass
class Each:
    """One rendered file (or several copies) per appearance."""

    template: str
    outputs: dict[str, list[str]]

    def render(self, palette) -> dict[str, str]:
        files = {}
        for slug, paths in self.outputs.items():
            text = render_template(self.template, palette[slug])
            for path in paths:
                files[path] = text
        return files


@dataclass
class Joined:
    """Every appearance rendered from `item`, joined into one file.

    `wrapper` is a template whose `{{items}}` receives the joined items.
    """

    item: str
    wrapper: str
    output: str
    sep: str = ""
    order: tuple[str, ...] = (DARK, LIGHT)

    def render(self, palette) -> dict[str, str]:
        items = join_items(self.item, palette, self.sep, self.order)
        return {self.output: render_template(self.wrapper, {"items": items})}


@dataclass
class Block:
    """Every appearance rendered from `item`, replacing only the lines between
    two marker lines in an otherwise hand-edited file."""

    item: str
    output: str
    sep: str = ""
    order: tuple[str, ...] = (DARK, LIGHT)
    begin: str = "# BEGIN_RENDERED_THEME (themes/render.py, do not edit)"
    end: str = "# END_RENDERED_THEME"

    def render(self, palette) -> dict[str, str]:
        text = (REPO / self.output).read_text()
        pattern = re.compile(
            rf"(^{re.escape(self.begin)}\n).*?(^{re.escape(self.end)}$)", re.S | re.M
        )
        if not pattern.search(text):
            raise TemplateError(f"{self.output}: missing marker lines {self.begin!r} / {self.end!r}")
        items = join_items(self.item, palette, self.sep, self.order)
        return {self.output: pattern.sub(lambda m: m.group(1) + items + m.group(2), text)}


@dataclass
class ClaudeAuto:
    """A Claude Code theme that follows the terminal's appearance.

    A Claude theme holds one set of colors, so this one names terminal palette
    slots instead: the terminal swaps what they hold when the appearance changes.
    Each color of `template` becomes the slot that holds it in both appearances;
    ghostty's and kitty's templates must define the same slots.
    """

    template: str
    name: str
    output: str

    def render(self, palette) -> dict[str, str]:
        slots = terminal_slots("ghostty.theme", r"^palette = (\d+)=(#\w{6})$", palette)
        if slots != terminal_slots("kitty.conf", r"^color(\d+)\s+(#\w{6})$", palette):
            raise TemplateError("templates/ghostty.theme and templates/kitty.conf define different palette slots")
        dark, light = (json.loads(render_template(self.template, palette[slug])) for slug in (DARK, LIGHT))
        overrides = {}
        for token, color in dark["overrides"].items():
            pair = (color.lower(), light["overrides"][token].lower())
            if pair not in slots:
                raise TemplateError(
                    f"templates/{self.template}: no palette slot holds {token} ({pair[0]} / {pair[1]}); "
                    "add one to templates/ghostty.theme and templates/kitty.conf"
                )
            overrides[token] = f"ansi256({slots[pair]})"
        theme = {"name": self.name, "base": dark["base"], "overrides": overrides}
        return {self.output: json.dumps(theme, indent=2) + "\n"}


def terminal_slots(template: str, pattern: str, palette) -> dict[tuple[str, str], int]:
    """(dark color, light color) -> the lowest palette slot that holds both."""
    dark, light = (
        {int(n): color.lower() for n, color in re.findall(pattern, render_template(template, palette[slug]), re.M)}
        for slug in (DARK, LIGHT)
    )
    return {(dark[n], light[n]): n for n in sorted(dark, reverse=True)}


def join_items(item: str, palette, sep: str, order) -> str:
    return sep.join(render_template(item, palette[slug]) for slug in order)


def both(path: str) -> dict[str, list[str]]:
    """One file per appearance; `{}` in the path becomes dark or light."""
    return {appearance: [path.format(appearance)] for appearance in (DARK, LIGHT)}


TARGETS = [
    Joined("palette.md", "palette-doc.md", "PALETTE.md", sep="\n"),
    Each("ghostty.theme", both("dot_config/ghostty/themes/palette-{}")),
    # The macOS app icon doesn't follow the appearance, so it takes the dark one.
    Block("ghostty-icon.conf", "dot_config/ghostty/config", order=(DARK,)),
    # kitty switches on its own through the *-theme.auto.conf files;
    # palette-dark.conf stays as the include fallback for older kitty.
    Each("kitty.conf", {
        DARK: ["dot_config/kitty/palette-dark.conf", "dot_config/kitty/dark-theme.auto.conf"],
        LIGHT: ["dot_config/kitty/light-theme.auto.conf"],
    }),
    Each("colors.palette", both("dot_config/palette/palette-{}.palette")),
    Each("bat.tmTheme", both("dot_config/bat/themes/palette-{}.tmTheme")),
    Each("btop.theme", both("dot_config/btop/themes/palette-{}.theme")),
    Each("yazi-flavor.toml", both("dot_config/yazi/flavors/palette-{}.yazi/flavor.toml")),
    Each("zellij.kdl", both("dot_config/zellij/themes/palette-{}.kdl")),
    Joined("zed-theme.json", "zed.json", "dot_config/zed/themes/palette.json", sep=",\n"),
    Block("herdr.toml", "dot_config/herdr/config.toml", sep="\n"),
    Block("lazygit.yml", "dot_config/lazygit/config.yml",
          begin="  # BEGIN_RENDERED_THEME (themes/render.py, do not edit)", end="  # END_RENDERED_THEME"),
    Each("tmux.conf", both("dot_config/tmux/palette-{}.conf")),
    Joined("nvim-palette.lua", "nvim-palette-module.lua", "dot_config/nvim/lua/distky/palette.lua", sep="\n"),
    Each("claude.json", both("dot_claude/themes/palette-{}.json")),
    ClaudeAuto("claude.json", "Palette Auto", "dot_claude/themes/palette-auto.json"),
]


# --- main -----------------------------------------------------------------


def render_all() -> dict[str, str]:
    palette = load_palette()
    files: dict[str, str] = {}
    for target in TARGETS:
        for path, text in target.render(palette).items():
            if path in files:
                raise TemplateError(f"{path} is rendered by two targets")
            files[path] = text
    return files


def literal_colors() -> list[str]:
    problems = []
    for path in sorted(TEMPLATES.rglob("*")):
        if not path.is_file():
            continue
        for lineno, line in enumerate(path.read_text().splitlines(), 1):
            stripped = EXPR.sub("", line)
            for m in LITERAL.finditer(stripped):
                rel = path.relative_to(THEMES)
                problems.append(f"{rel}:{lineno}: literal color {m.group(0)}; use a palette role")
    return problems


def main(argv: list[str]) -> int:
    check = "--check" in argv
    try:
        files = render_all()
    except TemplateError as e:
        print(f"error: {e}", file=sys.stderr)
        return 1

    problems = literal_colors()
    changed = []
    for rel, text in files.items():
        path = REPO / rel
        if path.exists() and path.read_text() == text:
            continue
        changed.append(rel)
        if not check:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text)

    for p in problems:
        print(f"error: {p}", file=sys.stderr)
    if check:
        for rel in changed:
            print(f"error: {rel} is stale; run python3 themes/render.py", file=sys.stderr)
        if changed or problems:
            return 1
        print(f"ok: {len(files)} rendered themes are current")
        return 0
    for rel in changed:
        print(f"rendered {rel}")
    if not changed:
        print("nothing to render; all themes are current")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
