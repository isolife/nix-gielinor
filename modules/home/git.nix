{
  flake.modules.homeManager.git =
    { host, lib, ... }:
    {
      programs.git = {
        enable = true;
        ignores = [
          ".DS_Store"
          ".direnv/"
        ];
        settings = {
          user = {
            name = host.user.fullName;
            email = host.user.email;
          }
          // lib.optionalAttrs (host.user.sshSigningKey != null) {
            signingKey = host.user.sshSigningKey;
          };
          init.defaultBranch = "main";
          # Several clones commit to fleet; rebase local commits instead of merge bubbles
          pull.rebase = true;
          rebase.autoStash = true;
          push.autoSetupRemote = true;
        }
        // lib.optionalAttrs (host.user.sshSigningKey != null) {
          # Signs with this host's own on-disk key via the system `ssh-keygen` (git's
          # default signer for gpg.format = ssh); add the same key on GitHub as a *Signing* key
          gpg.format = "ssh";
          commit.gpgsign = true;
        };
      };
    };
}
