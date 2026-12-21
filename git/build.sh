#!/bin/bash

# git/build.sh —— 可复现地编出 git 的两个架构（整树产物）
#
# 上游：https://github.com/git/git
# 源码：https://www.kernel.org/pub/software/scm/git/git-<版本>.tar.xz
# 产物：git@<版本>.macos-<架构>.tar.bz2，里面是 bin/ + libexec/ + share/ 三棵目录
#       （归档根 = 版本目录的内容，对应 Shore/git/<版本>/）
#
# 为什么要自建：git 官方从来不发布二进制产物（GitHub 上只有源码 tag），
# 而 conda-forge / Homebrew 的都是别人重编的、带各自前缀和 8 个外部动态库。
#
# 五条约束，别改：
#   1. 固定上游版本与源码 sha256 —— 索引里的 sha256 对应某一次具体构建；
#   2. 两个架构分别编，不要 universal：索引是「每架构一个产物」；
#   3. 编译时把 Homebrew / MacPorts 的默认搜索路径关掉（NO_DARWIN_PORTS /
#      NO_HOMEBREW），否则 git 会链到 /opt/local/lib/libz 这类构建机路径；
#   4. 编完给每个 Mach-O ad-hoc 签名（Apple 芯片拒绝执行未签名的 arm64），但
#      签名会断开 git-core 里那些硬链接，所以签完要按 LC_UUID 重新接回去 ——
#      否则整棵树会从 25 MB 涨到 594 MB。见 sign_and_dedupe；
#   5. 顺序只能是「编 → 重定位 → 签名 → 打包」。重定位（install_name_tool 改写
#      Mach-O）会作废已有签名，所以它必须在签名之前；stage 也必须摆成**运行时
#      布局** bin/git@<版本>/，否则 relocate_rpath.py 算出的相对路径是错的。
#
# 依赖面：PCRE2 用 SeaLane 的 pcre2@10.50（`git grep -P` / `git log -G`
# 需要它，记录里写了 deps）。gettext / TclTk / OpenSSL / Python / Rust 仍关闭。
# 其余历史链接（系统 libz / libiconv / libcurl / libexpat）还没迁移到
# SeaLane deps，属于 SYSTEM-LIB-POLICY 的遗留债，见 notes.md。
#
# 用法：bash git/build.sh [输出目录]
# 依赖：Xcode 命令行工具（clang、make、codesign、lipo、tar、curl、patch）

set -eE
set -u
set -o pipefail

NAME="git"
VERSION="2.56.1"
SRC_SHA256="f0b0bf89264b9bd2e1c640363e7529643989da76281600473c50745cd34a607f"
SRC_URL="https://www.kernel.org/pub/software/scm/git/git-${VERSION}.tar.xz"

# pcre2 依赖：版本与 sha256 对应 SeaLane pcre2@10.50 的 Bottle 产物；
# 改版本时索引里 git 记录的 deps 也要一起改。
PCRE2_VERSION="10.50"
PCRE2_SHA_ARM64="5ed63309f2e34d420f5702089c5ff5d93075d3929e130968b5c9efa253913990"
PCRE2_SHA_AMD64="ca64fcba0d43472aeef8935ead6b874a1246a334cb2a717c5a5ebc4059ca1b69"

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT="${1:-$PWD/out}"

RED_BOLD='\033[1;31m'
GREEN='\033[32m'
RESET='\033[0m'

say() { printf '%b\n' "$*"; }
die() { printf '%b\n' "${RED_BOLD}🌊 Error: $*${RESET}" >&2; exit 1; }
FETCH="$HERE/../scripts/fetch.sh"
[ -f "$FETCH" ] || die "fetch.sh not found: $FETCH"
RELOCATE_SH="$HERE/../scripts/relocate_stage.sh"
[ -f "$RELOCATE_SH" ] || die "relocate_stage.sh not found: $RELOCATE_SH"
# 公共构建环境：地板 / -arch / -isysroot / 安装前缀 / 闸门。别自己再写一遍。
BUILD_ENV="$HERE/../scripts/build-env.sh"
[ -f "$BUILD_ENV" ] || die "build-env.sh not found: $BUILD_ENV"
# shellcheck source=../scripts/build-env.sh
source "$BUILD_ENV"

