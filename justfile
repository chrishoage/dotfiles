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

# Build every home.
check:
    nix flake check

fmt:
    nix fmt

# Bump every input; pin back with `nix flake lock --override-input` to move only one.
update:
    nix flake update
