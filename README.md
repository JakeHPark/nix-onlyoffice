# Nix OnlyOffice

OnlyOffice is better than LibreOffice for Microsoft compatibility, and it also has a prettier interface, but there are some issues that need to be resolved before you can get it working smoothly. First, add this repository as an input to your flake:

```nix
{
  # ...
  inputs = {
    # ...
    nix-onlyoffice.url = "github:JakeHPark/nix-onlyoffice";
    # ...
  };
  # ...
}
```

Add the module and the Microsoft fonts overlay to your `nixosSystem` configuration:

```nix
modules = [
  ./configuration.nix
  inputs.nix-onlyoffice.nixosModules.onlyoffice
  { nixpkgs.overlays = [ inputs.nix-onlyoffice.overlays.default ]; }
];
```

Then in your `configuration.nix`:

```nix
programs.onlyoffice.enable = true;

fonts.packages = with pkgs; [
  # nix-onlyoffice comes with Microsoft fonts like Wingdings.
  # This renders `corefonts` and `vista-fonts` redundant.
  microsoft-fonts
  # ...
];
```

Without `microsoft-fonts`, some symbols and text may display incorrectly.

## Upstream module and font handling

NixOS 26.11 includes a `programs.onlyoffice` module for Desktop Editors. When the upstream module is available, it handles package installation. This repo adds MIME defaults, GStreamer support, and optional home-directory font copying under the same `programs.onlyoffice` namespace. On older nixpkgs, this repo also declares `enable` and `package` and installs the package itself. `package` requires a package value on both paths.

- **Upstream `extraFontPackages`** defaults to `fonts.packages`. The package copies these fonts into a Nix store output at build time and exposes them only inside OnlyOffice's FHS environment. Fonts already installed through `fonts.packages` are independently available system-wide. Nix reuses the build output when it is already available. [Upstream module](https://github.com/NixOS/nixpkgs/blob/master/nixos/modules/programs/onlyoffice.nix) · [Upstream font packaging](https://github.com/NixOS/nixpkgs/blob/master/pkgs/by-name/on/onlyoffice-desktopeditors/package.nix)
- **This repo's `copyFonts`** copies fonts into `~/.local/share/fonts/nix-onlyoffice` during user activation. With this older, cruder implementation, other applications run by the same user can use the copied fonts through Fontconfig, which is either an advantage or a disadvantage depending on your use case. A `.hash` file records a hash of the font package paths so subsequent activations can skip copying when those paths are unchanged. Copying is enabled by default when the upstream module is unavailable. With upstream present, set `programs.onlyoffice.copyFonts.enable = true` to opt in. You can also set `programs.onlyoffice.extraFontPackages = [ ]` to skip bundling your system fonts while using the home-directory copy.
- Both my older `copyFonts` and the upstream `extraFontPackages` can be enabled simultaneously, since they use different mechanisms.

## Additional options

The module uses these defaults, with `copyFonts.enable` defaulting according to upstream availability:

```nix
programs.onlyoffice = {
  package = pkgs.onlyoffice-desktopeditors;

  # Whether to set OnlyOffice as the default application for supported office document MIME types.
  defaultApplications = true;

  # Set `NIXOS_XDG_OPEN_USE_PORTAL=1` for OnlyOffice to open links through the desktop portal.
  xdgOpenUsePortal = true;

  gstreamer = {
    # Whether to install GStreamer plugins and expose `GST_PLUGIN_SYSTEM_PATH_1_0`.
    enable = true;

    plugins = with pkgs.gst_all_1; [
      gstreamer
      gst-plugins-base
      gst-plugins-good
      gst-plugins-bad
      gst-plugins-ugly
      gst-libav
    ] ++ pkgs.lib.optional (pkgs.lib.versionOlder gstreamer.version "1.28") gst-vaapi;
  };

  copyFonts = {
    # Set to true to copy fonts on activation even when the upstream module is available.
    # enable = true;

    # The font packages to copy. If `null`, it refers to `config.fonts.packages`.
    fontPackages = null;

    # Where to copy the font packages to.
    relativeTargetDir = ".local/share/fonts/nix-onlyoffice";
  };
};
```

OnlyOffice uses the [GStreamer plugins](https://wiki.nixos.org/wiki/GStreamer#Troubleshooting) for integrated video playback. `xdgOpenUsePortal` fixes [NixOS/nixpkgs#160923](https://github.com/NixOS/nixpkgs/issues/160923), which can cause links to open in the wrong application. You may also have to set the proper associations:

```nix
 environment.variables.BROWSER = "firefox";

xdg.mime.defaultApplications =
  let
    internet = [ "firefox.desktop" ];

    forEach =
      types: apps:
      builtins.listToAttrs (
        map (type: {
          name = type;
          value = apps;
        }) types
      );
  in
  forEach [
    # For some reason, `xdg-open` ignores `$BROWSER`, so we have to set this instead.
    "x-scheme-handler/http"
    "x-scheme-handler/https"
    "x-scheme-handler/about"
    "x-scheme-handler/unknown"
    "text/html"
    "application/xhtml+xml"
  ] internet;
```

If you have [Nix Home Utils](https://github.com/JakeHPark/nix-home-utils), you can also conveniently set:

```nix
{
  nix-home-utils.onlyOffice.settings = {
    # For example:
    General.UITheme = "theme-night";
    General.maximized = true;
    General.savePath = "${config.home.homeDirectory}/Desktop";
  };
}
```
