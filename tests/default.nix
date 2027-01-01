{
  nixpkgs,
  pkgs,
  onlyofficeModule,
  hasUpstream,
}:

let
  inherit (pkgs) lib;

  fonts = pkgs.runCommand "fixture-fonts" { } ''
    mkdir -p "$out/share/fonts/nested"
    printf 'fixture font\n' > "$out/share/fonts/nested/font.TTF"
    touch "$out/share/fonts/ignored.txt"
  '';

  package = pkgs.callPackage (
    { extraFontPackages ? [ ] }:
    pkgs.runCommand "onlyoffice-fixture" { meta.mainProgram = "onlyoffice-desktopeditors"; } ''
      mkdir -p "$out/bin" "$out/share/applications"
      cat > "$out/bin/onlyoffice-desktopeditors" <<'SH'
      #!${pkgs.bash}/bin/bash
      printf '%s\n' "''${NIXOS_XDG_OPEN_USE_PORTAL:-unset}" "$@"
      SH
      chmod +x "$out/bin/onlyoffice-desktopeditors"
      printf '[Desktop Entry]\nExec=%s/bin/onlyoffice-desktopeditors %%U\n' "$out" \
        > "$out/share/applications/onlyoffice-desktopeditors.desktop"
      printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep " " (map toString extraFontPackages))} \
        > "$out/bundled-fonts"
    ''
  ) { };

  configuration =
    additional:
    (nixpkgs.lib.nixosSystem {
      system = pkgs.stdenv.hostPlatform.system;
      modules = [
        onlyofficeModule
        {
          system.stateVersion = "25.11";
          programs.onlyoffice = {
            enable = true;
            inherit package;
            gstreamer.enable = false;
            installMicrosoftFonts = false;
          } // lib.optionalAttrs hasUpstream { extraFontPackages = [ fonts ]; };
          fonts.packages = [ fonts ];
        }
        additional
      ];
    }).config;

  defaults = configuration { };
  enabledCopy = configuration {
    programs.onlyoffice.copyFonts.enable = true;
    system.userActivationScripts.test-after-fonts = {
      deps = [ "copy-onlyoffice-fonts" ];
      text = ''touch "$HOME/later-fragment-ran"'';
    };
  };
  unwrapped = configuration { programs.onlyoffice.xdgOpenUsePortal = false; };

  installed =
    config:
    lib.findFirst (drv: lib.hasPrefix "onlyoffice-fixture" drv.name) null
      config.environment.systemPackages;

  wrappedPackage = installed defaults;
  unwrappedPackage = installed unwrapped;

  activation = pkgs.writeShellScript "onlyoffice-test-activation"
    enabledCopy.system.userActivationScripts.script;
in
assert defaults.programs.onlyoffice.copyFonts.enable == !hasUpstream;
assert (lib.hasInfix "source ${../copy-fonts.sh}" defaults.system.userActivationScripts.script) == !hasUpstream;
assert wrappedPackage.meta.mainProgram == "onlyoffice-desktopeditors";
assert unwrappedPackage.name == "onlyoffice-fixture";
pkgs.runCommand "nix-onlyoffice-regression-tests" { } ''
  bash ${./activation.sh} ${activation} ${../copy-fonts.sh} ${fonts} ${wrappedPackage} ${unwrappedPackage} ${
    if hasUpstream then "upstream" else "legacy"
  }
  touch "$out"
''