for tool in curl make clang codesign lipo patch tar python3; do
    command -v "$tool" >/dev/null 2>&1 || die "$tool not found (install the Xcode command line tools)"
done


WORK="$(mktemp -d "${TMPDIR:-/tmp}/git-build.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

say "${GREEN}🌊 Downloading git ${VERSION}${RESET}"
bash "$FETCH" "$SRC_URL" "$WORK/git.tar.xz"
echo "${SRC_SHA256}  $WORK/git.tar.xz" | shasum -a 256 -c - >/dev/null \
    || die "source tarball does not match the published sha256"
tar -xJf "$WORK/git.tar.xz" -C "$WORK"
SRC="$WORK/git-${VERSION}"
[ -d "$SRC" ] || die "unpacked directory not found: $SRC"

# 让 RUNTIME_PREFIX 在「经软链启动」时仍然成立：MacWave 把包装成
# bin/git@<版本>/bin/git，再链 links/git 过去；不解析符号链接的话，git 会退回
# 编译期的 prefix，而用户机器上并没有那棵目录。
patch -d "$SRC" -p1 < "$HERE/runtime-prefix-symlink.patch"

SDK="$(xcrun --show-sdk-path)"

# 两份产物共用的 make 变量。每加一个功能就多一个用户机器上可能缺失的动态库，
# 加之前先想清楚。
MAKE_VARS_BASE=(
    NO_GETTEXT=YesPlease NO_TCLTK=YesPlease
    NO_OPENSSL=YesPlease NO_PYTHON=YesPlease NO_RUST=YesPlease
    NO_DARWIN_PORTS=YesPlease NO_HOMEBREW=YesPlease
    NO_APPLE_COMMON_CRYPTO=YesPlease
    USE_LIBICONV=YesPlease
    USE_CURL=libcurl CURL_LIBCURL=-lcurl
    USE_EXPAT=YesPlease EXPAT_LIBEXPAT=-lexpat
    RUNTIME_PREFIX=YesPlease HAVE_NS_GET_EXECUTABLE_PATH=YesPlease
    CC=/usr/bin/clang
)

# 链接 pcre2 时 ld64 会把 -L 依赖目录记成 LC_RPATH，同时引用写成
# `@rpath/libpcre2-8.0.dylib`。relocate_rpath.py 会删掉外来 LC_RPATH，所以这里
# 把引用保留为 @rpath/<库名>，再给每份 Mach-O 补上各自的相对 LC_RPATH：
#   bin/git                  需要 @loader_path/../../../pcre2/10.50/lib
#   libexec/git-core/git     需要 @loader_path/../../../../pcre2/10.50/lib
# 注意 libexec/git-core 下那 140 个文件是 bin/git 的**硬链接**（同一份字节），
# 所以两条 LC_RPATH 都写进同一份内容，dyld 会逐个试，按调用路径命中各自正确的那条。
rewrite_rpath() {
    python3 - "$1" "$2" <<'PY'
import os, subprocess, sys

tree, root = sys.argv[1], sys.argv[2]
index = {}
for dirpath, _dirs, files in os.walk(root):
    for name in files:
        index.setdefault(name, os.path.join(dirpath, name))

MACHO = {"feedface", "feedfacf", "cefaedfe", "cffaedfe", "cafebabe"}


def is_macho(path):
    try:
        with open(path, "rb") as handle:
            return handle.read(4).hex() in MACHO
    except OSError:
        return False


def uuid_of(path):
    out = subprocess.run(["dwarfdump", "--uuid", path], capture_output=True, text=True).stdout
    for line in out.splitlines():
        parts = line.split()
        if len(parts) >= 3:
            return parts[1]
    return ""


# 按 LC_UUID 分组：硬链接共享同一份内容，组内每个目录都要能被 @rpath 解析到。
groups = {}
missing = []
for dirpath, _dirs, files in os.walk(tree):
    for name in files:
        path = os.path.join(dirpath, name)
        if os.path.islink(path) or not is_macho(path):
            continue
        out = subprocess.run(["otool", "-L", path], capture_output=True, text=True).stdout
        refs = [line.strip().split(" ")[0] for line in out.splitlines()[1:]
                if line.strip() and line.strip().split(" ")[0].startswith("@rpath/")]
        key = uuid_of(path) or path
        entry = groups.setdefault(key, {"rep": path, "dirs": set(), "refs": set()})
        entry["dirs"].add(dirpath)
        entry["refs"].update(refs)

added = 0
for key, entry in groups.items():
    rep = entry["rep"]
    for ref in sorted(entry["refs"]):
        target = index.get(os.path.basename(ref))
        if not target:
            missing.append(f"{rep}: {ref}")
            continue
        libdir = os.path.dirname(target)
        for d in sorted(entry["dirs"]):
            rpath = "@loader_path/" + os.path.relpath(libdir, d)
            done = subprocess.run(["install_name_tool", "-add_rpath", rpath, rep],
                                  capture_output=True, text=True)
            if done.returncode == 0:
                added += 1
    # install_name_tool 会断开硬链接：把组内其余文件重新 ln 回代表文件
    for d in entry["dirs"]:
        for name in os.listdir(d):
            other = os.path.join(d, name)
            if other == rep or os.path.islink(other) or not is_macho(other):
                continue
            if (uuid_of(other) or other) == key:
                os.remove(other)
                os.link(rep, other)

if missing:
    sys.exit("unresolved @rpath references:\n  " + "\n  ".join(missing))
print(f"🌊 added {added} @loader_path LC_RPATH entries")
PY
}

