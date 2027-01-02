#!/usr/bin/env python3
"""Render every theme template against the palette.

    python3 themes/render.py           write the rendered themes
    python3 themes/render.py --check   fail if anything is stale or a template
                                       hard-codes a color
    python3 themes/render.py --list    name every rendered file
    python3 themes/render.py --clean PATH   git's filter; see "git" below
    python3 themes/render.py --clean-all    the same for many files, as git asks

Templates live in themes/templates/. A template is the tool's own config file
with each color replaced by an expression in double braces:

    {{purple}}                       a palette role
    {{mix(bg, green, 0.25)}}         blend two roles (0 = first, 1 = second)
    {{mix(bg, black, pick(0.33, 0.06))}}  pick(dark, light): a value per appearance
    {{comment|lower}}                filters: lower, bare (no '#'), rgb, hsl, ansi256
    {{name}}                         the palette's own name for the appearance
    {{appearance}} {{slug}} {{label}}   dark, palette-dark, Palette Dark

Two links say which palette this is: palette.toml, the committed one, and
current.toml, the one in use on this machine, which git ignores and which may be
missing. Rendered files, and the configs that load them, are named by slug or
label, so moving a link and rendering again is all it takes to change palettes.

A palette whose makers publish their own theme for a tool can use that instead
of our template: themes/official/<palette file's name>/ holds it, unchanged. A
private palette's is in a folder of that name beside the palette file.

Rendered files are committed as plain chezmoi `dot_*` files, so chezmoi still
copies everything verbatim. On disk they have the palette in use; the git filter
gives git the committed palette's version instead.
"""

from __future__ import annotations

import ast
import colorsys
import functools
import hashlib
import json
import os
import re
import subprocess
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
# Where a palette's official themes are, by the folder that holds the palette
OFFICIAL = {THEMES / "palettes": THEMES / "official"}
COMMITTED = THEMES / "palette.toml"
CURRENT = THEMES / "current.toml"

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


# `italic` says what is drawn in italic besides what always is: "css", CSS's
# selectors (the default), or "func", functions; `zed` is the theme's name in the
# palette's official Zed file, when it isn't `name`
TEXT_KEYS = ("name", "italic", "zed")

# What a color means in code and in Neovim's interface: ink_<meaning>. Each one
# defaults to another role; a palette whose own theme maps them differently sets
# them in its file, as a hex color or as the name of a role.
INK = {
    "ink_comment": "comment",
    "ink_punctuation": "fg",
    "ink_keyword": "pink",
    "ink_operator": "ink_keyword",
    "ink_special": "ink_keyword",  # escapes, regexes, ${}
    "ink_func": "green",
    "ink_func_builtin": "ink_func",
    "ink_macro": "ink_func",
    "ink_decorator": "ink_func",
    "ink_type": "cyan",
    "ink_type_builtin": "ink_type",
    "ink_module": "ink_type",
    "ink_import": "ink_type",  # a component, class or namespace in its import
    "ink_string": "yellow",
    "ink_constant": "purple",
    "ink_self": "ink_constant",  # self, this
    "ink_parameter": "orange",
    "ink_field": "fg",
    "ink_data_key": "cyan",  # keys in JSON and YAML
    "ink_tag": "ink_keyword",
    "ink_component": "ink_type",  # <Button>, as where it is imported
    "ink_tag_attribute": "ink_func",
    "ink_tag_delimiter": "ink_punctuation",
    # CSS, where VS Code's themes have a mapping of their own
    "ink_css_property": "cyan",
    "ink_css_variable": "fg",  # --gap, where it is set
    "ink_css_argument": "fg",  # --gap, in var()
    "ink_css_function": "ink_type",
    "ink_css_value": "ink_constant",  # flex, red, #abc
    "ink_css_operator": "ink_operator",  # the colon, >, and
    "ink_css_selector": "ink_tag_attribute",  # .card, #main, [open]
    "ink_css_selector_mark": "ink_css_selector",  # their . and #
    "ink_css_pseudo": "ink_css_selector",  # :hover
    "ink_css_pseudo_mark": "ink_css_operator",  # its colon
    "ink_markup": "orange",  # prose marked in a way that has no color below
    "ink_strong": "orange",
    "ink_emphasis": "fg",
    "ink_quote": "ink_markup",
    "ink_math": "ink_markup",
    "ink_code": "green",
    "ink_list": "cyan",
    "ink_link": "cyan",
    "ink_heading": "pink",  # table heads, and headings outside markdown
    "ink_heading1": "pink",
    "ink_heading2": "purple",
    "ink_heading3": "cyan",
    "ink_heading4": "green",
    "ink_heading5": "orange",
    "ink_heading6": "yellow",
    "ink_accent": "purple",  # the interface's own color
    "ink_directory": "cyan",
    "ink_match": "cyan",  # what a picker matched
    "ink_search": "yellow",
    "ink_search_current": "orange",
    "ink_info": "cyan",
    "ink_hint": "cyan",
    "ink_changed": "cyan",
    # Panels (Lazy, which-key, Trouble…) color themselves with Neovim's basic groups
    "ink_ui_function": "yellow",
    "ink_ui_keyword": "cyan",
    "ink_ui_name": "cyan",
    "ink_ui_number": "orange",
    "ink_ui_constant": "yellow",
    "ink_ui_statement": "purple",
    "ink_ui_operator": "purple",
    "ink_ui_special": "green",
    "ink_ui_title": "cyan",
    "ink_command": "yellow",  # the statusline in command and terminal mode
    "ink_terminal": "cyan",
}


