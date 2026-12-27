{
  config,
  lib,
  modulesPath,
  pkgs,
  ...
}:

let
  cfg = config.programs.onlyoffice;
  hasUpstreamModule = builtins.pathExists (modulesPath + "/programs/onlyoffice.nix");

  wrapWithPortal =
    package:
    pkgs.symlinkJoin {
      name = "${package.name}-with-portal";
      paths = [ package ];
      meta = package.meta or { };
      nativeBuildInputs = [ pkgs.makeWrapper ];

      postBuild = ''
        launcher="$out/bin/onlyoffice-desktopeditors"
        rm "$launcher"
        makeWrapper "${package}/bin/onlyoffice-desktopeditors" "$launcher" \
          --set NIXOS_XDG_OPEN_USE_PORTAL 1

        desktopFile=share/applications/onlyoffice-desktopeditors.desktop
        if [ -f "${package}/$desktopFile" ]; then
          rm "$out/$desktopFile"
          substitute "${package}/$desktopFile" "$out/$desktopFile" \
            --replace-quiet "${package}/bin/onlyoffice-desktopeditors" "$launcher"
        fi
      '';
    }
    // lib.optionalAttrs (package ? override) {
      # The upstream module overrides the package to add fonts before installing it.
      override = args: wrapWithPortal (package.override args);
    };

  fontPackages =
    if cfg.copyFonts.fontPackages == null then
      config.fonts.packages or [ ]
    else
      cfg.copyFonts.fontPackages;

  fontHash = builtins.hashString "sha256" (lib.concatStringsSep "\n" (map toString fontPackages));

  mimeTypes = [
    "application/msword"
    "application/rtf"
    "application/vnd.ms-excel"
    "application/vnd.ms-powerpoint"
    "application/vnd.oasis.opendocument.presentation"
    "application/vnd.oasis.opendocument.spreadsheet"
    "application/vnd.oasis.opendocument.text"
    "application/vnd.openxmlformats-officedocument.presentationml.presentation"
    "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
    "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
    "text/csv"
  ];
in
{
  options.programs.onlyoffice =
    lib.optionalAttrs (!hasUpstreamModule) {
      enable = lib.mkEnableOption "ONLYOFFICE Desktop Editors";
    }
    // {
      package =
        (
          if hasUpstreamModule then
            lib.mkOption { }
          else
            lib.mkPackageOption pkgs "onlyoffice-desktopeditors" { }
        )
        // {
          apply = package: if cfg.enable && cfg.xdgOpenUsePortal then wrapWithPortal package else package;
        };

      installMicrosoftFonts = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Whether to install the Microsoft font package system-wide when OnlyOffice is enabled.";
      };

      xdgOpenUsePortal = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Whether to set NIXOS_XDG_OPEN_USE_PORTAL=1 for OnlyOffice to open links through the XDG desktop portal.";
      };

      defaultApplications = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Whether to set OnlyOffice as the default application for supported office document MIME types.";
      };

      gstreamer = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Whether to install GStreamer plugins and expose GST_PLUGIN_SYSTEM_PATH_1_0.";
        };

        plugins = lib.mkOption {
          type = lib.types.listOf lib.types.package;
          default =
            with pkgs.gst_all_1;
            [
              gstreamer
              gst-plugins-base
              gst-plugins-good
              gst-plugins-bad
              gst-plugins-ugly
              gst-libav
            ]
            ++ lib.optional (lib.versionOlder gstreamer.version "1.28") gst-vaapi;
          defaultText = lib.literalExpression ''
            with pkgs.gst_all_1; [
              gstreamer
              gst-plugins-base
              gst-plugins-good
              gst-plugins-bad
              gst-plugins-ugly
              gst-libav
            ] ++ lib.optional (lib.versionOlder gstreamer.version "1.28") gst-vaapi
          '';
          description = "GStreamer plugins exposed globally.";
        };
      };

      copyFonts = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = !hasUpstreamModule;
          defaultText = lib.literalMD "`true` when the upstream OnlyOffice module is unavailable";
          description = "Whether to copy configured fonts into ~/.local/share/fonts for OnlyOffice.";
        };

        fontPackages = lib.mkOption {
          type = lib.types.nullOr (lib.types.listOf lib.types.package);
          default = null;
          description = ''
            Font packages to copy. If null, uses config.fonts.packages from the host system.
          '';
        };

        relativeTargetDir = lib.mkOption {
          type = lib.types.str;
          default = ".local/share/fonts/nix-onlyoffice";
          description = "Target directory relative to the user's home directory.";
        };
      };
    };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      (lib.optionalAttrs (!hasUpstreamModule) {
        environment.systemPackages = [ cfg.package ];
      })

      (lib.mkIf cfg.installMicrosoftFonts {
        fonts.packages = [ (pkgs.callPackage ./pkgs/microsoft-fonts { }) ];
      })

      (lib.mkIf cfg.defaultApplications {
        xdg.mime.defaultApplications = lib.genAttrs mimeTypes (
          _: lib.mkDefault [ "onlyoffice-desktopeditors.desktop" ]
        );
      })

      (lib.mkIf cfg.gstreamer.enable {
        environment.systemPackages = cfg.gstreamer.plugins;

        # OnlyOffice needs this to play videos.
        # See: http://wiki.nixos.org/wiki/GStreamer#Troubleshooting
        environment.variables.GST_PLUGIN_SYSTEM_PATH_1_0 =
          lib.makeSearchPathOutput "lib" "lib/gstreamer-1.0"
            cfg.gstreamer.plugins;
      })

      (lib.mkIf cfg.copyFonts.enable {
        # OnlyOffice has trouble with symlinks.
        # See: https://github.com/NixOS/nixpkgs/issues/373521#issuecomment-2588283507
        system.userActivationScripts.copy-onlyoffice-fonts.text = ''
          dst="$HOME"/${lib.escapeShellArg cfg.copyFonts.relativeTargetDir}
          hash="$dst/.hash"

          # No need to copy gigabytes every time.
          if [ -f "$hash" ] && [ "$(< "$hash")" = "${fontHash}" ]; then
            exit 0
          fi

          ${pkgs.coreutils}/bin/rm -rf "$dst"
          ${pkgs.coreutils}/bin/mkdir -p "$dst"

          for pkg in ${lib.escapeShellArgs (map toString fontPackages)}; do
            [ -d "$pkg/share/fonts" ] || continue

            ${pkgs.findutils}/bin/find "$pkg/share/fonts" -type f \
              \( -iname '*.ttf' -o -iname '*.otf' -o -iname '*.ttc' -o -iname '*.otc' \) \
              -print0 |
              while IFS= read -r -d "" font; do
                rel="''${font#$pkg/share/fonts/}"
                ${pkgs.coreutils}/bin/install -Dm644 "$font" "$dst/$(${pkgs.coreutils}/bin/basename "$pkg")/$rel"
              done
          done

          printf '%s' "${fontHash}" > "$hash"
          ${pkgs.coreutils}/bin/chmod -R u+rwX,go+rX "$dst"

          ${pkgs.fontconfig}/bin/fc-cache -f "$HOME/.local/share/fonts"
        '';
      })
    ]
  );
}
