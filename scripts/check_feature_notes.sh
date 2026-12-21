#!/bin/bash

# check_feature_notes.sh —— 确认每个 build.sh 里关掉的功能都在同目录 notes.md 里有交代。
#
# 背景：aria2c 曾经为了不链系统库关掉了 Metalink / SFTP / SQLite 等，但代价只藏在
# build.sh 的注释里；后来加新包时同类取舍没人登记。规则：每个
# --disable-* / --without-* / NO_* / X=0 形式的开关，都必须在该包的 notes.md 里
# 出现（通常放在「功能取舍」一节），说明关了什么、为什么。
#
# 用法：bash scripts/check_feature_notes.sh

set -u
set -o pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PORTS="$(cd "$HERE/.." && pwd)"

# 构建风格开关：不改变产物对外功能，不需要登记。
IGNORED_PREFIXES=" --disable-dependency-tracking --disable-static --disable-shared --disable-examples --disable-app --disable-python-bindings --disable-samples --disable-libevent-regress --disable-tests --disable-static "
IGNORED_TOKENS=" NO_MACHO NO_YAML "

missing=0
for build in "$PORTS"/*/build.sh; do
    pkg="$(basename "$(dirname "$build")")"
    notes="$(dirname "$build")/notes.md"
    tokens="$(python3 - "$build" <<'PY'
import re, sys
text = open(sys.argv[1], encoding="utf-8").read()
tokens = set(re.findall(r"--(?:disable|without)-[A-Za-z0-9-]+|NO_[A-Z0-9_]+|HAVE_[A-Z0-9_]+=0", text))
print(" ".join(sorted(tokens)))
PY
)"
    [ -n "$tokens" ] || continue
    body=""
    [ -f "$notes" ] && body="$(cat "$notes")"
    for token in $tokens; do
        case "$IGNORED_PREFIXES" in *" $token "*) continue ;; esac
        case "$IGNORED_TOKENS" in *" $token "*) continue ;; esac
        if ! printf '%s\n' "$body" | grep -qF -- "$token"; then
            echo "🌊 $pkg: $token 没有在 notes.md 里登记" >&2
            missing=$((missing + 1))
        fi
    done
done

if (( missing > 0 )); then
    echo "🌊 $missing 项功能取舍未登记；在对应 notes.md 的「功能取舍」一节补上" >&2
    exit 1
fi
echo "🌊 所有功能取舍都已在 notes.md 里登记"