# The terminal's colored slots, 1-6 and their bright twins 9-14, and the color that
# shimmers and light tints mix toward. A palette whose makers give the terminal its
# own colors sets them; the black and white slots (0, 7, 8, 15) are always in its file.
ANSI = {
    "ansi_red": "red",
    "ansi_green": "green",
    "ansi_yellow": "yellow",
    "ansi_blue": "purple",
    "ansi_magenta": "pink",
    "ansi_cyan": "cyan",
    "ansi_bright_red": "ansi_red",
    "ansi_bright_green": "ansi_green",
    "ansi_bright_yellow": "ansi_yellow",
    "ansi_bright_blue": "ansi_blue",
    "ansi_bright_magenta": "ansi_magenta",
    "ansi_bright_cyan": "ansi_cyan",
    "shine": "ansi_bright_white",  # not when bright white is dark, in a light table
}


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
        elif (m := re.fullmatch(r'([\w-]+)\s*=\s*"([^"]*)"\s*(?:#.*)?', line)) and current is not None:
            current[m.group(1)] = m.group(2)
        else:
            raise TemplateError(f"palette.toml:{lineno}: unsupported line {line!r}")
    return tables


def in_use() -> Path:
    return CURRENT if CURRENT.exists() else COMMITTED


def load_palette(path: Path) -> dict[str, dict[str, object]]:
    raw = parse_toml(path.read_text())
    palette = {}
    file = path.resolve()
    if set(raw) != {DARK, LIGHT}:
        raise TemplateError(f"palette.toml: expected [{DARK}] and [{LIGHT}], found {sorted(raw)}")
    for appearance, table in raw.items():
        scope: dict[str, object] = {
            "appearance": appearance,
            "slug": f"palette-{appearance}",
            "label": f"Palette {appearance.title()}",
            "italic": "css",
            "zed": table.get("name", ""),
            "official": OFFICIAL.get(file.parent, file.parent) / file.stem,
        }
        for key in table:
            if key.startswith("ink_") and key not in INK:
                raise TemplateError(f"{path.name}: unknown meaning {key!r}")
        table = {**INK, **ANSI, **table}
        for key, value in table.items():
            seen = {key}
            while key not in TEXT_KEYS and not value.startswith("#"):
                if value not in table or value in seen:
                    raise TemplateError(f"{path.name}: {key} names {value!r}, which is no color")
                seen.add(value)
                value = table[value]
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
class OfficialZed:
    """The palette's official Zed theme, or `ours` when it has none.

    A Zed theme file holds several themes; each appearance takes the one with the
    palette's `zed` name (or `name`) and gets our label, which Zed's settings select.
    Colors written without their # get it, because Zed can't read them otherwise.
    """

    ours: Joined

    def render(self, palette) -> dict[str, str]:
        path = palette[DARK]["official"] / "zed.json"
        if not path.exists():
            return self.ours.render(palette)
        text = re.sub(r'(:\s*")((?:[0-9A-Fa-f]{6}|[0-9A-Fa-f]{8})")', r"\1#\2", path.read_text())
        family = json.loads(text)
        found = {theme["name"]: theme for theme in family["themes"]}
        themes = []
        for appearance in self.ours.order:
            name, label = palette[appearance]["zed"], palette[appearance]["label"]
            if name not in found:
                raise TemplateError(f"{path.relative_to(REPO)} has no theme {name!r}; it has {', '.join(found)}")
            themes.append({**found[name], "name": label})
        family = {**family, "name": "Palette", "themes": themes}
        return {self.ours.output: json.dumps(family, indent=2, ensure_ascii=False) + "\n"}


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
        return {self.output: self.fill((REPO / self.output).read_text(), palette)}

    def fill(self, text: str, palette) -> str:
        pattern = re.compile(
            rf"(^{re.escape(self.begin)}\n).*?(^{re.escape(self.end)}$)", re.S | re.M
        )
        if not pattern.search(text):
            raise TemplateError(f"{self.output}: missing marker lines {self.begin!r} / {self.end!r}")
        items = join_items(self.item, palette, self.sep, self.order)
        return pattern.sub(lambda m: m.group(1) + items + m.group(2), text)


