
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
