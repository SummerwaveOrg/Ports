#!/bin/bash

# gmakeinfo/build.sh —— 从源码编 GNU Texinfo（整树产物，11 个 g 前缀命令）
#
# 上游：https://www.gnu.org/software/texinfo/
# 源码：https://mirrors.aliyun.com/gnu/texinfo/texinfo-7.3.tar.xz
# 产物：gmakeinfo@7.3.macos-<arch>.tar.bz2，归档根 = 版本目录的内容
#
# 为什么自建：上游只发源码；conda-forge 的包是多二进制 GNU 项目，又带 perl XS
# 模块（绑定 perl 5.32），而且直接拿 conda 包改名会把 ginfo / gmakeinfo 等系统
# 同名命令改道。按 gmake/gsed 那次的做法（docs/ADD-PACKAGE-CHECKLIST 的
# GNU 段）：用 --program-prefix=g --disable-nls 现编，让所有命令都带 g 前缀：
#
#   gmakeinfo gtexi2any gtexi2dvi gtexi2pdf gpdftexi2dvi
#   ginfo ginstall-info gtexindex gpod2texi
#
# 依赖：ginfo 需要 ncurses（终端界面）。不链系统自带的 libncurses.5.4（那是
# Apple 第三方库，版本随系统漂），链我们自己的 ncurses@6.6，记录里写 deps。
# --disable-perl-xs 关掉 Perl XS 模块：texi2any 是纯 Perl 脚本，XS 只是加速，
# 关掉后不绑定 perl ABI（系统 perl 5.34 或 Summerwave 的 perl 5.44 都能跑）。
#
# 用法：bash gmakeinfo/build.sh [arch]      arch 默认 arm64
# 依赖：Xcode 命令行工具（clang、make、codesign、tar、curl）、x86_64 需要 Rosetta

set -eE
set -u
set -o pipefail

NAME="gmakeinfo"
VERSION="7.3"
SRC_SHA256="51f74eb0f51cfa9873b85264dfdd5d46e8957ec95b88f0fb762f63d9e164c72e"
SRC_URL="https://mirrors.aliyun.com/gnu/texinfo/texinfo-${VERSION}.tar.xz"

# ncurses 依赖的版本；改它时索引里的 deps 也要一起改。
NCURSES_VERSION="6.6"

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT="${OUT:-$HERE/../out}"
ARCH="${1:-arm64}"

RED_BOLD='\033[1;31m'
GREEN='\033[32m'
RESET='\033[0m'
say() { printf '%b\n' "$*"; }
die() { printf '%b\n' "${RED_BOLD}🌊 Error: $*${RESET}" >&2; exit 1; }

FETCH="$HERE/../scripts/fetch.sh"
[ -f "$FETCH" ] || die "fetch.sh not found: $FETCH"
BUILD_ENV="$HERE/../scripts/build-env.sh"
[ -f "$BUILD_ENV" ] || die "build-env.sh not found: $BUILD_ENV"
# shellcheck source=../scripts/build-env.sh
source "$BUILD_ENV"

for tool in curl make clang codesign tar python3; do
    command -v "$tool" >/dev/null 2>&1 || die "$tool not found (install the Xcode command line tools)"
done

WORK="$(mktemp -d "${TMPDIR:-/tmp}/gmakeinfo-build.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

say "${GREEN}🌊 Downloading GNU Texinfo ${VERSION}${RESET}"
if [[ -n "${SRC_TARBALL:-}" ]]; then
    say "   reusing $SRC_TARBALL"
    cp "$SRC_TARBALL" "$WORK/texinfo.tar.xz"
else
    bash "$FETCH" "$SRC_URL" "$WORK/texinfo.tar.xz"
fi
echo "${SRC_SHA256}  $WORK/texinfo.tar.xz" | shasum -a 256 -c - >/dev/null \
    || die "source tarball does not match the pinned sha256"
mkdir -p "$WORK/src"
tar -xJf "$WORK/texinfo.tar.xz" -C "$WORK/src"
SRC="$WORK/src/texinfo-${VERSION}"
[ -d "$SRC" ] || die "unpacked directory not found: $SRC"

mw_build_env "$ARCH"

PREFIX="$(mw_prefix "$NAME" "$VERSION")"     # 装完之后的绝对路径，烘进 configure
STAGE_ROOT="$WORK/root"                      # ≙ 安装根 /
TREE="$STAGE_ROOT$PREFIX"
DEPS_ROOT="$STAGE_ROOT/opt/macwave/Shore"    # 依赖与目标同在一棵假根下，重定位才算得出相对路径
TAG="$(mw_bottle_tag "$ARCH")"

# -------------------- 1. 摆依赖树（ncurses） --------------------
say "${GREEN}🌊 Staging ncurses ${NCURSES_VERSION}${RESET}"
DEP_NCURSES="$DEPS_ROOT/ncurses/$NCURSES_VERSION"
mkdir -p "$DEP_NCURSES"
NC_FILE="ncurses@${NCURSES_VERSION}.${TAG}.tar.bz2"
if [[ -n "${SUMMERWAVE_DEPS_DOMAIN:-}" ]]; then
    curl -sSfL --max-time 300 -o "$WORK/ncurses.tar.bz2" \
        "${SUMMERWAVE_DEPS_DOMAIN%/}/ncurses/$NC_FILE" \
        || die "cannot download $NC_FILE"
