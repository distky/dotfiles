# Only in the private repo; absent from the public version
import? 'public/justfile'

# List the recipes
[private]
default:
    @just --list --unsorted

# Run every test
[group('test')]
test: test-nvim test-themes test-tools

# Run the Neovim config's tests, or only some: just test-nvim spring jdtls
[group('test')]
test-nvim *names:
    #!/bin/sh
    # One line per passing file; a failing one shows its failures.
    names="{{ names }}"
    [ -n "$names" ] || names=$(basename -s .lua tests/nvim/*.lua)
    failed=0
    for name in $names; do
        if out=$(nvim --headless -l "tests/nvim/$name.lua" 2>&1); then
            printf '%-15s %s\n' "$name" "$(printf '%s\n' "$out" | tail -n 1)"
        else
            failed=1
            printf '%-15s FAILED\n' "$name"
            printf '%s\n' "$out" | grep -v '^ok ' | sed 's/^/    /'
        fi
    done
    exit $failed

# Check that the rendered themes match the palette
[group('test')]
test-themes:
    @sh tests/themes/test_render.sh
    @python3 tests/themes/test_switch.py

# Run the repo tools' own tests
[group('test')]
test-tools:
    @python3 tests/tools/test_java_update.py
    @for t in public/test_*.py; do [ ! -f "$t" ] || python3 "$t" || exit 1; done

# Switch every tool to another palette: pick one, or name it: just palette catppuccin
[group('themes')]
palette *name:
    @python3 themes/switch.py {{ name }}

# Render the themes after changing the palette or a template
[group('themes')]
render:
    @python3 themes/render.py

# Compare the Java container's pinned versions with the newest ones
[group('java')]
java-check:
    @python3 tools/java_update.py check

# Update what is behind, or only some: just java-update jdtls, just java-update --jdk 29
[group('java')]
java-update *args:
    @python3 tools/java_update.py update {{ args }}

# Build the pinned versions and test them with a real Spring Boot project
[group('java')]
java-verify:
    @python3 tools/java_update.py verify
