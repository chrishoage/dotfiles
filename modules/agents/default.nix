# homeManagerModules.agents: base + skills, subagents, plugins, Context7. No specialArgs, no
# required options; consumers without a checkout link the store copy (dotfiles.repo unset).
{ inputs }:
{
  imports = [
    (import ./base.nix { inherit inputs; })
    ./shared.nix
  ];

  agents.plugins.mattpocock-skills = inputs.mattpocock-skills;
}
