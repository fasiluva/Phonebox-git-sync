#!/bin/sh
# Instala hooks de git (post-commit, post-checkout, post-merge, post-rewrite) en los repos de
# config.json ("repos"). Cada hook llama a monitor.sh, que se ejecuta desde donde
# esta ESTA carpeta: no hay que copiar nada a los repos.
# Uso: sh install-hooks.sh                -> todos los repos de config.json
#      sh install-hooks.sh <ruta> [...]  -> solo esos repos
# Es idempotente: se puede correr de nuevo cada vez que agregues un repo.

DIR=$(cd "$(dirname "$0")" && pwd)
CONFIG="$DIR/config.json"
MONITOR="$DIR/monitor.sh"

command -v jq >/dev/null || { echo "falta jq" >&2; exit 1; }
[ -f "$CONFIG" ]         || { echo "falta $CONFIG" >&2; exit 1; }

# resolve RUTA -> ruta absoluta (acepta ~, absolutas, y relativas a esta carpeta)
resolve() {
    case "$1" in
        "~"*) p="$HOME${1#"~"}" ;;
        /*)   p="$1" ;;
        *)    p="$DIR/$1" ;;
    esac
    (cd "$p" 2>/dev/null && pwd -P)
}

install_repo() {
    repo=$(resolve "$1") || { echo "no existe: $1" >&2; return 1; }
    git -C "$repo" rev-parse --is-inside-work-tree >/dev/null 2>&1 \
        || { echo "no es un repo git: $repo" >&2; return 1; }

    hooks=$(git -C "$repo" rev-parse --git-path hooks) || return 1
    case "$hooks" in /*) ;; *) hooks="$repo/$hooks" ;; esac
    mkdir -p "$hooks"

    for hook in post-commit post-checkout post-merge post-rewrite; do
        f="$hooks/$hook"
        [ -f "$f" ] || printf '#!/bin/sh\n' > "$f"
        grep -qF "$MONITOR" "$f" ||
            echo "sh \"$MONITOR\" \"\$(git rev-parse --show-toplevel)\" >/dev/null 2>&1 &" >> "$f"
        chmod +x "$f"
    done
    echo "hooks instalados en $hooks"
}

if [ $# -gt 0 ]; then
    for r in "$@"; do install_repo "$r"; done
else
    repos=$(jq -r '(.repos // [])[]' "$CONFIG")
    [ -n "$repos" ] || { echo "no hay repos en $CONFIG (campo \"repos\")" >&2; exit 1; }
    echo "$repos" | while IFS= read -r r; do install_repo "$r"; done
fi