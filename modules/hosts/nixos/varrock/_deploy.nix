# Lets ops deploy this PC. Deploys need root without a password; the owner's own user must not have that on a machine with
# browsers and games (modules/desktop/linux.nix). So they get a user of their own, which only ops' key opens, from ops' address.
{ opsKey }:
{ lib, pkgs, ... }:
{
  # A system user: not on the login screen, no password
  users.users.deploy = {
    isSystemUser = true;
    group = "deploy";
    shell = pkgs.bashInteractive;
    home = "/var/lib/deploy";
    createHome = true;
    openssh.authorizedKeys.keys = [ "restrict,pty,from=\"192.168.68.21\" ${opsKey}" ];
  };
  users.groups.deploy = { };

  hardening.extraSshUsers = [ "deploy" ];
  nix.settings.trusted-users = lib.mkForce [ "deploy" ]; # for `nix copy` of unsigned builds; adds to the desktop's forced [ "root" ]
  security.sudo.extraRules = [
    {
      users = [ "deploy" ];
      commands = [
        {
          command = "ALL";
          options = [ "NOPASSWD" ];
        }
      ];
    }
  ];
}
