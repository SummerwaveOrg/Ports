# aria2c

**上游：** [aria2/aria2](https://github.com/aria2/aria2) —— 多协议命令行下载器（HTTP/FTP/BitTorrent）。
**命令：** `aria2c`（`bin_name: "aria2c"`，与二进制同名；**包名也用 `aria2c`**）。
**为什么自建：** 上游从 1.36.0 起不再发布 macOS 产物；1.35.0 的 `osx-darwin.tar.bz2` 是 2022 年的 x86_64，不能当 arm64 用。

## 包名为什么不是 `aria2`

索引里有一条硬规则（infosource `60e8376`「Name every package after the command the user types」）：
**包名 = 用户在终端敲的命令名**，46 个包的 `bin_name` 全部等于包名。安装目录是
`bin/<bin_name>@<版本>/`，两者不一致会让 `wave list` 显示错名字、`wave uninstall <包名>`
报「未安装」、link 系命令找不到版本。

所以这里跟 Homebrew / MacPorts 的 `aria2` 叫法不同 —— 它们可以在 formula 里另指
二进制名，MacWave 不能。`wave search aria2` 仍能命中，因为搜索是子串匹配。

## 产物

| 架构 | 产物（Bottle 资产） | 大小 | sha256 |
| --- | --- | --- | --- |
| arm64 | `aria2c@1.37.0.macos-arm64.tar.bz2` | 1,007,172 B | `c7c231f34e3b642990b5122dc5b945a6f707018952e62c42f0ab9c3ad4d59f55` |
| amd64 | `aria2c@1.37.0.macos-amd64.tar.bz2` | 1,117,324 B | `2484bc8bd6ff567b7075dcccdfff447f5f2e98750ee49ac577a7cb75aadcd477` |

归档里仍是一个可执行文件（binary 安装形态），区别在于它**动态链接 SeaLane deps**。
2026-12-24 按「功能完整」重编，索引记录里的 `deps:` 是：

```
libssh2@1.11.1   → SFTP（自身依赖 openssl@3.6.5 + libzlib@1.3.2）
libexpat@2.11.0  → Metalink
c-ares@1.34.9    → 异步 DNS
libsqlite@3.55.0 → --load-cookies 的 SQLite 数据库
libzlib@1.3.2    → zlib（gzip 内容编码）
```

TLS 仍走 Apple Secure Transport（`--with-appletls`，不引 openssl），摘要走 CommonCrypto
（不引 nettle/gcrypt/gmp）。

## 怎么编的

见 `build.sh`：aria2 源码取上游 tag；依赖从 `SummerwaveOrg/Bottle` 取（sha256 锁死），
按运行时布局解到 `<stage>/Shore/<dep>/<version>/`，用 pkg-config 指给 configure，
编完 `relocate_rpath.py` 把引用改成 `@loader_path/../../<dep>/<version>/lib/…`。
`libexpat` / `libzlib` 的载荷只留了 dylib，编译期头文件（`expat.h` / `zlib.h`）
从同版本上游源码包取（只是构建输入，不进索引）。

## 索引记录

`SeaLane/aria2c/`：

```
_aria2c@common
kind: "pkg"
bin_name: "aria2c"
des: "aria2 - The ultra fast download utility"
hom: "https://aria2.github.io/"
lic: "GPL-2.0-or-later"
aut: "Tatsuhiro Tsujikawa"
aliases: "aria2"

_aria2c@1.37.0.macos-<arch>
sha256: "<上表>"
file: "aria2c@1.37.0.macos-<arch>.tar.bz2"
url: "https://github.com/MacWaveOrg/Ports/releases/download/aria2c/aria2c-<arch>"
deps: "libssh2@1.11.1"
deps: "libexpat@2.11.0"
deps: "c-ares@1.34.9"
deps: "libsqlite@3.55.0"
deps: "libzlib@1.3.2"
relocated: "loader_path"
min_os: "15.0"      ← arm64；amd64 是 12.0（build-env 地板）
```
