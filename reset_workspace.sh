#!/bin/bash
# 恢复 workspace 到有 bug 的原始版本（实验前执行）
DIR="$(cd "$(dirname "$0")" && pwd)"

# 清空 workspace 目录（保留目录本身）
rm -f "$DIR/workspace/"*.py "$DIR/workspace/"*.bak
rm -rf "$DIR/workspace/__pycache__"

# 从 *_original.py 拷贝回去
for f in "$DIR"/*_original.py; do
    base=$(basename "$f" | sed 's/_original//')
    cp "$f" "$DIR/workspace/$base"
done

echo "Workspace restored to original (buggy) state."
