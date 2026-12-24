{ pkgs, lib, nixpkgs-unstable, ... }:
let
  pkgs-unstable = import nixpkgs-unstable {
    system = pkgs.system;
    config.allowUnfree = true;
  };
  dotnet = pkgs-unstable.dotnet-sdk_10;
in
{
  # 让 Mason / dotnet tool 装的 .NET 程序（roslyn、csharpier、fantomas）找到运行时
  home.sessionVariables.DOTNET_ROOT = "${dotnet}/share/dotnet";

  home.packages = with pkgs; [
    # 基础工具
    fd
    ripgrep
    jq
    just
    gh
    curl
    wget

    # Nix 工具
    alejandra
    deadnix
    statix

    # 归档
    zip
    unzip
    p7zip

    rustup
    fastfetch

    uv
    pixi
    (pkgs-unstable.callPackage ../../pkgs/bun.nix { })
    fnm
    cmake
    ninja

    pkgs-unstable.typst

    localsend
    pkgs-unstable.mos
    dotnet
    pkgs-unstable.dioxus-cli
    pkgs-unstable.lldb
    (lib.hiPrio pkgs-unstable.rust-analyzer)

    nerd-fonts.jetbrains-mono
    nerd-fonts.meslo-lg

    xcodes

    pkgs-unstable.pprof

  ];

  programs = {
    bat = {
      enable = true;
      config.pager = "less -FR";
    };

    eza.enable = true;
    jq.enable = true;

    yazi = {
      enable = true;
      enableZshIntegration = true;
      shellWrapperName = "yy";

      settings = {
        mgr = {
          show_hidden = true;
          sort_by = "natural";
          sort_dir_first = true;
        };
        preview = {
          tab_size = 2;
        };
      };
    };
  };
}
