{ inputs, ... }:

{
  perSystem =
    { system, pkgs, ... }:
    {
      _module.args.pkgs = import inputs.nixpkgs {
        inherit system;
        config.allowUnfree = true;
      };

      # nixfmt-tree: treefmt + nixfmt over the whole repo. Plain pkgs.nixfmt broke with Nix 2.35: `nix fmt` no
      # longer passes `.`, so a bare nixfmt read stdin and failed with "unexpected end of input".
      formatter = pkgs.nixfmt-tree;

      devShells.default = pkgs.mkShell {
        packages = with pkgs; [
          just
          sops
          age
          ssh-to-age
          nixfmt
          yq-go
          shellcheck
        ];
      };
    };
}
