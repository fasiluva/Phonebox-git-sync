#!/bin/sh
# Instala hooks de git (post-commit, post-checkout, post-merge) que llaman a monitor.sh.
# Uso: sh <carpeta>/install-hooks.sh   (desde cualquier lugar del repo)

DIR=$(cd "$(dirname "$0")" && pwd)
NAME=$(basename "$DIR")
cd "$DIR/.." || exit 1

HOOKS=$(git rev-parse --git-path hooks) || exit 1
mkdir -p "$HOOKS"

for hook in post-commit post-checkout post-merge; do
    f="$HOOKS/$hook"
    [ -f "$f" ] || printf '#!/bin/sh\n' > "$f"
    grep -q "$NAME/monitor.sh" "$f" ||
        echo "sh \"\$(git rev-parse --show-toplevel)/$NAME/monitor.sh\" >/dev/null 2>&1 &" >> "$f"
    chmod +x "$f"
done

# Evita que la carpeta del monitor cuente como "untracked"
EXCLUDE=$(git rev-parse --git-path info/exclude)
grep -qx "$NAME/" "$EXCLUDE" 2>/dev/null || echo "$NAME/" >> "$EXCLUDE"

echo "hooks instalados en $HOOKS"