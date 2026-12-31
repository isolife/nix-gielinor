{ config, ... }:

let
  top = config;
in
{
  # Claude Code's config, with the NixOS MCP server for package/option lookups. The program itself is the
  # claude-code@latest cask on the Mac and nixpkgs-unstable's package on NixOS: stable lags behind its release pace.
  flake.modules.darwin.claude =
    { config, ... }:
    {
      homebrew.casks = [ "claude-code@latest" ];
      home-manager.users.${config.host.user.name}.imports = [ top.flake.modules.homeManager.claude ];
    };

  flake.modules.nixos.claude =
    { config, ... }:
    {
      home-manager.users.${config.host.user.name}.imports = [ top.flake.modules.homeManager.claude ];
    };

  flake.modules.homeManager.claude =
    { lib, pkgs, ... }:
    {
      programs.claude-code = {
        enable = true;
        package = if pkgs.stdenv.hostPlatform.isDarwin then null else pkgs.unstable.claude-code;
        mcpServers.nixos = {
          type = "stdio";
          command = lib.getExe pkgs.mcp-nixos;
        };
      };
    };
}
