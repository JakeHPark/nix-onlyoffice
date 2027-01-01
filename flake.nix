{
  description = "Get OnlyOffice working properly with Nix.";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
    let
      hasUpstream = builtins.pathExists (nixpkgs + "/nixos/modules/programs/onlyoffice.nix");
    in
    {
      nixosModules.default = import ./module.nix;
      overlays.microsoft-fonts = final: _: {
        microsoft-fonts = final.callPackage ./pkgs/microsoft-fonts { };
      };

      checks = nixpkgs.lib.genAttrs [ "x86_64-linux" "aarch64-linux" ] (system: {
        ${if hasUpstream then "upstream" else "legacy"} = import ./tests {
          inherit nixpkgs hasUpstream;
          pkgs = nixpkgs.legacyPackages.${system};
          onlyofficeModule = self.nixosModules.default;
        };
      });
    };
}
