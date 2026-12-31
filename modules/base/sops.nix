{ inputs, ... }:

{
  flake.modules.nixos.base =
    { config, lib, ... }:
    let
      # Created by `just bootstrap <host>`. Until it exists (and is `git add`ed) the host
      # builds without secrets, which is how the very first install works.
      secretsFile = ../../secrets/${config.host.name}.yaml;
    in
    {
      imports = [ inputs.sops-nix.nixosModules.sops ];

      sops = lib.mkIf (builtins.pathExists secretsFile) {
        defaultSopsFile = secretsFile;
        age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
      };
    };
}
