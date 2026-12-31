let
  # GitHub's published host key (api.github.com/meta), so the first pull on a new host
  # doesn't stop at a trust-on-first-use prompt
  githubKnownHost.programs.ssh.knownHosts."github.com".publicKey =
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl";
in
{
  flake.modules.darwin.base = githubKnownHost;
  flake.modules.nixos.desktop = githubKnownHost;

  # One plain ed25519 key per machine, created on that machine with `ssh-keygen`, loaded
  # into the OS's own ssh-agent. No 1Password, no private key in git.
  flake.modules.homeManager.ssh =
    { pkgs, lib, ... }:
    {
      programs.ssh = {
        enable = true;
        enableDefaultConfig = false;
        # Per-machine hosts (names/IPs) stay out of git: put them in ~/.ssh/config.local
        includes = [ "~/.ssh/config.local" ];
        settings."*" = {
          AddKeysToAgent = "yes";
          ServerAliveInterval = 60;
        }
        # macOS's own ssh-agent can keep a key's passphrase in the login Keychain
        // lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin {
          UseKeychain = "yes";
        };
      };
    };
}
