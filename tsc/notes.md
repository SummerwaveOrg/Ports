# tsc (TypeScript) 7.1.2 / 6.0.3 / 5.9.3

- 上游：<https://github.com/microsoft/TypeScript>
- 许可：Apache-2.0（`LICENSE` / `LICENSE.txt` 随产物放在 `share/licenses/tsc/`）
- 产物：`tsc@<版本>.<os>-<arch>.tar.bz2`，整树

## 为什么自建

上游 Release 资产是已经打成 `package/` 根目录的 npm 目录，不是 Summerwave 的
整树布局（归档根 = 版本目录内容）；另外 TypeScript 7 以前的版本是 Node.js 包，
首行是 `#!/usr/bin/env node`，不能直接当单文件包装（macOS 不保证有 node）。

## 版本形态

| 版本 | 上游资产 | 形态 | 依赖 | 平台 |
| --- | --- | --- | --- | --- |
| 7.1.2 | `typescript-darwin-*.tgz` / `typescript-linux-*.tgz` | 原生 Go 编译器 `lib/tsc` + `lib/*.d.ts` | 无 | 四平台 |
| 6.0.3 | `typescript-6.0.3.tgz` | npm 包：`lib/tsc.js` / `lib/tsserver.js` | `node@26.14.0` | macOS arm64/amd64 |
| 5.9.3 | `typescript-5.9.3.tgz` | npm 包：`lib/tsc.js` / `lib/tsserver.js` | `node@26.14.0` | macOS arm64/amd64 |

7.x 的包名按仓库「包名 = 用户敲的命令」惯例命名为 `tsc`（上游项目叫 TypeScript）。

## 目录布局

```
bin/tsc             启动器（7.x 直接 exec lib/tsc；6/5 找 node 后 exec lib/tsc.js）
bin/tsserver        仅 6/5：找 node 后 exec lib/tsserver.js
lib/                上游 package/lib 整份（tsc 二进制或 *.js + lib.*.d.ts）
share/licenses/tsc/ 上游许可证
```

- 7.x 的 `tsc` 在运行时按**真实可执行文件所在目录**找 `lib.d.ts`，所以启动器先
  解析符号链接、再 exec `lib/tsc`，而不是把二进制挪到 `bin/`。
- 6/5 的启动器按 `$root/bin/node` → `Shore/node/*/bin/node`（版本降序）→ PATH 找
  Node.js ≥ 14.17；找不到时提示 `wave install node`。
- 7.x 二进制是上游 Developer ID 签名（硬链接 runtime），不改字节、不重签；
  macOS amd64 的 `minos` 为 13.0，高于 amd64 地板 12.0，索引记录声明
  `min_os: "13.0"`。
- 没有 Mach-O 依赖改写，不需要 `relocated`。

## 注意

- 6/5 的 `typescript` 是纯 JS，产物本身平台无关；索引只给 macOS 建记录是因为
  `node` 目前只有 macOS 的产物。
- `node` 记录是 `node@26.14.0`；将来 node 升级后这两版 TS 的 deps 要一起改。
