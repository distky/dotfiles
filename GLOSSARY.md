# Dotfiles

Personal machine configuration managed by chezmoi. The richest context is the Neovim editor setup, used mainly for Svelte web development, with Lua and Python secondary.

## Neovim language tooling

**LSP layer**:
The part of the Neovim config that decides which language servers run, how they are configured, and what happens when one attaches to a buffer.
_Avoid_: LSP setup, lspconfig (that is one plugin, not the layer)

**Native client**:
Neovim's built-in LSP client (`vim.lsp`), the only client that talks to language servers in this config.
_Avoid_: coc, LSP plugin

**Language server**:
An external process speaking the Language Server Protocol for one or more filetypes (e.g. svelte, ts_ls, lua_ls).
_Avoid_: LSP (ambiguous with the protocol), server (alone)

**Consumer**:
Anything that reads from the native client without owning it: pickers, diagnostics lists, completion sources, keymaps, formatters' fallback.
_Avoid_: integration, client (reserved for the native client)

**Formatting owner**:
The single module allowed to rewrite a buffer's text for formatting; language servers format only when it falls back to them.
_Avoid_: formatter (that is one tool the owner runs)

**Debugging owner**:
The single module that runs debug sessions and holds their keymaps and panel. It knows no language; it offers what the language packs' debuggers declare.
_Avoid_: DAP setup

**Debugger**:
A language pack's entry saying how one filetype is debugged: how to reach its debug adapters, what can be launched, and which language server a session depends on.
_Avoid_: debug config (that is one launchable entry)

**Focused program**:
The one debugged program that the debug keys act on and the panel and status line show, when several run at once. Another program pausing does not take the focus away while the focused one is paused.
_Avoid_: current session (one program can have several sessions)

**Language pack**:
One file under `lua/distky/languages/` declaring everything a language stack needs: its language servers and their overrides, where each is installed from (Mason, the system for toolchain-managed servers like rust-analyzer, or the Java container image), its formatters, its debuggers, its treesitter parsers and what runs its scratch buffers. The LSP layer, mason, the formatting owner, the debugging owner and treesitter all read the merged packs; none of them lists languages itself.
_Avoid_: language config, language spec (spec means a lazy.nvim plugin spec)

**Project toolchain**:
The linters and the single formatter a JS/TS project declares, read from its package.json scripts, then dependencies (or package-level config such as a `[fmt]` section in bunfig.toml), then config files; oxlint + oxfmt when it declares nothing. Resolved by the web language pack, per nearest project root. oxfmt formats Svelte natively from 0.84; a formatter that can't handle a filetype falls back to prettier for it.
_Avoid_: tooling, stack, preset

**Tool profile**:
One linter's or formatter's entry in the project toolchain: the command words that run it in a script (`bun fmt`), the package names that declare it, the config that declares it, the filetypes it can't format, and the binary it needs when it is a system tool. Adding a tool to the project toolchain means adding one tool profile.
_Avoid_: tool config, tool spec

