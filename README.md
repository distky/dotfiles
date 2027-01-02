# dotfiles

My personal macOS and Linux configuration, managed with [chezmoi](https://www.chezmoi.io/).

## Install

Install chezmoi (for example `brew install chezmoi`), then:

```sh
chezmoi init --apply https://github.com/distky/dotfiles.git
```

On an existing machine, pull and apply the latest changes:

```sh
chezmoi update
```

## Try it in a container

This needs [Podman](https://podman.io) or Docker (replace `podman` with `docker`), and leaves your own `$HOME` alone:

```sh
podman run -it --rm -w /root -e TERM=xterm-256color -e COLORTERM=truecolor -e LANG=C.UTF-8 \
  registry.fedoraproject.org/fedora:latest sh -uec '
  dnf -y install chezmoi git zsh neovim tmux atuin zoxide direnv fzf eza ugrep bat btop lazygit \
    ripgrep fd-find tree-sitter-cli gcc nodejs npm procps-ng which unzip dnf5-plugins
  dnf -y copr enable atim/starship
  dnf -y install starship
  chezmoi init --apply https://github.com/distky/dotfiles.git
  bat cache --build
  exec zsh -l
'
```

Run `nvim` there to try Neovim; it downloads its plugins the first time. Leaving the shell deletes the container. Java in Neovim doesn't work inside it, because that needs Podman.

## Day-to-day

```sh
chezmoi edit ~/.zshrc   # edit the source file for a target
chezmoi diff            # preview changes to $HOME
chezmoi apply -v        # apply them
chezmoi cd              # open a shell in the source directory
```

Always edit the source files in this repo, not the copies in `$HOME`, because `chezmoi apply` overwrites those copies.

## What's included

| Area     | Tools                                                               |
| -------- | ------------------------------------------------------------------- |
| Shell    | zsh, bash, starship, atuin, zoxide, direnv, fzf                     |
| Terminal | Ghostty (with cursor shaders), kitty, tmux, zellij                  |
| Editors  | Neovim (lazy.nvim, native LSP), Zed                                 |
| CLI      | bat, btop, eza, ugrep, yazi                                         |

`bling.sh` holds the shared shell setup used by both zsh and bash: it adds aliases (`ls` → eza, `grep` → ugrep, `cat` → bat) and initializes direnv, atuin, starship and zoxide. It also has `nvl`, which picks a live Neovim session and attaches to it, and `palette`, which switches the [theme](#theme). Each step runs only if that tool is installed, so a fresh machine still works before everything is set up.

zsh-autosuggestions and zsh-syntax-highlighting are vendored under `dot_config/`, so no plugin manager is needed.

### Neovim

The Neovim config (`dot_config/nvim/`) targets Neovim 0.12 and is set up mainly for Svelte/TypeScript, plus Lua, Python and Rust:

- Plugins are managed by lazy.nvim and pinned in `lazy-lock.json`.
- Each language stack is a language pack in `lua/distky/languages/`: its servers, formatters and treesitter parsers in one file.
- Language servers run on Neovim's built-in LSP client and are installed by Mason, except Rust's, which come from rustup.
- conform.nvim formats on save with prettier, stylua, ruff and rustfmt.

lazy.nvim installs itself and the plugins the first time Neovim opens. For Rust, install the toolchain components once per machine:

```sh
rustup component add rust-analyzer rustfmt clippy
```

`<leader>wa` keeps a Neovim as a live session, which runs on when you leave it (`<leader>wd`) or close its terminal; `nvl` in the shell attaches to it again. On macOS 27 and later, quitting a terminal app also stops everything started from it, live sessions included, unless the app may run in the background. Turn on each terminal you use under System Settings → General → Login Items & Extensions → Background App Activity.

### Theme

Every color comes from one palette, `themes/palette.toml`, with a dark and a light appearance; [PALETTE.md](PALETTE.md) shows it. `just render` renders it into a theme for each tool: bat, btop, Claude Code, Ghostty, herdr, kitty, lazygit, Neovim, tmux, yazi, Zed and zellij. `themes/palette.toml` is a link to one of the palettes in `themes/palettes/`; `themes/current.toml`, which git ignores, links to another one if you switch on this machine. With Catppuccin, Zed uses [Catppuccin's own theme](https://github.com/catppuccin/zed) (MIT) instead of a rendered template.

```sh
palette              # pick a palette, with a preview, and switch every tool to it
palette catppuccin   # or name it
```

`palette` works in any folder; `just palette` does the same inside this repo.

This renders the themes, applies them, rebuilds bat's cache and reloads kitty, tmux and herdr. Running Neovims take the new colors by themselves, without disturbing what runs in them. Reload Ghostty's config yourself. Git doesn't see a switch: it compares the themes in the committed palette. After pulling theme changes with another palette in use, run `just render` before `chezmoi apply`. To add a palette, copy a file in `themes/palettes/` and change its names and colors. On a new machine, run `bat cache --build` once so bat finds its themes.

## Prerequisites

- [Homebrew](https://brew.sh) (or Linuxbrew) for installing tools
- A [Nerd Font](https://www.nerdfonts.com/) for icons
- Node.js via nvm (needed by several language servers and prettier)
- [tpm](https://github.com/tmux-plugins/tpm) for tmux plugins: clone it to `~/.tmux/plugins/tpm`, then press `prefix + I` (the prefix is `C-s`)

## Repo layout

chezmoi turns source names into target paths: `dot_zshrc` becomes `~/.zshrc`, and `dot_config/nvim` becomes `~/.config/nvim`. Files that belong only to the repo are listed in `.chezmoiignore` and are never copied to `$HOME`.

With [just](https://just.systems) installed, `just` lists the repo's commands: `just test` runs every test, `just render` renders the themes, and `just java-check` looks for updates to the Java container.

## License

These are my personal dotfiles, shared as a reference. My own configuration is released under the [MIT License](LICENSE).

These third-party files are **not** covered by that license and keep their own terms:

- `dot_config/zsh-autosuggestions/`: MIT, see its `LICENSE`
- `dot_config/zsh-syntax-highlighting/`: BSD-3-Clause, see its `COPYING.md`
- `dot_config/ghostty/shaders/`: MIT, from [ghostty-shader-playground](https://github.com/KroneCorylus/ghostty-shader-playground), see its `LICENSE`. `cursor_blaze.glsl` is a variant by [chardskarth](https://gist.github.com/chardskarth/95874c54e29da6b5a36ab7b50ae2d088), changed here to follow the cursor color.

The Neovim colorscheme is my own, inspired by [dracula.nvim](https://github.com/Mofiqul/dracula.nvim).
