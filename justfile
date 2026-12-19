host := `uname -n`
config := "chris@" + host
# The dev shell provides nh. Otherwise run the pinned one.
nh := `command -v nh || echo "nix run .#nh --"`

default:
    @just --list

# Build this host's home and diff it with the active one. Extra args go to nh: --dry, --ask.
build *args:
    {{ nh }} home build . -c '{{ config }}' {{ args }}

# Build, diff and activate this host's home. Extra args go to nh: --dry, --ask.
switch *args:
    {{ nh }} home switch . -c '{{ config }}' {{ args }}

# Check the live desktop configs with the installed binaries. Run after a switch.
validate:
    #!/usr/bin/env bash
    rc=0
    env -u WAYLAND_DISPLAY -u DISPLAY umbriel config validate || rc=1
    noctalia config validate || rc=1
    ghostty +validate-config && echo "ghostty: ok" || rc=1
    exit $rc

# Build every home.
check:
    nix flake check

fmt:
    nix fmt

# Bump every input; pin back with `nix flake lock --override-input` to move only one.
update:
    nix flake update
