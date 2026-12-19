#!/bin/bash

# tsc/build.sh —— 把 TypeScript 打包成整树产物
#
# 上游：https://github.com/microsoft/TypeScript
# 产物：tsc@<版本>.<os>-<arch>.tar.bz2，归档根 = 版本目录的内容
#
# 为什么自建：上游的 Release 资产是预打包的 npm 目录（`package/` 根目录），
# 与 Summerwave 的整树布局（归档根 = 版本目录内容）不一致。这个端口做三件事：
#   1. 解出 package/lib 与许可证，摆成 lib/ + share/licenses/tsc/；
#   2. 加一个启动器 bin/tsc（TypeScript 7 以前是 Node.js 脚本，要靠 Summerwave 的
#      node 跑，而 macOS 系统的 /usr/bin/env node 不一定存在）；
#   3. 按整树布局重新打包。
#
# 版本形态：
#   7.x        原生编译器（Go），资源按平台发布：typescript-<os>-<arch>.tgz，
#              不需要 Node 依赖，只有 bin/tsc；
#   6.x / 5.x  npm 包（typescript-<ver>.tgz），纯 JS，需要 node@26.14.0 才能跑，
#              提供 bin/tsc 与 bin/tsserver；索引里只给有 node 记录的 macOS。
#
# 用法：
#   bash tsc/build.sh [arm64|amd64] [macos|linux]
#   VERSION=6.0.3 bash tsc/build.sh arm64 macos
# 产物默认写到 out/。

set -eE
set -u
set -o pipefail

VERSION="${VERSION:-7.1.2}"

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

case "$VERSION:$OS_NAME:$ARCH" in
    7.1.2:macos:arm64) ASSET="typescript-darwin-arm64.tgz"; SHA256="2b7fe05be9042551561fe37c9e5e9056d2dd44682593e236246a99c45698e673" ;;
    7.1.2:macos:amd64) ASSET="typescript-darwin-x64.tgz";   SHA256="d1765962e9176fda231636bcf6e7b42ac0db538dcf52f01c93786a6cd27a1c60" ;;
    7.1.2:linux:arm64) ASSET="typescript-linux-arm64.tgz";  SHA256="4a04ab4ee5df406b2de7fa09e8c32bdb6992d759cb7d646e176e19bbd8f2d7ea" ;;
    7.1.2:linux:amd64) ASSET="typescript-linux-x64.tgz";    SHA256="aebf2043dea481bfe914e5c5243c3cd988ab3b390a412340de0f96583938e866" ;;
    6.0.3:*)           ASSET="typescript-6.0.3.tgz";        SHA256="33cd0ee1beaa8c9e9d15a9da836c62ddea4c34a42d7c2d349dbc80d94165d22a" ;;
    5.9.3:*)           ASSET="typescript-5.9.3.tgz";        SHA256="10e108c9cf7d5f2879053dff18515fb405abf2ccef63eaaf017d9c571687a1d3" ;;
    *) die "no pinned asset/sha256 for typescript $VERSION ($OS_NAME-$ARCH)" ;;
esac
if [[ "$VERSION" != "7.1.2" && "$OS_NAME" != "macos" ]]; then
    die "typescript $VERSION is a Node.js package; only macOS is packaged (node has no Linux record)"
fi
URL="https://github.com/microsoft/TypeScript/releases/download/v${VERSION}/${ASSET}"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/tsc-build.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

say "${GREEN}🌊 Downloading TypeScript ${VERSION} (${OS_NAME}-${ARCH})${RESET}"
bash "$FETCH" "$URL" "$WORK/typescript.tgz"
echo "${SHA256}  $WORK/typescript.tgz" | shasum -a 256 -c - >/dev/null \
    || die "TypeScript tarball does not match the pinned sha256"
mkdir -p "$WORK/unpack"
tar -xzf "$WORK/typescript.tgz" -C "$WORK/unpack"

TREE="$WORK/root/opt/macwave/Shore/tsc/$VERSION"
mkdir -p "$TREE/bin" "$TREE/lib" "$TREE/share/licenses/tsc"
cp -R "$WORK/unpack/package/lib/." "$TREE/lib/"

if [[ "$VERSION" == 7.* ]]; then
    cp "$WORK/unpack/package/LICENSE" "$TREE/share/licenses/tsc/LICENSE"
    cp "$WORK/unpack/package/NOTICE.txt" "$TREE/share/licenses/tsc/NOTICE.txt"
    chmod 755 "$TREE/lib/tsc"
    cat > "$TREE/bin/tsc" <<'LAUNCHER'
#!/bin/sh
# Summerwave tsc launcher (TypeScript 7+ ships a native compiler in lib/tsc).
# tsc finds its bundled lib.*.d.ts next to its real executable path, so exec
# the copy under lib/ after resolving this symlink.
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
exec "$base/lib/tsc" "$@"
LAUNCHER
else
    cp "$WORK/unpack/package/LICENSE.txt" "$TREE/share/licenses/tsc/LICENSE.txt"
    cp "$WORK/unpack/package/ThirdPartyNoticeText.txt" "$TREE/share/licenses/tsc/ThirdPartyNoticeText.txt"
    cat > "$TREE/bin/tsc" <<'LAUNCHER'
#!/bin/sh
# Summerwave tsc launcher for the Node.js package.
# The script needs Node.js (>= 14.17); prefer Summerwave's node, then PATH.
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
    "$1" -e 'const [a,b]=process.versions.node.split(".").map(Number);
             process.exit(a>14||(a===14&&b>=17)?0:1)' >/dev/null 2>&1
}

node=
if [ -x "$root/bin/node" ] && usable "$root/bin/node"; then
    node=$root/bin/node
fi
if [ -z "$node" ]; then
    for exe in $(ls -1d "$root"/Shore/node/*/bin/node 2>/dev/null | sort -Vr); do
        if usable "$exe"; then node=$exe; break; fi
    done
fi
if [ -z "$node" ]; then
    exe=$(command -v node 2>/dev/null) || true
    if [ -n "$exe" ] && usable "$exe"; then node=$exe; fi
fi
if [ -z "$node" ]; then
    echo "wave tsc: needs Node.js 14.17 or newer; install the Summerwave node package (wave install node)" >&2
    exit 127
fi
exec "$node" "$base/lib/tsc.js" "$@"
LAUNCHER
    sed 's#lib/tsc\.js#lib/tsserver.js#; s#wave tsc:#wave tsserver:#' "$TREE/bin/tsc" > "$TREE/bin/tsserver"
fi
chmod 755 "$TREE/bin/tsc"
[[ -f "$TREE/bin/tsserver" ]] && chmod 755 "$TREE/bin/tsserver"

mkdir -p "$OUT"
ARCHIVE="$OUT/tsc@${VERSION}.${TAG}.tar.bz2"
tar cjf "$ARCHIVE" -C "$TREE" . || die "cannot pack $ARCHIVE"

say ""
say "${GREEN}🌊 Artifact: $ARCHIVE${RESET}"
say "   sha256: $(shasum -a 256 "$ARCHIVE" | awk '{print $1}')"
say "   size:   $(du -h "$ARCHIVE" | awk '{print $1}')"