sign_and_dedupe() {
    # 整树里的每个 Mach-O 都要签，不只是 bin/git。麻烦的是 libexec/git-core 下
    # 那 140 个 git-XXX 本来是**同一份** bin/git 的硬链接（LC_UUID 相同），
    # 而 codesign 会重写文件、顺带断掉硬链接 —— 老实一个个签，包就从 25 MB 变成
    # 594 MB（140 份 3.9 MB 拷贝）。所以按 LC_UUID 分组：每组只签第一个，
    # 其余名字重新 ln 回去，内容与签名都一致。
    local stage="$1"
    local plan; plan="$(mktemp "${TMPDIR:-/tmp}/git-sign.XXXXXX")"

    while IFS= read -r file; do
        file "$file" | grep -q "Mach-O" || continue
        printf '%s\t%s\n' \
            "$(dwarfdump --uuid "$file" 2>/dev/null | awk 'NR==1 {print $2}')" \
            "$file"
    done < <(find "$stage" -type f) | sort > "$plan"

    local last_uuid="" last_file=""
    while IFS=$'\t' read -r uuid file; do
        if [[ -n "$uuid" && "$uuid" == "$last_uuid" ]]; then
            rm -f "$file"
            ln "$last_file" "$file"
        else
            codesign --force --sign - "$file" >/dev/null 2>&1
            last_uuid="$uuid" last_file="$file"
        fi
    done < "$plan"

    rm -f "$plan"
}