else
    bash "$FETCH" \
        "https://github.com/SummerwaveOrg/Bottle/releases/download/ncurses/$NC_FILE" \
        "$WORK/ncurses.tar.bz2"
fi
tar -xjf "$WORK/ncurses.tar.bz2" -C "$DEP_NCURSES"
[ -f "$DEP_NCURSES/lib/libtinfo.6.dylib" ] || die "ncurses artifact has no libtinfo.6.dylib"

# -------------------- 2. configure + build --------------------
if [[ "$ARCH" == "amd64" || "$ARCH" == "x86_64" ]]; then
    arch -x86_64 /usr/bin/true 2>/dev/null \
        || die "Rosetta is required to run x86_64 build-time tools (makedoc)"
fi

# 链接期指向我们自己的 ncurses；构建期的 makedoc 要靠 rpath 找到 libtinfo，
# 重定位会把这条临时的 LC_RPATH 删掉、把 @rpath 引用改写成 @loader_path。
export CPPFLAGS="$CPPFLAGS -I$DEP_NCURSES/include -I$DEP_NCURSES/include/ncurses"
export LDFLAGS="$LDFLAGS -L$DEP_NCURSES/lib -Wl,-rpath,$DEP_NCURSES/lib"

CONFIGURE_ARGS=(
    "--prefix=$PREFIX"
    "--program-prefix=g"
    "--disable-nls"
    "--disable-perl-xs"
    "--disable-dependency-tracking"
)
[[ "$ARCH" == "amd64" || "$ARCH" == "x86_64" ]] && CONFIGURE_ARGS+=("--host=x86_64-apple-darwin")

say "${GREEN}🌊 Configuring and building Texinfo ${VERSION} for ${ARCH}${RESET}"
say "   prefix: $PREFIX"
mkdir -p "$WORK/build"
(
    cd "$WORK/build"
    "$SRC/configure" "${CONFIGURE_ARGS[@]}"
    make -j"$(sysctl -n hw.ncpu)"
    make install DESTDIR="$STAGE_ROOT"
)

[ -x "$TREE/bin/gtexi2any" ] || die "install did not produce $TREE/bin/gtexi2any"
[ -x "$TREE/bin/ginfo" ] || die "install did not produce $TREE/bin/ginfo"

# 把 `@rpath/<库>` 引用先改成 `@loader_path/...`：ncurses 的 dylib 自己的
# install_name 就是 `@rpath/libtinfo.6.dylib`，构建期的临时 LC_RPATH 随后会被
# 重定位删掉。不先改写的话，重定位会看到「引用只能靠外来 RPATH 解析」而拒绝。
# 与 swipl/build.sh 的 rewrite_rpath 同一套判据：按 basename 在整棵 stage 里找。
rewrite_rpath() {
    python3 - "$1" "$2" <<'PY'
import os, subprocess, sys

tree, root = sys.argv[1], sys.argv[2]
index = {}
for dirpath, _dirs, files in os.walk(root):
    for name in files:
        index.setdefault(name, os.path.join(dirpath, name))

MACHO = {"feedface", "feedfacf", "cefaedfe", "cffaedfe", "cafebabe"}
missing, changed = [], 0
for dirpath, _dirs, files in os.walk(tree):
    for name in files:
        path = os.path.join(dirpath, name)
        if os.path.islink(path):
            continue
        try:
            with open(path, "rb") as handle:
                if handle.read(4).hex() not in MACHO:
                    continue
        except OSError:
            continue
        out = subprocess.run(["otool", "-L", path], capture_output=True, text=True).stdout
        for line in out.splitlines()[1:]:
            ref = line.strip().split(" ")[0]
            if not ref.startswith("@rpath/"):
                continue
            target = index.get(os.path.basename(ref))
            if not target:
                missing.append(f"{path}: {ref}")
                continue
            rel = os.path.relpath(target, dirpath)
            subprocess.run(["install_name_tool", "-change", ref,
                            "@loader_path/" + rel, path], check=True)
            changed += 1
if missing:
    sys.exit("unresolved @rpath references:\n  " + "\n  ".join(missing))
print(f"🌊 rewrote {changed} @rpath reference(s)")
PY
}

say "${GREEN}🌊 Rewriting @rpath references${RESET}"
rewrite_rpath "$TREE" "$STAGE_ROOT"

say "${GREEN}🌊 Relocating and signing${RESET}"
mw_relocate_stage "$STAGE_ROOT"

mkdir -p "$OUT"
ARCHIVE="$OUT/${NAME}@${VERSION}.${TAG}.tar.bz2"
tar cjf "$ARCHIVE" -C "$TREE" . || die "cannot pack $ARCHIVE"

say ""
say "${GREEN}🌊 Artifact: $ARCHIVE${RESET}"
say "   sha256: $(shasum -a 256 "$ARCHIVE" | awk '{print $1}')"
say "   size:   $(du -h "$ARCHIVE" | awk '{print $1}')"
say "   索引里要写：file: \"${NAME}@${VERSION}.${TAG}.tar.bz2\""
say "               deps: ncurses@${NCURSES_VERSION}"
mw_verify_artifact "$ARCHIVE" "$ARCH" || die "artifact failed the upload gates"
