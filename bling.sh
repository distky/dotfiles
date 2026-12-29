#!/usr/bin/sh

# Check if bling has already been sourced so that we dont break atuin. https://github.com/atuinsh/atuin/issues/380#issuecomment-1594014644
[ "${BLING_SOURCED:-0}" -eq 1 ] && return 
BLING_SOURCED=1

# ls aliases
if [ "$(command -v eza)" ]; then
    alias ll='eza -l --icons=auto --group-directories-first'
    alias l.='eza -d .*'
    alias ls='eza'
    alias l1='eza -1'
fi

# ugrep for grep
if [ "$(command -v ug)" ]; then
    alias grep='ug'
    alias egrep='ug -E'
    alias fgrep='ug -F'
    alias xzgrep='ug -z'
    alias xzegrep='ug -zE'
    alias xzfgrep='ug -zF'
fi

shell_name=$(ps -p $$ -o comm=)
shell_name=${shell_name##*/}  # strip any path (usually unnecessary)
shell_name=${shell_name#-}    # strip leading dash

# bat for cat
alias cat='bat --style=plain --paging=never' 2>/dev/null

# nvl: pick a live Neovim session and attach to it; nvl <name> goes straight to a
# single match. <leader>wd leaves it running and comes back to the shell.
if [ "$(command -v nvim)" ] && [ "$(command -v fzf)" ]; then
    nvl() {
        _nvl=$(nvim -l "${XDG_CONFIG_HOME:-$HOME/.config}/nvim/live-sessions.lua") || return
        if [ -z "$_nvl" ]; then
            echo "No live sessions to attach to. In Neovim, <leader>wa keeps it as one." >&2
            return 1
        fi
        # Shows all but the socket; searches the name and the folder.
        _nvl=$(printf '%s\n' "$_nvl" | fzf --delimiter='\t' --with-nth=2.. --nth=1,3 --tabstop=1 \
            --height=~50% --reverse --prompt='Live session: ' ${1:+--select-1 --query="$*"}) || return
        nvim --server "${_nvl%%	*}" --remote-ui
    }
fi

# palette: switch every tool to another palette, from any folder. Alone it opens a
# picker with a preview; palette <name> switches directly, palette --list names them.
if [ "$(command -v chezmoi)" ] && [ "$(command -v python3)" ]; then
    palette() {
        _palette=$(chezmoi source-path) || return
        python3 "$_palette/themes/switch.py" "$@"
    }
fi

# set ATUIN_INIT_FLAGS in your ~/.bashrc before ublue-bling is sourced.
# Atuin allows these flags: "--disable-up-arrow" and/or "--disable-ctrl-r"
ATUIN_INIT_FLAGS=${ATUIN_INIT_FLAGS:-""}

if [ $shell_name = "bash" ]; then
    # Tab completes palette's names; zsh's completion is in .zshrc.
    _palette_names() {
        [ "$COMP_CWORD" -eq 1 ] && COMPREPLY=($(compgen -W "$(palette --list 2>/dev/null | tr -d '*')" -- "$2"))
    }
    complete -F _palette_names palette
    # Initialize direnv before bash-preexec to avoid PROMPT_COMMAND conflicts
    # See: https://github.com/rcaloras/bash-preexec/pull/143
    [ "$(command -v direnv)" ] && eval "$(direnv hook bash)"
    [ -f "/etc/profile.d/bash-preexec.sh" ] && . "/etc/profile.d/bash-preexec.sh"
    [ -f "/usr/share/bash-prexec" ] && . "/usr/share/bash-prexec"
    [ -f "/usr/share/bash-prexec.sh" ] && . "/usr/share/bash-prexec.sh"
    [ -f "${HOMEBREW_PREFIX}/etc/profile.d/bash-preexec.sh" ] && . "${HOMEBREW_PREFIX}/etc/profile.d/bash-preexec.sh"
    # Initialize atuin before starship to ensure proper command history capture
    [ "$(command -v atuin)" ] && eval "$(atuin init bash ${ATUIN_INIT_FLAGS})"
    [ "$(command -v starship)" ] && eval "$(starship init bash)"
    [ "$(command -v zoxide)" ] && eval "$(zoxide init bash)"
elif [ $shell_name = "zsh" ]; then
    # Initialize direnv before atuin to avoid PROMPT_COMMAND conflicts
    [ "$(command -v direnv)" ] && eval "$(direnv hook zsh)"
    # Initialize atuin before starship to ensure proper command history capture
    [ "$(command -v atuin)" ] && eval "$(atuin init zsh ${ATUIN_INIT_FLAGS})"
    [ "$(command -v starship)" ] && eval "$(starship init zsh)"
    [ "$(command -v zoxide)" ] && eval "$(zoxide init zsh)"
fi
