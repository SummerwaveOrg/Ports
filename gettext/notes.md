
## 功能取舍


| 开关 | 关掉的功能 | 为什么关 |
| --- | --- | --- |
| `--disable-java --disable-native-java` | Java 绑定 | 构建机没有 JDK，configure 会先探测再失败 |
| `--disable-csharp` | C# 绑定 | 没有 Mono |
| `--without-emacs` | Emacs elisp 文件 | 不往用户机器装 elisp |
| `--disable-openmp` | OpenMP 并行 | gettext 用不到，开了还会拖进依赖面 |

运行时翻译工具（`gettext` / `msgfmt` / `msgmerge` / `xgettext`）功能完整。
