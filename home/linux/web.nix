# PHP 与 JS/TS 开发（Linux）
#
# - PHP 8.4 + Composer。xdebug 默认关闭，需要时：XDEBUG_MODE=debug php ...
# - Node：nixpkgs 的 LTS 只是兜底（fnm 里显示为 "system"）；项目里有
#   .nvmrc / .node-version 时 fnm 会自动切换（见 shell.nix 的 fnm env --use-on-cd）
# - pnpm 来自 nixpkgs；项目 package.json 里写了 packageManager 时，pnpm 会自动
#   切换到那个版本
{ pkgs, ... }:
let
  php = pkgs.php84.buildEnv {
    extensions = { enabled, all }: enabled ++ (with all; [ redis xdebug ]);
    extraConfig = ''
      memory_limit = 1G
      ; 必须加引号：不加引号的 off 会被 ini 解析成空字符串
      xdebug.mode = "off"
    '';
  };
in
{
  home.packages = [
    php
    php.packages.composer

    pkgs.nodejs
    pkgs.pnpm
  ];

  # composer global require 装的命令（laravel 安装器等）
  home.sessionPath = [ "$HOME/.config/composer/vendor/bin" ];
}
