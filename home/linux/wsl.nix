# WSL 专用的 Home Manager 设置
{ config, lib, pkgs, ... }:
let
  # 两种 1Password 来源：
  # - 在这台 PC 上直接用 WSL：走 Windows 的 1Password（ssh.exe / op-ssh-sign-wsl.exe），弹窗在 PC 上。
  # - 从笔记本 ssh 进来并转发了 agent（ForwardAgent）：走转发过来的笔记本 1Password，
  #   弹窗在笔记本上。判断依据是 SSH_AUTH_SOCK 指向一个能连上的 agent。
  # ssh-add -l 的退出码：0 有 key，1 没有 key，2 连不上 agent。
  forwardedAgent = ''
    forwarded_agent() {
      [ -n "''${SSH_AUTH_SOCK:-}" ] && [ -S "$SSH_AUTH_SOCK" ] || return 1
      ${pkgs.openssh}/bin/ssh-add -l >/dev/null 2>&1
      [ $? -ne 2 ]
    }
  '';

  # op-ssh-sign-wsl.exe 只会签名，不会验证（git log --show-signature 会显示 U）。
  # 签名交给 1Password，find-principals / verify 交给 ssh-keygen。
  opSshSign = "/mnt/c/Users/siyuan.wang.NDS/AppData/Local/Microsoft/WindowsApps/op-ssh-sign-wsl.exe";
  gitSshProgram = pkgs.writeShellScript "git-ssh-sign" ''
    ${forwardedAgent}
    for arg in "$@"; do
      if [ "$arg" = sign ]; then
        if forwarded_agent; then exec ${pkgs.openssh}/bin/ssh-keygen "$@"; fi
        exec ${opSshSign} "$@"
      fi
    done
    exec ${pkgs.openssh}/bin/ssh-keygen "$@"
  '';

  # ssh / ssh-add：有转发的 agent 用 Linux 版（读 ~/.ssh/config），否则用 Windows 版
  # （读 %USERPROFILE%\.ssh\config）。两边的 Host 设置保持一致。
  sshAuto = name: pkgs.writeShellScript "${name}-auto" ''
    ${forwardedAgent}
    if forwarded_agent; then exec ${pkgs.openssh}/bin/${name} "$@"; fi
    exec ${name}.exe "$@"
  '';

  # 给 Windows 本体的 git 用。Windows sshd 不支持 agent 转发，所以笔记本连 Windows 时
  # 经过 WSL 跳一次（ProxyCommand ssh nixos-wsl nc 127.0.0.1 22），转发的 agent 落在
  # 这台 WSL 的 ~/.ssh/agent/ 下。Windows 侧的 ~/.config/git/ssh-auto.sh 和
  # ssh-sign-auto.sh 在 SSH 会话里用 wsl.exe 调这个脚本，用那个 agent 跑 ssh / ssh-keygen。
  laptopAgent = pkgs.writeShellScriptBin "laptop-agent" ''
    # 从 Windows 的 git sh 调进来时 PATH 不可靠
    export PATH=${lib.makeBinPath [ pkgs.coreutils pkgs.openssh ]}
    sock=""
    for s in $(ls -t "$HOME"/.ssh/agent/s.* 2>/dev/null); do
      [ -S "$s" ] || continue
      SSH_AUTH_SOCK=$s ${pkgs.openssh}/bin/ssh-add -l >/dev/null 2>&1
      if [ $? -ne 2 ]; then sock=$s; break; fi
    done
    if [ -z "$sock" ]; then
      echo "laptop-agent: no forwarded agent in ~/.ssh/agent; connect through nixos-wsl with ForwardAgent" >&2
      exit 255
    fi
    export SSH_AUTH_SOCK=$sock

    cmd=$1; shift
    case $cmd in
      ssh|ssh-keygen|ssh-add) ;;
      *) echo "laptop-agent: unsupported command: $cmd" >&2; exit 2 ;;
    esac
    # git 传来的是 Windows 路径（签名的临时文件），换成 /mnt/<盘符>/...
    for a in "$@"; do
      case $a in
        [A-Za-z]:[\\/]*)
          d=$(printf %s "$a" | cut -c1 | tr A-Z a-z)
          a="/mnt/$d$(printf %s "''${a#??}" | tr '\\' /)" ;;
      esac
      set -- "$@" "$a"; shift
    done
    exec ${pkgs.openssh}/bin/$cmd "$@"
  '';

  # 1Password SSH agent 提供的两把公钥（私钥只在 1Password 里）
  personalKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIN8ur45YJC74iBp83upb4HuoFDfGXzgP88uF9LXmtHTB"; # GitHub 2025
  workKey = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQDXor6P4y8XXlCpC0+vUAOdAvsUoDJCTvyGSWIrtISKeWhf86fKRyBboHIAeRcFBSjzMOMZL+rWmHU/j9z++uwbZ9iWKS+OR3gAl58tDhN8j890wYISH2H6y0VVprVF2Umt8Gvd5y4tICpwY8+zOMES/xKPp+pyhAdAWMqtDTJ0WuZT3ij0snFM5KHva2AjnR7JkU0MMNn6tX/0ceM0eTDN7xFlCuRZR7vOlSFT+pYcD9zqNuJoMg8DvmglstvkBezZptF+ssMpZT3l8o/bnG2BCUSHBPWf5D2QWx0MXKFWs/qBUxI5RWG6WA2ubNPiJ+2op+epB7FYM94k3vV4RAELhiBvUzbkhQ5c99usGCINvXxOyrG6sQpMIgn+YJHhq7mSizERhaOhfb8gBK1Td9acx1ALMNvQiRUvfmq6sqdGd/FGYeNiYZNMaLyGLGFGtlG7KUTyoGLlWBKkaJIGy8Tk4bgPfsm5/ceuJehbXi30sMyZX6TV7GkOt+ZMKV42LerW6NGkFDWCvJTYHfMgpUSXVQMsK+N1RBnvw8MyOUNP+ubx8n1ba5e5T3Q8WxWrfbTHvHjCU05yBduqdD/9Jy3Nzi81k3SJtPLdlq7gmXNqw+yo60HVJAWmjvxidrkA6tMc1KQ2RUyRg9DrkSaqZadk7vYd0+yjn+xarV5w8iBh3Q=="; # Azure DevOps 2027

  # ADO 用 pads4.com，和 PR 合并时服务器端的身份一致
  adoEmail = "siyuan.wang@pads4.com";
  playippEmail = "siyuan.wang@playipp.com";

  # 工作 remote → 用哪个邮箱。两者都用 Azure DevOps 2027 key 签名。
  # 注意 glob 里的 ** 只有紧挨着 / 才能跨目录，所以写 :v3/** 而不是 :**
  workRemotes = {
    # Azure DevOps 全部
    "git@ssh.dev.azure.com:v3/**" = adoEmail;
    "https://dev.azure.com/**" = adoEmail;
    "https://*@dev.azure.com/**" = adoEmail;
    # GitHub PLAYipp 组织（工作账号 siyuan-wang-playipp）
    "git@github.com:PLAYipp/**" = playippEmail;
    "git@github.com:playipp/**" = playippEmail;
    "git@github-playipp:PLAYipp/**" = playippEmail;
    "https://github.com/PLAYipp/**" = playippEmail;
    "https://github.com/playipp/**" = playippEmail;
  };
in
{
  # 默认使用 Windows 侧的 ssh（1Password SSH agent），WSL 内无需另配密钥。
  # ssh.exe 读取的是 Windows 的 %USERPROFILE%\.ssh\config。
  programs.zsh.shellAliases = {
    ssh = "${sshAuto "ssh"}";
    ssh-add = "${sshAuto "ssh-add"}";
  };

  # 转发 agent 时用的 Linux ssh 配置，和 Windows 的 ~/.ssh/config 对应：
  # 每个 Host 只提供对应的那把 key（IdentitiesOnly + 公钥文件，私钥在 agent 里）。
  # ADO 在第一把 key 失败后会拒绝后面所有 key，所以必须限定。
  programs.ssh = {
    enable = true;
    enableDefaultConfig = false;
    matchBlocks = {
      "github.com" = {
        identityFile = "~/.ssh/github-personal.pub";
        identitiesOnly = true;
      };
      "github-playipp" = {
        hostname = "github.com";
        identityFile = "~/.ssh/work.pub";
        identitiesOnly = true;
      };
      "ssh.dev.azure.com" = {
        user = "git";
        identityFile = "~/.ssh/work.pub";
        identitiesOnly = true;
        # ADO 还不支持后量子密钥交换，OpenSSH 10 每次连接都会警告，git fetch/push 也会刷屏
        extraOptions.WarnWeakCrypto = "no-pq-kex";
      };
      # 预置 GitHub / ADO 的主机公钥（只读），新主机仍记到可写的 known_hosts
      "*".userKnownHostsFile = "~/.ssh/known_hosts ~/.ssh/known_hosts.nix";
    };
  };
  # laptop-agent：见上；netcat：笔记本 ProxyCommand 里的 nc 127.0.0.1 22
  home.packages = [ laptopAgent pkgs.netcat ];

  home.file = {
    ".ssh/github-personal.pub".text = "${personalKey}\n";
    ".ssh/work.pub".text = "${workKey}\n";
    # 和 Windows known_hosts 中的条目一致（GitHub / Microsoft 公布的主机 key）
    ".ssh/known_hosts.nix".text = ''
      github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl
      github.com ecdsa-sha2-nistp256 AAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTYAAABBBEmKSENjQEezOmxkZMy7opKgwFB9nkt5YRrYMjNuG5N87uRgg6CLrbo5wAdT/y6v0mKV0U2w0WZ2YB/++Tpockg=
      github.com ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABgQCj7ndNxQowgcQnjshcLrqPEiiphnt+VTTvDP6mHBL9j1aNUkY4Ue1gvwnGLVlOhGeYrnZaMgRK6+PKCUXaDbC7qtbW8gIkhL7aGCsOr/C56SJMy/BCZfxd1nWzAOxSDPgVsmerOBYfNqltV9/hWCqBywINIR+5dIg6JTJ72pcEpEjcYgXkE2YEFXV1JHnsKgbLWNlhScqb2UmyRkQyytRLtL+38TGxkxCflmO+5Z8CSSNY7GidjMIZ7Q4zMjA2n1nGrlTDkzwDCsw+wqFPGQA179cnfGWOWRVruj16z6XyvxvjJwbz0wQZ75XK5tKSb7FNyeIEs4TT4jk+S4dhPeAUC5y+bDYirYgM4GC7uEnztnZyaVWQ7B381AK4Qdrwt51ZqExKbQpTUNn+EjqoTwvqNj4kqx5QUCI0ThS/YkOxJCXmPUWZbhjpCg56i+2aB6CmK2JGhn57K5mj0MNdBXA4/WnwH6XoPWJzK5Nyu2zB3nAZp+S5hpQs+p1vN1/wsjk=
      ssh.dev.azure.com ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQC7Hr1oTWqNqOlzGJOfGJ4NakVyIzf1rXYd4d7wo6jBlkLvCA4odBlL0mDUyZ0/QUfTTqeu+tm22gOsv+VrVTMk6vwRU75gY/y9ut5Mb3bR5BV58dKXyq9A9UeB5Cakehn5Zgm6x1mKoVyf+FFn26iYqXJRgzIZZcZ5V6hrE0Qg39kZm4az48o0AUbf6Sp4SLdvnuMa2sVNwHBboS7EJkm57XQPVU3/QpyNLHbWDdzwtrlS+ez30S3AdYhLKEOxAG8weOnyrtLJAUen9mTkol8oII1edf7mWWbWVf0nBmly21+nZcmCTISQBtdcyPaEno7fFQMDD26/s0lfKob4Kw8H
    '';
  };

  programs.git.settings = {
    core.sshCommand = "${sshAuto "ssh"}";
    # 脚本名不叫 ssh，git 猜不出类型；明确告诉它是 OpenSSH
    ssh.variant = "ssh";

    # PLAYipp 仓库走 github-playipp 别名（工作账号 siyuan-wang-playipp 的 key）
    url."git@github-playipp:PLAYipp/".insteadOf = [
      "git@github.com:PLAYipp/"
      "git@github.com:playipp/"
    ];

    # 用 1Password 签名所有 commit；默认是个人身份（GitHub 2025）
    gpg.format = "ssh";
    gpg.ssh.program = "${gitSshProgram}";
    gpg.ssh.allowedSignersFile = "${config.xdg.configHome}/git/allowed_signers";
    commit.gpgsign = true;
    user.signingKey = "key::${personalKey}";
  };

  # 工作仓库按 remote URL 自动切换到工作身份和 Azure DevOps 2027 key
  programs.git.includes = lib.mapAttrsToList (url: email: {
    condition = "hasconfig:remote.*.url:${url}";
    contents.user = {
      name = "Siyuan Wang";
      inherit email;
      signingKey = "key::${workKey}";
    };
  }) workRemotes;

  # 本地验证签名用（git log --show-signature）
  xdg.configFile."git/allowed_signers".text = ''
    seanwang313@outlook.com ${personalKey}
    ${adoEmail},siyuan.wang@nds.eu ${workKey}
    ${playippEmail} ${workKey}
  '';
}
