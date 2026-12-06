# Fixes for nixpkgs packages the homes use.
final: prev: {
  # 8.x adds sandbox switch after zygotes start: renderers crash, blank window.
  # Fixed in 9.0.0 (Mastermindzh/tidal-hifi#1007).
  tidal-hifi =
    if final.lib.versionOlder prev.tidal-hifi.version "9.0.0" then
      prev.tidal-hifi.overrideAttrs (old: {
        postPatch = (old.postPatch or "") + ''
          substituteInPlace src/features/flags/flags.ts \
            --replace-fail 'setFlag(app, "disable-seccomp-filter-sandbox");' ""
        '';
      })
    else
      final.lib.warn "tidal-hifi ${prev.tidal-hifi.version} includes the sandbox fix: remove the tidal-hifi override in lib/overlay.nix" prev.tidal-hifi;
}