**Trusted project**:
A web project whose own code may run on the host: its `node_modules` tools, config files and plugins. The user decides once per git repository. An untrusted one gets only the installed Svelte and TypeScript servers, with project code off.
_Avoid_: safe project, allowed project (allowed is about a workspace's container)

## Neovim sessions

**Live session**:
A running Neovim that you chose to keep, so you can leave it and come back to find everything as it was, unsaved edits and terminals included. One per folder, and named after it. Quitting ends it; leaving doesn't.
_Avoid_: session (alone), server (that is a language server here), workspace (that is a Java container's)

**Saved session**:
A file recording which files and windows were open in a folder, from which Neovim can open them again. It holds no unsaved edits and nothing that was running.
_Avoid_: session (alone), workspace session

## Java containers

**Workspace**:
One or more project folders that share a Java container. The user names it, with a marker or from Neovim; the container sees those folders and nothing else on the host.
_Avoid_: project (one workspace can hold several), devcontainer

**Marker**:
An empty `.nvim-container` file at the top of a folder, saying "this is a workspace". It never carries settings, so a cloned repo can't ask for anything.
_Avoid_: container config

**Java container**:
The hardened container that runs everything needing a JDK for one workspace, while Neovim stays on the host.
_Avoid_: devcontainer (that is the VS Code format, which this doesn't use), sandbox

**Lease**:
One running Neovim's claim on a Java container. The container stops when the last lease is given up.
_Avoid_: lock, session

**Runtime adapter**:
The one file that knows a container program's command line. Podman's is the only one so far.
_Avoid_: backend, driver

## Notes

**Vault**:
The one directory of markdown notes (`$NOTES_DIR`, default `~/notes`). markdown-oxide attaches only to markdown inside it; `lua/distky/notes/init.lua` is the single place that knows where it is.
_Avoid_: notebook, wiki, notes folder

**Daily note**:
The vault's note for one date, `daily/<YYYY-MM-DD>.md`, created on first open from its template: frontmatter, links to the Journal and the neighbouring days, then free space to write in. It has no fixed sections: Schedule, Tasks and Ideas each appear, in that order, with their first entry. The Journal lists only days up to today; planned days ahead show up in the agenda. Its folder and name format are mirrored in `dot_config/moxide/settings.toml`, which the server reads.
_Avoid_: journal, diary

**Frontmatter**:
The YAML block at the top of a note, between `---` lines, holding its `title`, `date` and `tags`. New notes have no `# Title` heading; notes from before it existed are left as they are. `lua/distky/notes/format.lua` is the single place that knows what a new note contains, and an empty note gets that when it opens.
_Avoid_: header, metadata, properties

**Tag**:
A word that groups notes: in the frontmatter's `tags`, without `#`, it covers the whole note; as `#tag` in the text, just that line. Renaming or listing a tag covers both. Tags say what kind of thing a line or note is; projects, people and topics are links to a note instead.
_Avoid_: label, category

**Note template**:
A note in the vault's `templates/` folder whose text a new note can start with, after its own frontmatter. Yours to edit; daily notes and the Journal don't use them.
_Avoid_: snippet, theme template (that is Theming's)

**Journal**:
The vault note `Journal.md` that lists every daily note, newest first, by month. Text above its marker line is yours; the list below is rebuilt each time a daily note is created. Every daily note links back to it.
_Avoid_: index, dashboard

**Idea**:
A bullet under `## Ideas` in a daily note, tagged `#idea` so every idea across days can be listed and later promoted to a note of its own. A note with `idea` in its frontmatter tags is listed too.
_Avoid_: thought, snippet

**Plan**:
One line, "when + what" (`tomorrow 14:00 sudden meeting`, `fri Sam on leave #leave`), filed under `## Schedule` in that day's daily note in time order, all-day items first. The note is created from the template if the day has none yet. The agenda lists every plan from today on.
_Avoid_: reminder, event, appointment

**Task**:
A `- [ ]` checkbox line anywhere in the vault. Adding one from another buffer files it under `## Tasks` in today's daily note; every open task can be listed across notes.
_Avoid_: todo, log entry

**Deadline**:
The day a task is due, `@2026-12-30` on its line, with an optional repeat (`+1w`: a count and d, w, m or y). Ticking a repeating task adds the next one above it, after today. The agenda lists open deadlines, overdue ones first.
_Avoid_: due date, schedule (that is a plan's day)

**Clock**:
One stretch of time spent on a task, a `- clock:` line under it; without an end it is running. Only one runs in the whole vault.
_Avoid_: timer, session

## Theming

**Palette**:
A data file in `themes/palettes/` holding every color role for each appearance. The single source of truth for colors and the only file that names the palette; PALETTE.md is rendered from it.
_Avoid_: color scheme, theme (a theme is what one tool loads)

**Committed palette**:
The palette `themes/palette.toml` links to: the one git holds the rendered themes in, and the one a new machine starts with.
_Avoid_: default palette

**Palette in use**:
The palette this machine shows, linked by `themes/current.toml`, which git ignores; the committed palette when that link is missing. Switching changes only this one.
_Avoid_: current theme, active palette

**Appearance**:
Dark or light, one table each in the palette. Rendered themes are named after it (`palette-dark`, `palette-light`); tools that can follow the system appearance switch between them.
_Avoid_: mode, variant

**Theme template**:
One tool's config file under `themes/templates/` with each color written as a palette role or `mix()` expression. The adapter between the palette and one tool's file format; it never contains hex.
_Avoid_: theme file (ambiguous with the rendered output)

**Official theme**:
A tool's theme published by the palette's own makers, kept unchanged in `themes/official/` (a private palette's beside its file) and used in place of our theme template for that palette. Zed's Catppuccin is one.
_Avoid_: upstream theme, vendored theme

**Rendered theme**:
A committed `dot_*` file produced by `themes/render.py` from a theme template for one appearance (or all appearances joined into one file). On disk it has the palette in use; git stores it in the committed palette. Edited only by rendering.
_Avoid_: generated config, built theme

**Public version**:
The separate repo this config is published to, built from the private one with another palette and its own git history. Changed only by publishing.
_Avoid_: mirror, fork (both imply a shared history)
