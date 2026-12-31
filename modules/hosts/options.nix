{ lib, ... }:

let
  inherit (lib) mkOption types;

  # What every host declares about itself. Features read config.host.*.
  hostOptions = {
    name = mkOption {
      type = types.str;
      example = "wizardtower";
      description = "Host name.";
    };

    system = mkOption {
      type = types.str;
      example = "x86_64-linux";
      description = "Platform.";
    };

    role = mkOption {
      type = types.enum [
        "server"
        "desktop"
      ];
      default = "server";
      description = "What the machine is for.";
    };

    user = {
      name = mkOption {
        type = types.str;
        default = "iso";
        description = "The admin/login user.";
      };
      authorizedKeys = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "SSH public keys allowed to log in as the user.";
      };
      fullName = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "Git author name (machines that commit).";
      };
      email = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "Git author email (machines that commit).";
      };
      sshSigningKey = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "This machine's SSH public key, used to sign git commits.";
      };
    };

    state.version = mkOption {
      type = types.str;
      example = "26.05";
      description = "NixOS and Home Manager stateVersion; never change it after install.";
    };

    state.darwin = mkOption {
      type = types.nullOr types.int;
      default = null;
      example = 6;
      description = "nix-darwin stateVersion (Macs only); never change it after install.";
    };
  };
in
{
  flake.modules.nixos.base.options.host = hostOptions;
  flake.modules.darwin.base.options.host = hostOptions;
}
