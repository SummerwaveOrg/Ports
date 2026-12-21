
## 功能取舍


| 开关 | 关掉的功能 | 为什么关 |
| --- | --- | --- |
| `--without-normal` / `--without-debug` | 非宽字符版与调试库 | 只编宽字符版（`--enable-overwrite` 用不带 w 的文件名），避免双份体积 |
| `--without-ada` | Ada 绑定 | 没有 Ada 编译器 |
| `--without-manpages` | man 手册 | 减少包体积，运行时不需要 |
| `--without-tests` | 测试程序 | 不随包分发 |

`--enable-widec`、`--with-termlib`、terminfo 数据库（`--with-terminfo-dirs`）都保留。
