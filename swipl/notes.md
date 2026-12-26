
## 功能取舍


| CMake 开关 / 选项 | 关掉的功能 | 为什么关 |
| --- | --- | --- |
| `SWIPL_PACKAGES_XPCE=OFF` | XPCE 图形界面（`xpce` 库） | 需要 XQuartz/X11，不适合 CLI 包 |
| `SWIPL_PACKAGES_BDB=OFF` | Berkeley DB 持久化 | 需额外 BDB 库，SeaLane 没有 |
| `SWIPL_PACKAGES_ODBC=OFF` | ODBC 数据库接口 | 需要 unixODBC，SeaLane 没有 |
| `SWIPL_PACKAGES_PYTHON=OFF` | Python 嵌入接口 | 需要特定 libpython，版本耦合重 |
| `SWIPL_PACKAGES_JAVA=OFF` | Java 接口 | 需要 JDK/JNI |
| `CMAKE_DISABLE_FIND_PACKAGE_LibArchive=ON` | libarchive 归档支持 | SeaLane 没有 libarchive |

核心 Prolog 引擎、`library(clpfd)`、SSL、zlib、GMP、ncurses 均保留。

## 2026-12-27 更新到 11.0.4

源码 `swipl-11.0.4.tar.gz`（sha256 `d25db049f58846c5c3faed19501c0c004d13c568ac5b6e1798357efac6690bb6`）。
`bash swipl/build.sh arm64|amd64` 产出（`selfbuilt_check` 全绿）：

| 架构 | Bottle 归档 | 大小 | sha256 | min_os |
| --- | --- | --- | --- | --- |
| arm64 | `swipl@11.0.4.macos-arm64.tar.bz2` | 4,961,955 B | `2d4c92716548ca0a8731da9e87cbed10c1fc189ef9d478b9b9d4fe72dbd367a4` | 15.0 |
| amd64 | `swipl@11.0.4.macos-amd64.tar.bz2` | 5,057,057 B | `9f92e91e1e1d4357ebe5f769af887c94422fd7467740bb0f9737a726ba254a17` | 12.0 |

依赖不变：`gmp@6.3.0`、`ncurses@6.6`、`openssl@3.6.5`、`zlib@1.2.13`。
沙箱实测（arm64）：`bin/swipl --version` → 11.0.4。
