#!/bin/bash

# pipx/build.sh —— 把 pipx 打包成整树产物（纯 Python zipapp，不编译）
#
# 上游：https://github.com/pypa/pipx
# 产物：https://github.com/pypa/pipx/releases/download/1.21.8/pipx.pyz
# 产物包：pipx@1.21.8.<os>-<arch>.tar.bz2，归档根 = 版本目录的内容
#
# 为什么需要这个端口：上游只发 PyPI 包与一个 shiv 打的 zipapp（pipx.pyz），
# 不提供 macOS/Linux 原生二进制。而 zipapp 的首行是 `#!/usr/bin/env python3`，
# 直接当单文件包装上去会在 macOS 上落到系统自带的 Python 3.9（pipx 1.21.8 要
# >= 3.11）。所以这里把 pipx.pyz 放进 libexec/，再用一个启动器 bin/pipx 找
# Summerwave 的 python3 来跑它。
#
# 用法：
#   bash pipx/build.sh [arm64|amd64] [macos|linux]
# 产物默认写到 out/；同一份字节可复制成四个平台名（脚本与 zipapp 无架构差异）。

set -eE
set -u
set -o pipefail

VERSION="1.22.0"
PYZ_URL="https://github.com/pypa/pipx/releases/download/${VERSION}/pipx.pyz"
# GitHub Release 的 digest 字段（2026-12-18 与本地 shasum -a 256 实测一致）。
PYZ_SHA256="3a0c3e812db0ed91f220f5b668e53a7574a75f03291afb95ace48f473d1f15ff"

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT="${OUT:-$HERE/../out}"
ARCH="${1:-arm64}"
OS_NAME="${2:-macos}"

RED_BOLD='\033[1;31m'
GREEN='\033[32m'
RESET='\033[0m'
say() { printf '%b\n' "$*"; }
die() { printf '%b\n' "${RED_BOLD}🌊 Error: $*${RESET}" >&2; exit 1; }

FETCH="$HERE/../scripts/fetch.sh"
[ -f "$FETCH" ] || die "fetch.sh not found: $FETCH"

CLIENT_REPO="${MACWAVE_CLIENT_REPO:-}"
if [[ -z "$CLIENT_REPO" ]]; then
    for candidate in "$HERE/../../Summerwave" "$HOME/Projects/SummerwaveOrg/Summerwave"; do
        if [[ -f "$candidate/config/platforminfo.py" ]]; then
            CLIENT_REPO="$candidate"
            break
        fi
    done
fi
[ -f "$CLIENT_REPO/config/platforminfo.py" ] || die "Summerwave client repo not found (set MACWAVE_CLIENT_REPO)"
TAG="$(python3 - "$CLIENT_REPO" "$ARCH" "$OS_NAME" <<'PY'
import sys
repo, arch, os_name = sys.argv[1:4]
sys.path.insert(0, repo + "/config")
import platforminfo
print(platforminfo.bottle_tag(arch, os_name=os_name))
PY
)" || die "cannot compute the platform tag"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/pipx-build.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

say "${GREEN}🌊 Downloading pipx ${VERSION}${RESET}"
bash "$FETCH" "$PYZ_URL" "$WORK/pipx.pyz"
echo "${PYZ_SHA256}  $WORK/pipx.pyz" | shasum -a 256 -c - >/dev/null \
    || die "pipx.pyz does not match the pinned sha256"

TREE="$WORK/root/opt/macwave/Shore/pipx/$VERSION"
mkdir -p "$TREE/bin" "$TREE/libexec" "$TREE/share/licenses/pipx"
cp "$WORK/pipx.pyz" "$TREE/libexec/pipx.pyz"

# zipapp 里带着 pipx 自己的许可证；取出来放常规模板（其余依赖的许可证留在
# zipapp 内的 dist-info 里，随包分发）。
python3 - "$WORK/pipx.pyz" "$TREE/share/licenses/pipx/LICENSE" <<'PY' \
    || die "cannot extract the pipx licence from pipx.pyz"
import sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as archive:
    name = next(n for n in archive.namelist() if n.endswith(".dist-info/licenses/LICENSE")
                and "/pipx-" in n)
    with open(sys.argv[2], "wb") as out:
        out.write(archive.read(name))
PY

# `bin/pipx` 是 Summerwave 的启动器：先找 Summerwave 的 python3（>= 3.11），
# 再退回 PATH 上的 python3。macOS 自带的 /usr/bin/python3 是 3.9，不能用。
cat > "$TREE/bin/pipx" <<'LAUNCHER'
#!/bin/sh
# Summerwave pipx launcher.
#
# pipx needs Python >= 3.11. macOS ships 3.9 as /usr/bin/python3, so this
# launcher first looks for Summerwave's python3 (the unversioned link in
# <root>/bin follows upgrades; otherwise the newest tree under Shore/python3),
# then falls back to a python3 on PATH only if it is new enough.
#
# PIPX_DEFAULT_PYTHON is exported when unset so that virtualenvs created by
# pipx use the same interpreter by default.

set -u

self=$0
while [ -L "$self" ]; do
    link=$(readlink "$self")
    case $link in
        /*) self=$link ;;
        *)  self=$(dirname "$self")/$link ;;
    esac
done
base=$(cd "$(dirname "$self")/.." && pwd -P) || exit 1
root=$(cd "$base/../../.." && pwd -P) || exit 1

usable() {
    [ -x "$1" ] || return 1
    "$1" -c 'import sys; sys.exit(0 if sys.version_info >= (3, 11) else 1)' \
        >/dev/null 2>&1
}

python=
if [ -x "$root/bin/python3" ] && usable "$root/bin/python3"; then
    python=$root/bin/python3
fi

if [ -z "$python" ]; then
    for exe in $(ls -1d "$root"/Shore/python3/*/bin/python3 2>/dev/null | sort -Vr); do
        if usable "$exe"; then
            python=$exe
            break
        fi
    done
fi

if [ -z "$python" ]; then
    for name in python3 python3.13 python3.12 python3.11; do
        exe=$(command -v "$name" 2>/dev/null) || continue
        if usable "$exe"; then
            python=$exe
            break
        fi
    done
fi

if [ -z "$python" ]; then
    echo "wave pipx: needs Python 3.11 or newer; install the Summerwave python3 package (wave install python3)" >&2
    exit 127
fi

: "${PIPX_DEFAULT_PYTHON:=$python}"
export PIPX_DEFAULT_PYTHON
exec "$python" "$base/libexec/pipx.pyz" "$@"
LAUNCHER
chmod 755 "$TREE/bin/pipx"

mkdir -p "$OUT"
ARCHIVE="$OUT/pipx@${VERSION}.${TAG}.tar.bz2"
tar cjf "$ARCHIVE" -C "$TREE" . || die "cannot pack $ARCHIVE"

say ""
say "${GREEN}🌊 Artifact: $ARCHIVE${RESET}"
say "   sha256: $(shasum -a 256 "$ARCHIVE" | awk '{print $1}')"
say "   size:   $(du -h "$ARCHIVE" | awk '{print $1}')"
