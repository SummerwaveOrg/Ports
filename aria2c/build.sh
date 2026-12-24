#!/bin/bash

# aria2c/build.sh —— 可复现地编出 aria2c 的两个架构（功能完整版）
#
# 上游：https://github.com/aria2/aria2
# 产物：aria2c@<版本>.macos-<arch>.tar.bz2（单文件、binary 安装形态）
#
# 三条约束，别改：
#   1. 固定上游 tag（release-1.37.0），不要跟 master —— 索引里的 sha256 对应的是
#      某一次具体构建；
#   2. 两个架构分别编，不要出 universal：MacWave 的索引是「每架构一个产物」；
#   3. 顺序只能是「编 → 重定位 → 签名 → 打包」。
#
# 依赖面：功能完整版。所有第三方库都来自 SeaLane 的 kind: deps（Bottle 产物），
# 不再链 /usr/lib 下 Apple 自带的 libz：
#   libssh2  -> SFTP                 （自身依赖 openssl + libzlib）
#   libexpat -> Metalink
#   c-ares   -> 异步 DNS
#   libsqlite-> --load-cookies 的 SQLite 数据库
#   libzlib  -> zlib（gzip 内容编码）
# TLS 仍走 appletls（Secure Transport），摘要走 CommonCrypto（不引 nettle/gcrypt/gmp）。
# 依赖的版本/sha256 必须与 SeaLane 的记录一致；改版本时两处一起改。
#
# 用法：bash aria2c/build.sh [上游 tag] [输出目录]
# 依赖：Xcode 命令行工具（clang、make、codesign、lipo、vtool）、pkg-config、gh

set -eE
set -u
set -o pipefail

