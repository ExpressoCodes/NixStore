{
  config,
  lib,
  pkgs,
  inputs ? { },
  ...
}:

let
  cfg = config.programs.nixstore;
  inherit (lib)
    mkEnableOption
    mkIf
    mkOption
    types
    ;

  # ── packages.json ────────────────────────────────────────────────────────────

  # The package list lives in the user's own flake, so `nix flake update` never
  # touches it. Until it exists (first rebuild), fall back to initialPackages;
  # the activation script below then creates it with the same contents.
  fileExists = cfg.packagesFile != null && builtins.pathExists cfg.packagesFile;
  installed = if fileExists then lib.importJSON cfg.packagesFile else cfg.initialPackages;

  initialFile = pkgs.writeText "nixstore-packages.json" (builtins.toJSON cfg.initialPackages + "\n");

in
{
  options.programs.nixstore = {
    enable = mkEnableOption "NixStore, a TUI to search, install and remove packages";

    package = mkOption {
      type = types.package;
      default = pkgs.callPackage ./package.nix { };
      defaultText = lib.literalExpression "nixstore from this flake";
      description = "The NixStore package.";
    };

    flake = mkOption {
      type = types.str;
      default = "/etc/nixos";
      description = "Directory of the system flake NixStore edits and rebuilds.";
    };

    packagesFile = mkOption {
      type = types.nullOr types.path;
      default = null;
      example = lib.literalExpression "./packages.json";
      description = ''
        JSON list of nixpkgs attribute names (e.g. `[ "git" "kdePackages.dolphin" ]`)
        that is added to `environment.systemPackages`. This is the file NixStore
        edits; it must live at `packagesFilePath` on disk. It may not exist yet:
        the first rebuild creates it from `initialPackages`.
      '';
    };

    packagesFilePath = mkOption {
      type = types.str;
      default = "${cfg.flake}/packages.json";
      defaultText = lib.literalExpression ''"''${config.programs.nixstore.flake}/packages.json"'';
      description = "Path of `packagesFile` on disk, which NixStore reads and rewrites.";
    };

    initialPackages = mkOption {
      type = types.listOf types.str;
      default = [ ];
      example = [
        "git"
        "firefox"
      ];
      description = ''
        Contents for `packagesFilePath` when it does not exist yet. Only used to
        create the file; once it exists it is never overwritten.
      '';
    };

    terminalCommand = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = lib.literalExpression ''"''${pkgs.kitty}/bin/kitty --class nixstore --title NixStore"'';
      description = ''
        Command that opens a terminal running the program appended to it; used by
        the desktop entry.

        null uses the bundled `nixstore-launch` helper, which opens the program in
        the first terminal it finds that can report the `nixstore` app id (kitty,
        foot, ghostty, alacritty, wezterm, gnome-terminal, xfce4-terminal, urxvt,
        xterm, st). The window then carries that app id, so it groups with the
        desktop entry: the entry keeps the NixStore icon while running and can be
        pinned to a dock like any other application, instead of inheriting the
        terminal's icon. Terminals that cannot set the app id, such as konsole,
        and the `x-terminal-emulator` fallback still launch, but show the
        terminal's icon.

        Set this to choose the terminal yourself. Pass a matching class/app-id
        (`--class nixstore`, or `--app-id=nixstore` for foot/ghostty) to keep the
        NixStore icon. At runtime `NIXSTORE_TERMINAL` overrides both this option
        and the helper.
      '';
    };

    modulesFile = mkOption {
      type = types.nullOr types.path;
      default = null;
      example = lib.literalExpression "./modules.json";
      description = ''
        Path to a JSON file that lists the NixOS modules and program-options
        managed by NixStore.  Each entry is keyed by a module name and carries
        at minimum `type` ("flake-module" or "program-option") and `enabled`.

        Flake-module entries import `inputs.<input>.nixosModules.default` when
        enabled.  Program-option entries set `<option> = true` (plus any
        `extras`) when enabled.

        When the file does not exist the module behaves as if it contained an
        empty object — no extra imports or options are set and evaluation does
        not fail.
      '';
    };

    flakeFile = mkOption {
      type = types.nullOr types.path;
      default = null;
      example = lib.literalExpression "./flake.nix";
      description = ''
        Path to the flake.nix file where NixStore will add and remove flake
        input entries.  This is informational: the Python app reads the
        rendered path from config to know which file to string-patch.
      '';
    };

    dotfilesDir = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = "/home/alice/dotfiles";
      description = ''
        Absolute path to your dotfiles repository. When set, System Update
        will sync dotfiles home-config and /etc/nixos templates before
        rebuilding. Leave null to skip dotfiles sync.
      '';
    };
  };

  config = lib.mkMerge [
    # ── core nixstore config ────────────────────────────────────────────────
    (mkIf cfg.enable {
      warnings = lib.optional (cfg.packagesFile == null) ''
        programs.nixstore.packagesFile is not set, so packages added with NixStore are
        written to ${cfg.packagesFilePath} but never installed. Set it to e.g. ./packages.json.
      '';

      environment.systemPackages = [
        (cfg.package.override {
          inherit (cfg) flake terminalCommand;
          packagesFile = cfg.packagesFilePath;
          dotfilesDir = cfg.dotfilesDir;
        })
      ]
      ++ lib.optionals (cfg.packagesFile != null) (
        map (name: lib.getAttrFromPath (lib.splitString "." name) pkgs) installed
      );

      # First-time setup: create the package list if it is missing. Never overwrites.
      system.activationScripts.nixstore-packages = ''
        if [ ! -e ${lib.escapeShellArg cfg.packagesFilePath} ]; then
          if install -D -m 644 ${initialFile} ${lib.escapeShellArg cfg.packagesFilePath}; then
            echo "nixstore: created ${cfg.packagesFilePath}"
          else
            echo "nixstore: could not create ${cfg.packagesFilePath}" >&2
          fi
        fi
      '';
    })

  ];
}
