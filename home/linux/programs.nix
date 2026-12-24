{ pkgs, lib, nixpkgs-unstable, ... }:
let
  pkgs-unstable = import nixpkgs-unstable {
    system = pkgs.stdenv.hostPlatform.system;
    config.allowUnfree = true;
  };
  # 必须和系统同一个 nixpkgs：VS Code C# 扩展 / Mason 的 roslyn 经 nix-ld（系统 glibc）运行，
  # 若 SDK 来自 unstable（更新的 glibc），加载 libcoreclr.so 会报 GLIBC_2.xx not found
  dotnet = pkgs.dotnet-sdk_10;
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
    btop

    # 编辑器（macOS 上由 Homebrew 提供）
    neovim
    helix

    # Nix 工具
    alejandra
    deadnix
    statix

    # 归档
    zip
    unzip
    p7zip

    # C/C++ 工具链
    # gcc 与 clang 都提供 cc/c++/cpp 等（两者 priority 都是 10），提高 gcc 优先级让它们仍指向 gcc
    (lib.hiPrio gcc)
    gdb
    gnumake
    cmake
    ninja
    clang-tools
    clang

    rustup
    fastfetch

    uv
    pixi
    (pkgs-unstable.callPackage ../../pkgs/bun.nix { })
    fnm

    pkgs-unstable.typst
    pkgs-unstable.zig
    dotnet
    pkgs-unstable.dioxus-cli
    pkgs-unstable.lldb
    (lib.hiPrio pkgs-unstable.rust-analyzer)

    pkgs-unstable.pprof

    pkgs-unstable.just-lsp
    pkgs-unstable.claude-code
  ];

  programs = {
    bat = {
      enable = true;
      config.pager = "less -FR";
    };

    # 安装 OpenJDK 并设置 JAVA_HOME
    java = {
      enable = true;
      package = pkgs.jdk;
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
