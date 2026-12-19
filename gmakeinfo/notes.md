# gmakeinfo (GNU Texinfo) 7.3

- 上游：<https://www.gnu.org/software/texinfo/>
- 源码：`https://mirrors.aliyun.com/gnu/texinfo/texinfo-7.3.tar.xz`
  （sha256 `51f74eb0f51cfa9873b85264dfdd5d46e8957ec95b88f0fb762f63d9e164c72e`，2026-12-19 实测）
- 许可：GPL-3.0-or-later
- 产物：`gmakeinfo@7.3.macos-<arch>.tar.bz2`，整树
- 依赖：`ncurses@6.6`（`ginfo` 需要 `libtinfo.6.dylib`）

## 为什么自建

上游只发源码；conda-forge 的包是多二进制 GNU 项目，带 perl XS 模块（绑定 perl
5.32），而且直接改名会把系统同名命令改道（`info` 等）。按仓库的 GNU 约定，用
`--program-prefix=g --disable-nls` 现编，所有命令都带 g 前缀：

```
gmakeinfo gtexi2any gtexi2dvi gtexi2pdf gpdftexi2dvi
ginfo ginstall-info gtexindex gpod2texi
```

## 构建要点

- `--disable-nls`：不要 gettext / libintl，产物不依赖 libiconv。
- `--disable-perl-xs`：texi2any 是纯 Perl 脚本，关掉 XS 后不绑定 perl ABI；系统
  自带的 perl 5.34 或 Summerwave 的 perl 5.44 都能跑，不需要 perl 依赖。
- `ginfo` 链接 `ncurses@6.6`（不链系统 `/usr/lib/libncurses.5.4.dylib`）：
  构建时用 `-I/-L` 指向暂存的 ncurses 树，并靠临时 `LC_RPATH` 让构建期的
  `makedoc` 跑起来；`mw_relocate_stage` 会把 `@rpath` 引用改写成 `@loader_path`
  并删掉临时 `LC_RPATH`。
- x86_64 在 arm64 构建机上交叉编：`--host=x86_64-apple-darwin`，构建期工具
  （makedoc）要靠 Rosetta 跑。
- 源码里烤进去的 datadir（`/opt/macwave/Shore/gmakeinfo/7.3/share/texi2any`）
  就是安装后的最终路径，不需要事后替换。

## 已知限制

- 只有 macOS 两个架构（源码编需要 macOS 构建环境）；Linux 暂未提供。
- `gtexi2pdf` / `gtexi2dvi` 需要外部的 TeX 发行版（`tex` / `etex`）才能真的排版，
  这是 texinfo 上游的行为。
