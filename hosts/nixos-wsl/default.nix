# NixOS on WSL2（NixOS-WSL），图形程序通过 WSLg 显示，GPU 走 Windows 驱动
{ pkgs, inputs, username, ... }:
{
  imports = [
    inputs.nixos-wsl.nixosModules.default
    ../../modules/nixos.nix
  ];

  wsl = {
    enable = true;
    defaultUser = username;
    # 使用 Windows 宿主机的 GPU 驱动（Mesa d3d12），为 WSLg 中的程序提供硬件加速
    useWindowsDriver = true;
    # 在 Windows 开始菜单中生成 GUI 程序的快捷方式
    startMenuLaunchers = true;
    # 每次启动都重新注册运行 .exe 的 binfmt（WSLInterop）。binfmt_misc 是整个 WSL
    # 虚拟机共享的，某个发行版停止时 systemd 可能把它注销，之后 ssh.exe 等会报
    # "Exec format error"（例如安装脚本里 wsl --terminate 之后）。
    interop.register = true;
  };

  # Mesa 的 d3d12 驱动在运行时 dlopen libd3d12.so，需要能在这里找到（WSLg 中所有图形程序）
  environment.sessionVariables.LD_LIBRARY_PATH = [ "/run/opengl-driver/lib" ];

  nixpkgs.hostPlatform = "x86_64-linux";
  networking.hostName = "nixos-wsl";

  # SSH（仅密钥登录），给另一台电脑的 VS Code Remote-SSH 直接连进来。
  # 端口 2222：Windows 自带的 sshd 占着 22，mirrored 网络下两边会冲突。
  # 还需要 Windows 侧：.wslconfig 里 networkingMode=mirrored、
  # instanceIdleTimeout=-1，以及 Hyper-V 防火墙放行 TCP 2222。
  services.openssh = {
    enable = true;
    ports = [ 2222 ];
    settings = {
      PermitRootLogin = "no";
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      AllowUsers = [ username ];
    };
  };

  # Docker（WSL 内原生运行，不依赖 Windows 的 Docker Desktop）
  virtualisation.docker.enable = true;
  users.users.${username}.extraGroups = [ "docker" ];

  # WSLg 中的图形程序需要字体
  fonts.packages = with pkgs; [
    noto-fonts
    noto-fonts-cjk-sans
    noto-fonts-color-emoji
    nerd-fonts.jetbrains-mono
  ];

  system.stateVersion = "26.05";
}
