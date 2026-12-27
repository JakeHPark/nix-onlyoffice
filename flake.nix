{
  description = "Get OnlyOffice working properly with Nix.";

  outputs = _: {
    nixosModules.default = import ./module.nix;
    overlays.microsoft-fonts = final: _: {
      microsoft-fonts = final.callPackage ./pkgs/microsoft-fonts { };
    };
  };
}
