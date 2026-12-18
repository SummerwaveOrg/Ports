# pipx 1.21.8

- 上游：<https://github.com/pypa/pipx>
- 取件：`https://github.com/pypa/pipx/releases/download/1.21.8/pipx.pyz`
  （GitHub Release digest 与本地 `shasum -a 256` 一致：
  `afaade148c3be3c8c5f031e2ad5421c0172325ec478d03dd8ffa0d6742f0f7fe`）
- 许可：MIT（许可证从 zipapp 内的 `pipx-1.21.8.dist-info/licenses/LICENSE` 取出，
  放在 `share/licenses/pipx/LICENSE`；其余捆绑依赖的许可证留在 zipapp 内）
- 产物：`pipx@1.21.8.<os>-<arch>.tar.bz2`，整树、纯 Python zipapp，不需要编译

## 为什么自建

上游只发 PyPI 包与一个 shiv 打的 zipapp（`pipx.pyz`），没有 macOS/Linux 原生二进制。
zipapp 的首行是 `#!/usr/bin/env python3`，直接当单文件包装上去，在 macOS 上会落到
系统自带的 Python 3.9 —— 而 pipx 1.21.8 要求 Python ≥ 3.11。所以这里把 zipapp 放进
`libexec/`，另写一个启动器 `bin/pipx` 挑出可用的 Python。

## 启动器做了什么

`bin/pipx` 按顺序找第一个能用的 Python（`>= 3.11`）：

1. `<安装根>/bin/python3` —— Summerwave 安装的 python3 的免版本链接，升级时会自动改指；
2. `<安装根>/Shore/python3/*/bin/python3` —— 按版本降序，取最新的那份（没建链接也能用）；
3. `PATH` 上的 `python3`（以及 `python3.13/3.12/3.11`）。

找不到时报错并提示 `wave install python3`。找到后把 `PIPX_DEFAULT_PYTHON` 设成这个
解释器（用户已设置时不覆盖），再 `exec` `libexec/pipx.pyz`。

## 安装形态与索引

- 记录里写 `install: "tree"`，`bin_name: "pipx"`。
- 版本记录声明 `deps`：macOS 两个架构与 linux-amd64 依赖 `python3@3.15.3`
  （`linux-arm64` 目前没有 python3 记录，因此暂不提供该平台的 pipx 记录）。
- 同一份字节可复制成所有平台的产物名：zipapp 与启动器脚本没有架构差异。
- 没有 Mach-O，不需要重定位，也不写 `relocated` / `min_os`。

## 注意

- pipx 创建的 venv 默认使用运行 pipx 的那个 Python；如果把 pipx 指向了某个
  具体版本的 `Shore/python3/<版本>/bin/python3`，升级 python3 后旧 venv 仍指向
  旧路径。优先走 `<安装根>/bin/python3` 时，新 venv 会跟着免版本链接走。
- pipx 自己管理 `~/.local/pipx` 与 `~/.local/bin`；`PIPX_HOME` / `PIPX_BIN_DIR`
  可用环境变量覆盖。
- macOS 自带的 `/usr/bin/python3`（3.9）不满足 pipx 的要求；启动器会明确报错。
