# WSL 专用的 Home Manager 设置
{ config, lib, pkgs, ... }:
let
  # op-ssh-sign-wsl.exe 只会签名，不会验证（git log --show-signature 会显示 U）。
  # 签名交给 1Password，find-principals / verify 交给 ssh-keygen。
  opSshSign = "/mnt/c/Users/siyuan.wang.NDS/AppData/Local/Microsoft/WindowsApps/op-ssh-sign-wsl.exe";
  gitSshProgram = pkgs.writeShellScript "git-ssh-sign" ''
    for arg in "$@"; do
      if [ "$arg" = sign ]; then exec ${opSshSign} "$@"; fi
    done
    exec ${pkgs.openssh}/bin/ssh-keygen "$@"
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
  # 使用 Windows 侧的 ssh（1Password SSH agent），WSL 内无需另配密钥。
  # ssh.exe 读取的是 Windows 的 %USERPROFILE%\.ssh\config，
  # 所以 github-playipp 和 ssh.dev.azure.com 的 Host 设置在这里同样生效。
  programs.zsh.shellAliases = {
    ssh = "ssh.exe";
    ssh-add = "ssh-add.exe";
  };

  programs.git.settings = {
    core.sshCommand = "ssh.exe";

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
