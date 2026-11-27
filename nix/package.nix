{
  lib,
  python3Packages,
  libnotify,

  # Optional overrides (the NixOS module sets these):
  # Command that runs a program in a terminal window, e.g.
  # "kitty --class nixstore --title NixStore". null uses the bundled
  # nixstore-launch helper, which opens a terminal tagged with the nixstore app
  # id so the window keeps the NixStore icon instead of the terminal's.
  terminalCommand ? null,
  # Defaults baked into the wrapper; NIXSTORE_FLAKE / NIXSTORE_PACKAGES_FILE
  # in the environment still take precedence.
  flake ? null,
  packagesFile ? null,
  dotfilesDir ? null,
}:

python3Packages.buildPythonApplication {
  pname = "nixstore";
  version = "0.1.0";
  pyproject = true;

  src = lib.fileset.toSource {
    root = ../.;
    fileset = lib.fileset.unions [
      ../pyproject.toml
      ../README.md
      ../nixstore
      ../tests
      ../data
    ];
  };

  build-system = [ python3Packages.hatchling ];
  dependencies = [ python3Packages.textual ];
  nativeCheckInputs = [ python3Packages.pytestCheckHook ];

  makeWrapperArgs =
    [
      "--prefix" "PATH" ":" (lib.makeBinPath [ libnotify ])
      "--set" "NIXSTORE_UPDATE_SCRIPT" "${placeholder "out"}/share/nixstore/update.sh"
    ]
    ++ lib.optionals (flake != null) [ "--set-default" "NIXSTORE_FLAKE" flake ]
    ++ lib.optionals (packagesFile != null) [ "--set-default" "NIXSTORE_PACKAGES_FILE" packagesFile ]
    ++ lib.optionals (dotfilesDir != null) [ "--set-default" "NIXSTORE_DOTFILES" dotfilesDir ];

  postInstall =
    ''
      install -Dm644 data/nixstore.desktop $out/share/applications/nixstore.desktop
      install -Dm755 data/nixstore-launch $out/bin/nixstore-launch
      install -Dm755 data/update.sh $out/share/nixstore/update.sh
      # Bundled home-config self-heal/merge engine + classification manifest.
      # update.sh sources these from its own $out/share/nixstore/ directory.
      install -Dm644 data/home-sync.sh $out/share/nixstore/home-sync.sh
      install -Dm644 data/dotfiles-manifest $out/share/nixstore/dotfiles-manifest
      for icon in data/icons/hicolor/*/apps/nixstore.png; do
        install -Dm644 "$icon" "$out/share/icons/''${icon#data/icons/}"
      done
    ''
    + (
      # Terminal=false in both cases: the launcher or the configured command
      # supplies its own terminal window, which a Terminal=true entry would
      # replace with the desktop's default terminal (and its icon).
      if terminalCommand == null then
        ''
          substituteInPlace $out/share/applications/nixstore.desktop \
            --replace-fail "Exec=nixstore" "Exec=$out/bin/nixstore-launch"
        ''
      else
        ''
          substituteInPlace $out/share/applications/nixstore.desktop \
            --replace-fail "Exec=nixstore" "Exec=${terminalCommand} $out/bin/nixstore"
        ''
    );

  meta = {
    description = "Search, install and remove NixOS packages from a TUI";
    homepage = "https://github.com/ExpressoCodes/NixStore";
    license = lib.licenses.mit;
    mainProgram = "nixstore";
    platforms = lib.platforms.linux;
  };
}