@dataclass
class ClaudeAuto:
    """A Claude Code theme that follows the terminal's appearance.

    A Claude theme holds one set of colors, so this one names terminal palette
    slots instead: the terminal swaps what they hold when the appearance changes.
    Each color of `template` becomes the slot that holds it in both appearances;
    ghostty's and kitty's templates must define the same slots. A color written as
    rgb(r,g,b) stays as it is: Claude's logo keeps its own color in any palette.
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
            if color.startswith("rgb("):
                overrides[token] = color
                continue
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
    OfficialZed(Joined("zed-theme.json", "zed.json", "dot_config/zed/themes/palette.json", sep=",\n")),
    Block("herdr.toml", "dot_config/herdr/config.toml", sep="\n"),
    Block("lazygit.yml", "dot_config/lazygit/config.yml",
          begin="  # BEGIN_RENDERED_THEME (themes/render.py, do not edit)", end="  # END_RENDERED_THEME"),
    Each("tmux.conf", both("dot_config/tmux/palette-{}.conf")),
    Joined("nvim-palette.lua", "nvim-palette-module.lua", "dot_config/nvim/lua/distky/palette.lua", sep="\n"),
    Each("claude.json", both("dot_claude/themes/palette-{}.json")),
    ClaudeAuto("claude.json", "Palette Auto", "dot_claude/themes/palette-auto.json"),
]


def render_all() -> dict[str, str]:
    palette = load_palette(in_use())
    files: dict[str, str] = {}
    for target in TARGETS:
        for path, text in target.render(palette).items():
            if path in files:
                raise TemplateError(f"{path} is rendered by two targets")
            files[path] = text
    return files


# --- git ------------------------------------------------------------------

FILTER = {
    "clean": "python3 themes/render.py --clean %f",
    "smudge": "cat",  # git wants both commands when the filter is required
    "required": "true",
}


def install_filter() -> None:
    """Let git see the rendered themes in the committed palette (.gitattributes).

    Git keeps filters in each clone's own config. A clone without it works too,
    as long as it uses the committed palette.
    """
    if not (REPO / ".git").exists():
        return
    for key, value in FILTER.items():
        subprocess.run(["git", "config", f"filter.palette.{key}", value], cwd=REPO, check=True)


@functools.lru_cache(maxsize=None)
def committed_palette() -> dict[str, dict[str, object]]:
    return load_palette(COMMITTED)


@functools.lru_cache(maxsize=None)
def committed_render(index: int) -> dict[str, str]:
    return TARGETS[index].render(committed_palette())


def clean(rel: str, text: str) -> str:
    """What git stores for a rendered file: `text` with the committed palette."""
    for index, target in enumerate(TARGETS):
        if isinstance(target, Block):
            if target.output == rel:
                return target.fill(text, committed_palette())
        elif rel in (files := committed_render(index)):
            return files[rel]
    raise TemplateError(f"{rel} is filtered in .gitattributes, but nothing renders it")


def clean_all() -> None:
    """Clean each file git sends, until it stops (gitattributes, "Long Running
    Filter Process"). Packets are a length in hex and data; length 0 ends a list."""
    source, sink = sys.stdin.buffer, sys.stdout.buffer

    def read() -> list[bytes]:
        packets = []
        while size := int(source.read(4) or b"0", 16):
            packets.append(source.read(size - 4))
        return packets

    def write(*packets: bytes) -> None:
        for packet in packets:
            sink.write(b"%04x" % (len(packet) + 4) + packet)
        sink.write(b"0000")
        sink.flush()

    read()
    write(b"git-filter-server\n", b"version=2\n")
    read()
    write(b"capability=clean\n")
    while request := read():
        rel = next(line[9:] for line in request if line.startswith(b"pathname=")).decode().rstrip("\n")
        text = b"".join(read()).decode()
        try:
            data = clean(rel, text).encode()
        except TemplateError as e:
            print(f"error: {e}", file=sys.stderr)
            write(b"status=error\n")
            continue
        write(b"status=success\n")
        write(*(data[i : i + 65516] for i in range(0, len(data), 65516)))
        write()  # the status stays as it was


def attribute_problems(files) -> list[str]:
    path = REPO / ".gitattributes"
    lines = path.read_text().splitlines() if path.exists() else []
    listed = {line.split()[0].lstrip("/") for line in lines if line.endswith(" filter=palette")}
    return [f".gitattributes: add the line '/{rel} filter=palette'" for rel in files if rel not in listed] + [
        f".gitattributes: {rel} isn't rendered; remove its line" for rel in sorted(listed - set(files))
    ]


def refresh_index(files) -> None:
    """Let git record the new timestamps and sizes, or every `git status` that
    can't save them (a shell prompt's) runs the filter on each file again.

    `git update-index --refresh` isn't enough: it takes a file whose size changed,
    as in another palette, for an edit. Adding a file stages nothing as long as
    git already holds what the filter makes of it, so only those are added.
    """
    if not (REPO / ".git").exists() or attribute_problems(files):
        return
    try:
        listed = subprocess.run(["git", "ls-files", "-s", "-z", "--", *files], cwd=REPO, stdout=subprocess.PIPE, text=True).stdout
        same = []
        for entry in filter(None, listed.split("\0")):
            info, rel = entry.split("\t", 1)
            _, blob, stage = info.split()
            data = clean(rel, (REPO / rel).read_text()).encode()
            if stage == "0" and blob == hashlib.sha1(b"blob %d\0" % len(data) + data).hexdigest():
                same.append(rel)
        if same:
            # The filter is named here because this clone may not have it installed.
            # One process for all files, because starting Python for each took most of a
            # switch. Not in FILTER: it would fail on commits from before --clean-all.
            one = {"process": "python3 themes/render.py --clean-all", "required": "true"}
            config = [arg for key, value in one.items() for arg in ("-c", f"filter.palette.{key}={value}")]
            # Fails when another git holds the index; the next render tries again.
            subprocess.run(["git", *config, "add", "--", *same], cwd=REPO, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except FileNotFoundError:  # no git
        pass


# --- main -----------------------------------------------------------------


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
    if argv[:1] == ["--clean"]:
        try:
            text = clean(argv[1], sys.stdin.buffer.read().decode())
        except TemplateError as e:
            print(f"error: {e}", file=sys.stderr)
            return 1
        try:
            sys.stdout.buffer.write(text.encode())
            sys.stdout.flush()
        except BrokenPipeError:
            # git was stopped, as a prompt does when `git status` takes too long.
            # Python flushes again on exit, so give it somewhere to write.
            os.dup2(os.open(os.devnull, os.O_WRONLY), sys.stdout.fileno())
            return 1
        return 0
    if argv == ["--clean-all"]:
        clean_all()
        return 0
    check = "--check" in argv
    try:
        files = render_all()
    except TemplateError as e:
        print(f"error: {e}", file=sys.stderr)
        return 1

    if "--list" in argv:
        print("\n".join(files))
        return 0

    problems = literal_colors() + attribute_problems(files)
    changed = []
    for rel, text in files.items():
        path = REPO / rel
        if path.exists() and path.read_text() == text:
            if not check:
                # The committed palette's version may have changed even so; a new
                # timestamp makes git look again.
                path.touch()
            continue
        changed.append(rel)
        if not check:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text)
    if not check:
        refresh_index(files)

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
