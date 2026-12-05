{ config, pkgs, ... }:
let
  email = "iam@chrishoage.com";
  signingKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBIeoSkIDLbBrCIkyK8AXesjhQm7t7+1jyJsrUClnMCl";
in
{
  # Verify own SSH signatures (log --show-signature, verify-commit).
  xdg.configFile."git/allowed_signers".text = ''
    ${email} namespaces="git" ${signingKey}
  '';

  programs.git = {
    enable = true;

    signing = {
      format = "ssh";
      key = signingKey;
      signByDefault = true;
      # NixOS: 1Password module puts it on system PATH.
      signer =
        if pkgs.stdenv.hostPlatform.isDarwin then
          "/Applications/1Password.app/Contents/MacOS/op-ssh-sign"
        else
          "/run/current-system/sw/bin/op-ssh-sign";
    };

    settings = {
      user = {
        name = "Chris Hoage";
        inherit email;
      };

      gpg.ssh.allowedSignersFile = "${config.xdg.configHome}/git/allowed_signers";

      alias = {
        l = "log --pretty=oneline --graph --abbrev-commit";
        s = "status -s";
        d = "!git diff-index --quiet HEAD -- || clear; git --no-pager diff --patch-with-stat";
        # `git di $n`: diff vs n revisions ago.
        di = "!d() { git diff --patch-with-stat HEAD~$1; }; git diff-index --quiet HEAD -- || clear; d";
        p = "!git pull; git submodule foreach git pull origin master";
        c = "clone --recursive";
        ca = "!git add -A && git commit -av";
        co = "checkout";
        cob = "checkout -b";
        cof = ''!git log -g --grep-reflog 'checkout:' --format='%gs' | cat -n | sed -E 's/^\s+([0-9]+).*from (.*) to .*/\2/g' | awk '!x[$0]++' | fzf | xargs git checkout'';
        cp = "cherry-pick";
        tags = "tag -l";
        branches = "branch -a";
        remotes = "remote -v";
        credit = ''!f() { git commit --amend --author "$1 <$2>" -C HEAD; }; f'';
        reb = "!r() { git rebase -i HEAD~$1; }; r";
        squash = "!r() { git rebase -i HEAD~$1 --autosquash; }; r";
        fb = "!f() { git branch -a --contains $1; }; f";
        ft = "!f() { git describe --always --contains $1; }; f";
        fc = "!f() { git log --pretty=format:'%C(yellow)%h  %Cblue%ad  %Creset%s%Cgreen  [%cn] %Cred%d' --decorate --date=short -S$1; }; f";
        fm = "!f() { git log --pretty=format:'%C(yellow)%h  %Cblue%ad  %Creset%s%Cgreen  [%cn] %Cred%d' --decorate --date=short --grep=$1; }; f";
        dm = ''!git branch --merged | grep -v '\*' | xargs -n 1 git branch -d'';
        edit-unmerged = "!f() { git ls-files --unmerged | cut -f2 | sort -u ; }; code `f`";
        add-unmerged = "!f() { git ls-files --unmerged | cut -f2 | sort -u ; }; git add `f`";
        gone = ''!git fetch -p && git for-each-ref --format="%(if:equals=[gone])%(upstream:track)%(then)%(refname:short)%(end)" refs/heads | xargs -r git branch -D'';
      };

      apply.whitespace = "warn";

      core = {
        whitespace = "space-before-tab,indent-with-non-tab,trailing-space";
        trustctime = false;
      };

      color = {
        ui = "auto";
        branch = {
          current = "yellow reverse";
          local = "yellow";
          remote = "green";
        };
        diff = {
          meta = "yellow bold";
          frag = "magenta bold";
          old = "red bold";
          new = "green bold";
        };
        status = {
          added = "yellow";
          changed = "green";
          untracked = "cyan";
        };
      };

      merge.log = true;

      url = {
        "git@github.com:" = {
          insteadOf = "gh:";
          pushInsteadOf = [
            "github:"
            "git://github.com/"
          ];
        };
        "git://github.com/".insteadOf = "github:";
        "git@gist.github.com:" = {
          insteadOf = "gst:";
          pushInsteadOf = [
            "gist:"
            "git://gist.github.com/"
          ];
        };
        "git://gist.github.com/".insteadOf = "gist:";
      };

      push.default = "current";
      pull.rebase = true;
      fetch.prune = true;
    };
  };

  programs.delta = {
    enable = true;
    enableGitIntegration = true;
    options = {
      hunk-header-style = "plain";
      syntax-theme = "base16";
    };
  };
}
