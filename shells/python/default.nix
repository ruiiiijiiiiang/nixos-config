{ pkgs }:
pkgs.mkShell {
  packages = with pkgs; [
    python314Packages.conda
    python314Packages.debugpy
    pyright
    ruff
  ];

  shellHook = ''
    exec fish -l
    echo "🐍  Python Dev Env Loaded"
  '';
}