TAG="${1:-release-1.37.0}"
OUT="${2:-$PWD/out}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VERSION="${TAG#release-}"

RED_BOLD='\033[1;31m'
GREEN='\033[32m'
RESET='\033[0m'

say() { printf '%b\n' "$*"; }
die() { printf '%b\n' "${RED_BOLD}🌊 Error: $*${RESET}" >&2; exit 1; }
FETCH="$HERE/../scripts/fetch.sh"
[ -f "$FETCH" ] || die "fetch.sh not found: $FETCH"
# 公共构建环境：地板 / -arch / -isysroot / -headerpad / 安装前缀。别自己再写一遍。
BUILD_ENV="$HERE/../scripts/build-env.sh"
[ -f "$BUILD_ENV" ] || die "build-env.sh not found: $BUILD_ENV"
# shellcheck source=../scripts/build-env.sh
source "$BUILD_ENV"

for tool in make clang lipo codesign vtool curl pkg-config shasum; do
    command -v "$tool" >/dev/null 2>&1 || die "$tool not found (install the Xcode command line tools)"
done

BOTTLE_REPO="${BOTTLE_REPO:-SummerwaveOrg/Bottle}"

# 依赖闭包（SeaLane kind: deps 的 Bottle 产物）。
# 格式：<名> <版本> <arm64 sha256> <amd64 sha256>
DEPS=(
    "libssh2 1.11.1 2af27179457058fb928e94dae58ea25634ce0ec6c41a50e6899111ef9d3abf8e 828f319400b79e614462c93810fabb3dc7a443986135fc97fd2a6342be29fe2a"
    "libexpat 2.11.0 a59293cbb873db4d748c913eba7dab3a36c4e6de86f641f5cf022a0c31fc46a7 88ebfb5ad593a1415a65c43b6fcdd8f1a012b87afbedcd1114b844f11a4a23bf"
    "c-ares 1.34.9 3a890998d5fcfca9d9dac483d7addbbac695d148823a53157bedea4cadb654e3 2e3c06b4e9b13bf84e26a2c1ea6790889e0c06c2712086a168fdd1792c9fb0db"
    "libsqlite 3.55.0 9f7211f2a5181fd68e5be1e25bc607882d63667d73b73402523c9e00173b734e bfd057f6c41d5eb1a14c4c5d4ec0409cf11d5db9d870be6c690cb0cef6ea2a7c"
    "libzlib 1.3.2 3713c17a791ac27802d56a9ae8d96cf2d4f35f14322a17f4daf31ea5d73ac0f6 1a291a597fba3e30542808a3b78decec11b97bc535f2d1809b6f2f436d90e01f"
    # libssh2 的运行时传递依赖：不进 aria2c 记录的 deps（由 libssh2 记录声明），
    # 但要摆进 staging 树，relocate_rpath.py 才能验证/改写引用。
    "openssl 3.6.5 ca167c1216ba94a17d84e1aef43a79b65591245e5bcdbb7e1753730d33118b98 20847d46de1feec509262fadde55ae56c70aa2c2ebf7a61ee382b9cc972afaa3"
)

WORK="$(mktemp -d "${TMPDIR:-/tmp}/aria2-build.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

say "${GREEN}🌊 Downloading aria2 ${VERSION}${RESET}"
bash "$FETCH" \
    "https://github.com/aria2/aria2/releases/download/${TAG}/aria2-${VERSION}.tar.gz" "$WORK/aria2.tar.gz"
tar xzf "$WORK/aria2.tar.gz" -C "$WORK"
SRC="$WORK/aria2-${VERSION}"
[ -d "$SRC" ] || die "unpacked directory not found: $SRC"

# libexpat / libzlib 的运行时载荷只留了 dylib（include/ 与 .pc 被剪掉了），
# 编译期头文件从同版本的上游源码包里取 —— 只是构建输入，不进索引。
say "${GREEN}🌊 Fetching headers (expat 2.11.0, zlib 1.3.2)${RESET}"
bash "$FETCH" "https://github.com/libexpat/libexpat/releases/download/R_2_11_0/expat-2.11.0.tar.xz" \
    "$WORK/expat.tar.xz" || die "cannot download expat headers"
mkdir -p "$WORK/hdr-expat"
tar -xJf "$WORK/expat.tar.xz" -C "$WORK/hdr-expat"
EXPAT_INC="$(find "$WORK/hdr-expat" -type f -name expat.h -exec dirname {} \; | head -1)"
[ -f "$EXPAT_INC/expat.h" ] || die "expat.h not found in the source tarball"

bash "$FETCH" "https://github.com/madler/zlib/releases/download/v1.3.2/zlib-1.3.2.tar.gz" \
    "$WORK/zlib.tar.gz" || die "cannot download zlib headers"
mkdir -p "$WORK/hdr-zlib"
tar -xzf "$WORK/zlib.tar.gz" -C "$WORK/hdr-zlib"
ZLIB_INC="$(find "$WORK/hdr-zlib" -type f -name zlib.h -exec dirname {} \; | head -1)"
[ -f "$ZLIB_INC/zlib.h" ] || die "zlib.h not found in the source tarball"

write_pc() { # <file> <name> <version> <prefix> <includedir> <lib>
    local file="$1" name="$2" version="$3" prefix="$4" include="$5" lib="$6"
    mkdir -p "$(dirname "$file")"
    cat > "$file" <<EOF
prefix=$prefix
libdir=\${prefix}/lib
includedir=$include

Name: $name
Description: SeaLane dependency $name, staged for the aria2c build
Version: $version
Libs: -L\${libdir} -l$lib
Cflags: -I\${includedir}
EOF
}

build_one() {
    local arch="$1" host="$2" tag="$3"
    local dir="$WORK/build-$arch"
    local stage="$WORK/root-$arch"
    local tree="$stage/Shore/aria2c/$VERSION"
    local pc="$WORK/pc-$arch"
    mkdir -p "$dir" "$tree" "$pc" "$WORK/dl-$arch"

    say "${GREEN}🌊 Staging deps for ${arch}${RESET}"
    local spec name version sha_arm sha_amd sha file dest
    for spec in "${DEPS[@]}"; do
        read -r name version sha_arm sha_amd <<< "$spec"
        sha="$sha_arm"
        [ "$arch" = "amd64" ] && sha="$sha_amd"
        file="${name}@${version}.macos-${arch}.tar.bz2"
        dest="$stage/Shore/${name}/${version}"
        mkdir -p "$dest"
        bash "$FETCH" "https://github.com/${BOTTLE_REPO}/releases/download/${name}/${file}" \
            "$WORK/dl-$arch/$file" >/dev/null || die "cannot download $file"
        echo "$sha  $WORK/dl-$arch/$file" | shasum -a 256 -c - >/dev/null \
            || die "$file does not match the pinned sha256"
        tar -xjf "$WORK/dl-$arch/$file" -C "$dest"
        rm -f "$WORK/dl-$arch/$file"
    done

    # 这两份运行时载荷没留无版本号的链接（libexpat.dylib / libz.dylib），-lexpat / -lz
    # 找不到；只在 staging 里补链接（不随产物分发）。
    local expat="$stage/Shore/libexpat/2.11.0"
    local zlib="$stage/Shore/libzlib/1.3.2"
    [ -e "$expat/lib/libexpat.dylib" ] || ln -s libexpat.1.dylib "$expat/lib/libexpat.dylib"
    [ -e "$zlib/lib/libz.dylib" ] || ln -s libz.1.dylib "$zlib/lib/libz.dylib"

    say "${GREEN}🌊 Writing pkg-config files for ${arch}${RESET}"
    write_pc "$pc/libssh2.pc" libssh2 1.11.1 \
        "$stage/Shore/libssh2/1.11.1" "$stage/Shore/libssh2/1.11.1/include" ssh2
    write_pc "$pc/expat.pc" expat 2.11.0 "$expat" "$EXPAT_INC" expat
    write_pc "$pc/libcares.pc" c-ares 1.34.9 \
        "$stage/Shore/c-ares/1.34.9" "$stage/Shore/c-ares/1.34.9/include" cares
    write_pc "$pc/sqlite3.pc" SQLite 3.55.0 \
        "$stage/Shore/libsqlite/3.55.0" "$stage/Shore/libsqlite/3.55.0/include" sqlite3
    write_pc "$pc/zlib.pc" zlib 1.3.2 "$zlib" "$ZLIB_INC" z

    say "${GREEN}🌊 Building ${arch}${RESET}"
    local args=(
        --prefix="$dir/prefix"
        # TLS 走 Secure Transport（appletls），摘要走 CommonCrypto
        --with-appletls --without-gnutls --without-openssl
        --without-libnettle --without-libgcrypt --without-libgmp
        # 功能完整：Metalink 用 expat（比 libxml2 轻）；其余四个直接补回
        --without-libxml2 --with-libexpat
        --with-libcares --with-libssh2 --with-sqlite3 --with-libz
        --disable-nls
    )
    (
        cd "$dir"
        # 地板、-arch、-isysroot、-headerpad 全部由 build-env.sh 给。
        mw_build_env "$arch"
        export CFLAGS="$CFLAGS -O2" CXXFLAGS="$CXXFLAGS -O2"
        export PKG_CONFIG_PATH="$pc" PKG_CONFIG_LIBDIR="$pc"
        if [ "$arch" = "arm64" ]; then
            "$SRC/configure" "${args[@]}"
        else
            "$SRC/configure" --host=x86_64-apple-darwin "${args[@]}"
        fi
        make -j"$(sysctl -n hw.ncpu)"
    )

    # 运行时布局：Shore/aria2c/<版本>/aria2c 与 Shore/<依赖>/<版本>/lib 同构，
    # relocate_rpath.py 才能算出正确的 @loader_path 相对路径。
    cp "$dir/src/aria2c" "$tree/aria2c"

    say "${GREEN}🌊 Relocating and signing ${arch}${RESET}"
    python3 "$MW_RELOCATE" "$stage" || die "relocation failed"
    python3 "$MW_RELOCATE" "$stage" --check || die "stage is still not position-independent"
    codesign --force --sign - "$tree/aria2c"

    mkdir -p "$OUT"
    local archive="$OUT/aria2c@${VERSION}.macos-${arch}.tar.bz2"
    tar cjf "$archive" -C "$tree" aria2c

    bash "$HERE/../scripts/selfbuilt_check.sh" "$archive" \
        --arch "$arch" --max-minos "$(mw_deployment_target "$arch")" \
        --strict-system-libs || die "artifact failed the upload gates"
    lipo -archs "$tree/aria2c"
}

build_one arm64 native arm64
build_one amd64 x86_64-apple-darwin x86_64

say ""
say "${GREEN}🌊 Artifacts in $OUT${RESET}"
for file in "$OUT/aria2c@${VERSION}.macos-arm64.tar.bz2" "$OUT/aria2c@${VERSION}.macos-amd64.tar.bz2"; do
    printf '  %-36s %10s B  %s\n' "$(basename "$file")" "$(stat -f%z "$file")" \
        "$(shasum -a 256 "$file" | cut -d' ' -f1)"
done
say ""
say "下一步：上传到 ${BOTTLE_REPO} 的 aria2c Release，并在 SeaLane 的两条记录里回填"
say "        sha256，加上 deps（libssh2@1.11.1 / libexpat@2.11.0 / c-ares@1.34.9 /"
say "        libsqlite@3.55.0 / libzlib@1.3.2）—— 保留 install 缺省（binary）。"
