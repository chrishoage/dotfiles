# dotfiles

Home Manager modules. Exports modules only; a consuming flake supplies `pkgs` and the home itself.

| Module | Imports |
| --- | --- |
| `homeManagerModules.default` | shell, git, CLI, vim, agents base; every home incl. macOS |
| `homeManagerModules.desktop` | Linux graphical session: umbriel, noctalia, ghostty, mpv, theme, xdg, session, scripts, firefox, apps |
| `homeManagerModules.<host>` | Per-host extras (`sirius`, `dyton`) |
| `homeManagerModules.shell` | fish, prompt, zoxide, fzf, direnv, for homes that skip `default`; `l`/`la` need `eza` |
| `homeManagerModules.agents` | Claude Code + Codex packages and statusline; consumer adds skills, rules, MCP |

Consumer sets `home.username`, `home.homeDirectory`, `home.stateVersion`, allows unfree `vscode` and `delimitMate`, and should make `nixpkgs` follow its own:

```nix
dotfiles = {
  url = "github:chrishoage/dotfiles";
  inputs.nixpkgs.follows = "nixpkgs";
};
```

## Live-edited configs

umbriel, noctalia, ghostty, mpv and host `local.toml` link through `dotfiles.link`. Unset `dotfiles.repo` links the store copy (edits need a switch); set it to a checkout path to link there with `mkOutOfStoreSymlink`, so saving applies live. The consumer sets it; this repo assumes no layout.

umbriel `config.toml` optionally includes `noctalia.toml` (written by noctalia), `handy.toml` and `private.toml` (consumer), `local.toml` (host). It applies after its includes, so keep host keys out of it.

## Unmanaged (app-written)

- `~/.local/state/noctalia/settings.toml`
- `~/.config/umbriel/noctalia.toml`
- noctalia theme outputs: `gtk.css`, `qt6ct/colors`, `kdeglobals`, bat config and theme, `gtk-theme` gsetting, recoloured Papirus copy in `~/.local/share/icons`, btop theme and `color_theme` line in `btop.conf`
- gh `hosts.yml`
- mpv `watch_later/`

## noctalia plugins

`dotfiles.noctalia.plugins` (id -> dir) links each local plugin and generates `noctalia/plugins.toml` with `[plugins] enabled`. It merges across modules: a consumer adds its own plugins without repeating these. Don't put `[plugins]` in `config.toml`.
