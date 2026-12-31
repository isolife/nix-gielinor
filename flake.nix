{
  description = "the owner's fleet: the servers, the Mac and the desktop PC";

  inputs = {
    # Servers follow the stable channel; desktops can pull single packages from unstable (pkgs.unstable).
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";

    flake-parts.url = "github:hercules-ci/flake-parts";
    import-tree.url = "github:vic/import-tree";

    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # The Mac. Its own nixpkgs, so a Mac update never moves the servers. nix-darwin refuses a nixpkgs from another
    # release: bump nixpkgs-darwin, darwin, home-manager and stylix together.
    nixpkgs-darwin.url = "github:NixOS/nixpkgs/nixpkgs-26.11";
    darwin = {
      url = "github:nix-darwin/nix-darwin/nix-darwin-26.11";
      inputs.nixpkgs.follows = "nixpkgs-darwin";
    };
    stylix = {
      url = "github:nix-community/stylix/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs-darwin";
    };
    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs-darwin";
    };
    nix-homebrew.url = "github:zhaofengli/nix-homebrew";
  };

  # Every .nix file under ./modules is a flake-parts module (import-tree), except files
  # whose name starts with "_". Adding a host or feature never touches this file.
  outputs =
    inputs:
    inputs.flake-parts.lib.mkFlake { inherit inputs; } {
      imports = [ (inputs.import-tree ./modules) ];
    };
}