build_one() {
    local arch="$1" clang_arch="$2"
    # stage 摆成**运行时布局**（0.1.0）：<stage>/opt/macwave/Shore/git/<版本>/
    # 依赖同构地摆在 <stage>/opt/macwave/Shore/pcre2/<版本>/，relocate_rpath.py
    # 才能按 Shore/<名>/<版本> 算出正确的 @loader_path 相对路径。
    local tag; tag="$(mw_bottle_tag "$arch")"
    local stage_root="$WORK/root-$arch"
    local prefix; prefix="$(mw_prefix "$NAME" "$VERSION")"
    local tree="$stage_root$prefix"
    local deps_root="$stage_root/opt/macwave/Shore"
    local dep_pcre2="$deps_root/pcre2/$PCRE2_VERSION"
    local cflags="-arch $clang_arch -O2 -mmacosx-version-min=$(mw_deployment_target "$arch") -isysroot $SDK"
    # -headerpad_max_install_names 给 install_name_tool 留出改写空间，少了它
    # 重定位会报 "larger updated load commands do not fit"。
    local ldflags="$cflags -Wl,-headerpad_max_install_names"

    say "${GREEN}🌊 Staging pcre2 ${PCRE2_VERSION} (${arch})${RESET}"
    mkdir -p "$dep_pcre2" "$tree"
    local pcre_file="pcre2@${PCRE2_VERSION}.${tag}.tar.bz2"
    local pcre_sha="$PCRE2_SHA_ARM64"
    [ "$arch" = "amd64" ] && pcre_sha="$PCRE2_SHA_AMD64"
    if [[ -n "${SUMMERWAVE_DEPS_DOMAIN:-}" ]]; then
        curl -sSfL --max-time 300 -o "$WORK/$pcre_file" \
            "${SUMMERWAVE_DEPS_DOMAIN%/}/pcre2/$pcre_file" \
            || die "cannot download $pcre_file"
    else
        bash "$FETCH" \
            "https://github.com/SummerwaveOrg/Bottle/releases/download/pcre2/$pcre_file" \
            "$WORK/$pcre_file"
    fi
    echo "$pcre_sha  $WORK/$pcre_file" | shasum -a 256 -c - >/dev/null \
        || die "pcre2 artifact does not match the pinned sha256"
    tar -xjf "$WORK/$pcre_file" -C "$dep_pcre2"
    [ -f "$dep_pcre2/lib/libpcre2-8.0.dylib" ] || die "pcre2 artifact has no libpcre2-8.0.dylib"

    say "${GREEN}🌊 Building ${arch}${RESET}"
    (
        cd "$SRC"
        make clean >/dev/null 2>&1 || true
        make -j"$(sysctl -n hw.ncpu)" "${MAKE_VARS_BASE[@]}" \
            USE_LIBPCRE2=YesPlease LIBPCREDIR="$dep_pcre2" \
            CFLAGS="$cflags" LDFLAGS="$ldflags" prefix="$tree"
        make -j"$(sysctl -n hw.ncpu)" "${MAKE_VARS_BASE[@]}" \
            USE_LIBPCRE2=YesPlease LIBPCREDIR="$dep_pcre2" \
            CFLAGS="$cflags" LDFLAGS="$ldflags" prefix="$tree" install >/dev/null
    )

    # git 的 Makefile 会把 $(prefix) 直接替换进三个**文本**脚本；而我们的 prefix 是
    # mktemp 出来的目录，编完就删，于是这三处指向一个不存在的路径。
    # install_name_tool 只管 Mach-O，改不到文本，所以只能在构建时重写：
    #   git-instaweb   默认 root      → 按脚本自身位置推 ../../share/gitweb
    #   git-sh-i18n    TEXTDOMAINDIR  → 按 GIT_EXEC_PATH 推（NLS 已关，本身是死代码）
    #   gitweb.cgi     $GIT           → FindBin 推 ../../bin/git
    python3 - "$tree" <<'PYEOF'
import pathlib, re, sys

tree = pathlib.Path(sys.argv[1])
prefix = str(tree)
# Path 会把 // 归一成 /，而 $TMPDIR 自带尾斜杠：二进制里可能是一者或另一者。
prefix_bytes_set = {prefix.encode(), str(tree).encode()}
changed = []


def rewrite(rel, pattern, replacement):
    path = tree / rel
    text = path.read_text()
    new_text, count = re.subn(pattern, replacement, text)
    if count == 0:
        raise SystemExit(f"pattern not found in {rel}: {pattern[:70]}")
    path.write_text(new_text)
    changed.append(f"{rel}({count})")


# 1) 默认 root：改成按脚本自身位置推（放 share/gitweb 的相对位置）
rewrite("libexec/git-core/git-instaweb",
        r"# Default is /[^\n]*/share/gitweb",
        "# Default is share/gitweb, resolved relative to this script")
rewrite("libexec/git-core/git-instaweb",
        r"""root='/[^']*/share/gitweb'""",
        'root="$(cd "$(dirname "$0")/../../share/gitweb" && pwd)"')

# 2) TEXTDOMAINDIR：按 GIT_EXEC_PATH 推（NLS 已关，本身是死代码，但不能留死路径）
rewrite("libexec/git-core/git-sh-i18n",
        r'TEXTDOMAINDIR="/[^"]*/share/locale"',
        'TEXTDOMAINDIR="${GIT_EXEC_PATH%/}/../share/locale"')

# 3) gitweb.cgi 的 $GIT：FindBin 推（cgi 的 cwd 不可靠，不能靠相对 cwd）
gitweb = tree / "share/gitweb/gitweb.cgi"
text = gitweb.read_text()
text, count = re.subn(r'our \$GIT = "/[^"]*/bin/git";',
                      'our $GIT = "$FindBin::Bin/../../bin/git";', text)
if count == 0:
    raise SystemExit("gitweb.cgi: $GIT 定义没找到")
if "use FindBin;" not in text:
    text, added = re.subn(r"^use strict;\nuse warnings;\n",
                          "use strict;\nuse warnings;\nuse FindBin;\n", text, count=1, flags=re.M)
    if added != 1:
        raise SystemExit("gitweb.cgi: 没能在 use 区插入 use FindBin")
gitweb.write_text(text)
changed.append("share/gitweb/gitweb.cgi")

# 兜底：文本文件里不该再有本次构建目录。
#
# 只看文本（跳过 Mach-O）是刻意的：git 用 RUNTIME_PREFIX 运行时自己算 exec path，
# 但编译期必须留一个兜底前缀 —— 那个字符串就嵌在二进制里，内容正是本次构建目录。
# 它只在「算不出自己的路径」时才会被用到（见 exec-cmd.c 的补丁），删不掉也不必删。
# selfbuilt_check.sh 的同类检查同样用 grep -I 跳过二进制，两边口径一致。
MACHO_MAGICS = {b"\xca\xfe\xba\xbe", b"\xbe\xba\xfe\xca",
                b"\xfe\xed\xfa\xce", b"\xce\xfa\xed\xfe",
                b"\xfe\xed\xfa\xcf", b"\xcf\xfa\xed\xfe"}
leaked = []
for p in tree.rglob("*"):
    if not p.is_file() or p.is_symlink():
        continue
    data = p.read_bytes()
    if data[:4] in MACHO_MAGICS:
        continue
    if any(n in data for n in prefix_bytes_set):
        leaked.append(str(p.relative_to(tree)))
if leaked:
    raise SystemExit(f"build prefix still present in text files: {leaked}")

print("  rewrote:", ", ".join(changed))
PYEOF

    say "${GREEN}🌊 Rewriting @rpath references${RESET}"
    rewrite_rpath "$tree" "$stage_root"

    mw_relocate_stage "$stage_root"
    sign_and_dedupe "$tree"

    mkdir -p "$OUT"
    local archive="$OUT/${NAME}@${VERSION}.${tag}.tar.bz2"
    tar cjf "$archive" -C "$tree" bin libexec share

    # 历史遗留的系统第三方库（libz/libiconv/libcurl/libexpat）尚未迁移到
    # SeaLane deps，所以这里不开 --strict-system-libs；其余闸门照常。
    bash "$HERE/../scripts/selfbuilt_check.sh" "$archive" \
        --arch "$arch" --max-minos "$(mw_deployment_target "$arch")" \
        --tree --main bin/git || die "artifact failed the upload gates"
}

build_one arm64 arm64
build_one amd64 x86_64

say ""
say "${GREEN}🌊 Artifacts in $OUT${RESET}"
for file in "$OUT/${NAME}@${VERSION}.macos-arm64.tar.bz2" "$OUT/${NAME}@${VERSION}.macos-amd64.tar.bz2"; do
    printf '  %-28s %10s B  %s\n' "$(basename "$file")" "$(stat -f%z "$file")" \
        "$(shasum -a 256 "$file" | cut -d' ' -f1)"
done
say ""
say "下一步：上传到 SummerwaveOrg/Bottle 的 git Release（tag=git），回填记录里的"
say "        sha256 / deps（pcre2@${PCRE2_VERSION}）/ 保留 install: \"tree\"。"
