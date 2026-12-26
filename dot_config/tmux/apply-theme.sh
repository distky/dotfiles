#!/bin/sh
# Switch tmux to another rendered palette (palette-dark | palette-light).
# Called by the client-dark-theme / client-light-theme hooks in ~/.tmux.conf.
#
# catppuccin copies @thm_* into its own options once, with `set -o`, so a
# plain re-source would keep the old colors. Clear catppuccin's options and
# re-source ~/.tmux.conf, which loads ~/.config/tmux/<theme>.conf.
set -eu
theme=$1
[ "$(tmux show -gqv @palette_theme)" = "$theme" ] && exit 0
tmux set -g @palette_theme "$theme"
tmux show -g | awk '$1 ~ /^@(catppuccin_|_ctp_)/ { print $1 }' |
	while read -r option; do tmux set -gu "$option"; done
tmux source-file ~/.tmux.conf
