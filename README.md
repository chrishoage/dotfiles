# dotfiles

Home Manager config, standalone (no NixOS module): `just switch` activates a home without a system rebuild. NixOS owns what HM can't: services, PAM, setuid wrappers, udev, anything matching the system's Qt/Mesa (qt6ct, noctalia, umbriel).

## Homes

`homeConfigurations."chris@<hostname>"`, built by `mkHome` (`lib/default.nix`): system, username, optional homeDirectory, stateVersion, checkout, modules. Adds the unfree allowlist (`lib/unfree.nix`), overlay (`lib/overlay.nix`) and `homeManagerModules.default`.

| Home | Modules |
| --- | --- |
| `chris@sirius` | default, desktop, workstation, sirius |
| `chris@dyton` | default, desktop, workstation, dyton |

```sh
just build     # build + diff against active
just switch    # activate
just check     # nix flake check
just fmt
just update    # nix flake update
```

Run from this checkout. `build` and `switch` take extra `nh` args (`--dry`, `--ask`).

## Modules

For other flakes: supply `pkgs` (unfree: `vscode`, `delimitMate`) and `home.{username,homeDirectory,stateVersion}`; make `nixpkgs` follow your own.

| Module | Imports |
| --- | --- |
| `homeManagerModules.default` | shell, git, CLI, vim, agents; every home incl. macOS |
| `homeManagerModules.desktop` | Linux graphical session: umbriel, noctalia, ghostty, mpv, theme, xdg, session, scripts, firefox, apps, rclone, noctalia `lockscreen.toml` |
| `homeManagerModules.workstation` | agents settings, rules, Context7 key (`~/.config/context7/api-key`, hand-managed) |
| `homeManagerModules.<host>` | Per-host extras (`sirius`, `dyton`); sirius adds handy |
| `homeManagerModules.shell` | fish, prompt, zoxide, fzf, direnv, for homes that skip `default`; `l`/`la` need `eza` |
| `homeManagerModules.agents` | Claude Code + Codex packages and statusline, skills, subagents, mattpocock plugin, Context7 option; no required options, no specialArgs |

## Live-edited configs

umbriel, noctalia, ghostty, mpv, host `local.toml`, handy, rclone plugin, skills, subagents link through `dotfiles.link`. `dotfiles.repo` set (`mkHome` defaults it to `~/projects/github/chrishoage/dotfiles`): `mkOutOfStoreSymlink` into that checkout, so saving applies; live reload works. Unset (e.g. infra importing `agents` only): store copy, edits need a switch. Absolute strings; a `./` path would point into the store copy.

A new skill or subagent needs a switch; edits to existing ones don't.

umbriel `config.toml` optionally includes `noctalia.toml` (written by noctalia), `handy.toml` (handy), `local.toml` (host) and `private.toml` (optional, a host may supply). It applies after its includes, so its arrays and scalars win; keep host keys out of it. Validate: `umbriel config validate -c <path>`.

noctalia merges every `*.toml` in its config dir: `lockscreen.toml` adds `allow_empty_password` beside `config.toml`.

fish, git, vim configs are generated: changes need a switch.

## Skills

Own skills in `modules/agents/skills/<name>/SKILL.md`, subagents in `modules/agents/subagents/*.md`. Each links to `~/.claude/skills`, `~/.agents/skills` (Codex), `~/.claude/agents`. Third-party skills: `agents.plugins` (flake inputs with `flake = false`).

## Unmanaged (app-written)

- `~/.local/state/noctalia/settings.toml`
- `~/.config/umbriel/noctalia.toml`
- noctalia theme outputs: `gtk.css`, `qt6ct/colors`, `kdeglobals`, bat config and theme, `gtk-theme` gsetting, recoloured Papirus copy in `~/.local/share/icons`, btop theme and `color_theme` line in `btop.conf`
- gh `hosts.yml`
- mpv `watch_later/`
- `~/.config/rclone/rclone.conf` (encrypted by rclone, hand-managed)

## noctalia plugins

`dotfiles.noctalia.plugins` (id -> dir) links each local plugin and generates `noctalia/plugins.toml` with `[plugins] enabled`. It merges across modules: a consumer adds its own plugins without repeating these. Don't put `[plugins]` in `config.toml`.
