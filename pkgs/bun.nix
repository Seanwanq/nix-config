# 临时覆盖：nixpkgs 尚未合并 bun 1.5.0（NixOS/nixpkgs#605617）
# unstable 的 bun 达到该版本后会自动用回上游，届时可删除本文件
{ lib, bun, fetchurl }:
let
  version = "1.5.0";
  fetchBun = asset: hash:
    fetchurl {
      url = "https://github.com/oven-sh/bun/releases/download/bun-v${version}/${asset}.zip";
      inherit hash;
    };
in
  if lib.versionAtLeast bun.version version
  then bun
  else
    bun.overrideAttrs (prev: {
      inherit version;
      # src 由 passthru.sources 决定，下面已一并覆盖，故关闭“只改 version”的警告
      __intentionallyOverridingVersion = true;
      passthru = prev.passthru // {
        sources = {
          aarch64-darwin = fetchBun "bun-darwin-aarch64" "sha256-8ZTCyXwYzzseVbW+hrzG8x2PthThltomaYbfRAJ+bmc=";
          aarch64-linux = fetchBun "bun-linux-aarch64" "sha256-JPAjC8twdHz0iSAZeiK6TgV9Z2NjgaOnZLanf3Bi8Vk=";
          x86_64-linux = fetchBun "bun-linux-x64-baseline" "sha256-leV+7L4V1FcLA1O60Onu4zZWyKTlM67oZ3ga2+LacB0=";
        };
      };
    })
