#!/bin/sh
# Envia el estado de un repo a PhoneBox, un widget "Pushed value" por cada dato.
# Todos los repos usan las mismas keys: el ultimo que envia es el que se ve.
# Uso: monitor.sh [ruta]                 -> un envio (default: repo del directorio actual)
#      monitor.sh --watch [s] [ruta]     -> envia cada s segundos (default 10)
#      monitor.sh --on-save [ruta]       -> envia cada vez que guardas un archivo (inotify-tools);
#                                           sin ruta vigila todos los repos de config.json
#      (--repo <ruta> tambien se acepta, por compatibilidad con hooks viejos)
#
# Keys: cada widget usa "<key_prefix>-<nombre>" (ej: git-branch, git-staged),
# salvo que en config.json le pongas una "key" propia en widgets.<nombre>.key.
# Con "enabled": false un widget deja de enviarse.
# "repos" (config.json) lo usan install-hooks.sh y --on-save sin ruta.
# "watch_exclude" (config.json): nombres de carpetas que --on-save ignora (ej: dist, build).
# --on-save no reenvia si lo que muestran los widgets ya es exactamente lo mismo
# (se vuelve a enviar igual pasados 5 min, por si PhoneBox se reinicio).

# Colores por nivel (editables)
C_OK="#30a46c"
C_WARN="#f5a524"
C_ERR="#e5484d"

DIR=$(cd "$(dirname "$0")" && pwd)
CONFIG="$DIR/config.json"

command -v jq >/dev/null   || { echo "falta jq" >&2; exit 1; }
command -v curl >/dev/null || { echo "falta curl" >&2; exit 1; }
[ -f "$CONFIG" ]           || { echo "falta $CONFIG" >&2; exit 1; }

URL=$(jq -r '.phonebox_url' "$CONFIG")
TIMEOUT=$(jq -r '.request_timeout // 5' "$CONFIG")

# Ultimo estado enviado (de cualquier repo: todos comparten las mismas keys)
CACHE="${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}/phonebox-monitor-$(id -u).last"

# Carpetas que --on-save no vigila, como alternativa de regex ("a|b|c")
EXCLUDE_DIRS=$(jq -r '(.watch_exclude // ["node_modules","dist","build","target","__pycache__",".venv","venv",".next",".cache","coverage"])
    | map(gsub("\\.";"\\.")) | join("|")' "$CONFIG")
[ -n "$EXCLUDE_DIRS" ] || EXCLUDE_DIRS='^$'   # lista vacia: no excluye ninguna

# push TTL REPO [1]  (TTL=0: el valor no expira; con 1 como 3er arg, no envia si no cambio nada)
push() {
    data=$(sh "$DIR/git.sh" "$2") || return 1

    # Si los widgets ya muestran exactamente esto (mismo estado, misma config), no hay nada
    # que enviar: se ahorra el jq y los curl.
    sig="$data$(cat "$CONFIG")"
    if [ "$3" = 1 ] && [ "$(cat "$CACHE" 2>/dev/null)" = "$sig" ] \
       && [ -n "$(find "$CACHE" -mmin -5 2>/dev/null)" ]; then
        return 0
    fi

    # jq genera una linea por widget: "<key>\t<payload json>"
    lines=$(echo "$data" | jq -r --slurpfile cfg "$CONFIG" --argjson ttl "$1" \
        --arg ok "$C_OK" --arg warn "$C_WARN" --arg err "$C_ERR" '
        def color($l): if $l == "error" then $err elif $l == "warn" then $warn else $ok end;
        def lvl($n; $l): if $n > 0 then $l else "ok" end;
        def w($title; $icon; $value; $sub; $level):
            {title: $title, icon: $icon, color: color($level),
             value: ($value | tostring), sub: $sub, level: $level}
            | with_entries(select(.value != null))
            + (if $ttl > 0 then {ttl: $ttl} else {} end);

        . as $d
        | ($cfg[0].key_prefix // "git") as $prefix
        | ($cfg[0].widgets // {}) as $cw
        | (if $d.state == "conflicts" then "error" elif $d.state == "dirty" then "warn" else "ok" end) as $sl
        | (if $sl == "error" then "⚠️" elif $sl == "warn" then "✏️" else "✅" end) as $sicon
        | {
            repo:      w($d.repo;                       "⛁";$d.repo;    null; "ok"),
            branch:    w($d.repo;                 "🌿"; $d.branch;    null; "ok"),
            state:     w("\($d.repo) · estado";   $sicon; $d.state;   null; $sl),
            staged:    w("\($d.repo) · staged";   "📦"; $d.staged;    null; lvl($d.staged; "warn")),
            modified:  w("\($d.repo) · modified"; "✏️"; $d.modified;  null; lvl($d.modified; "warn")),
            conflicts: w("\($d.repo) · conflicts"; "⚠️"; $d.conflicts; null; lvl($d.conflicts; "error")),
            ahead:     w("\($d.repo) · ahead";    "⬆️"; $d.ahead;     null; lvl($d.ahead; "warn")),
            behind:    w("\($d.repo) · behind";   "⬇️"; $d.behind;    null; lvl($d.behind; "warn")),
            commit:    w("\($d.repo) · commit";   "🔖"; "\($d.commit.subject) (\($d.commit.when))";
                         $d.commit.hash; "ok")
          }
        | to_entries[]
        | . as $e
        | select(($cw[$e.key].enabled // true) != false)
        | ($cw[$e.key].key // "") as $k
        | [ (if $k == "" then "\($prefix)-\($e.key)" else $k end), ($e.value | tojson) ]
        | join("\t")')

    # un POST por widget, en paralelo; solo se recuerda lo enviado si salieron todos bien
    failf=$(mktemp) && rm -f "$failf"
    echo "$lines" | {
        while IFS=$(printf '\t') read -r key payload; do
            [ -n "$key" ] || continue
            curl -sf -m "$TIMEOUT" -X POST "$URL/api/push/$key" \
                -H "Content-Type: application/json" -d "$payload" >/dev/null \
                || { echo "no se pudo enviar a $URL/api/push/$key" >&2; : > "$failf"; } &
        done
        wait
    }
    if [ -e "$failf" ]; then rm -f "$failf"; else printf '%s' "$sig" > "$CACHE"; fi
}

# resolve RUTA -> ruta absoluta (acepta ~, absolutas, y relativas a esta carpeta)
resolve() {
    case "$1" in
        "~"*) p="$HOME${1#"~"}" ;;
        /*)   p="$1" ;;
        *)    p="$DIR/$1" ;;
    esac
    (cd "$p" 2>/dev/null && pwd -P)
}

# on_save REPO -> un unico inotifywait por repo; los eventos se juntan en un envio
# (1s despues del primero) para no lanzar git/jq/curl por cada archivo tocado
on_save() {
    abs=$(cd "$1" 2>/dev/null && pwd -P) || { echo "no existe: $1" >&2; return 1; }
    # --exclude se compara con la ruta completa: las carpetas de watch_exclude se anclan
    # al repo, para que una carpeta "build" en la ruta del propio repo no lo excluya entero.
    # .git, y los temporales de editores (.swp, ~, .tmp), se ignoran siempre.
    rx=$(printf '%s' "$abs" | sed 's/[][\.*^$+?(){}|\\]/\\&/g')
    excl="(^|/)\.git(/|\$)|^$rx/(.*/)?($EXCLUDE_DIRS)(/|\$)|(\.sw[a-px]|~|\.tmp)\$"
    flag=$(mktemp) && run="$flag.run" && rm -f "$flag"
    inotifywait -mrq --format x -e close_write,create,delete,move \
        --exclude "$excl" "$abs" 2>/dev/null |
    while read -r _; do
        : > "$flag"
        [ -e "$run" ] && continue
        : > "$run"
        (
            sleep 1
            while [ -e "$flag" ]; do rm -f "$flag"; push 0 "$abs" 1; done
            rm -f "$run"
        ) &
    done
}

case "$1" in
    --watch) shift
             interval=10
             case "$1" in ''|*[!0-9]*) ;; *) interval=$1; shift ;; esac
             # ttl = 3 intervalos: si el monitor se corta, los widgets se apagan solos
             while true; do push $((interval * 3)) "${1:-.}"; sleep "$interval"; done ;;
    --on-save) # envia cada vez que se guarda/crea/borra un archivo (requiere inotify-tools)
             # con ruta: vigila ese repo; sin ruta: vigila todos los de config.json
             command -v inotifywait >/dev/null || { echo "falta inotifywait (paquete inotify-tools)" >&2; exit 1; }
             trap 'trap - INT TERM; kill 0' INT TERM
             if [ -n "$2" ]; then
                 push 0 "$2"
                 on_save "$2"
             else
                 repos=$(jq -r '(.repos // [])[]' "$CONFIG")
                 [ -n "$repos" ] || { echo "no hay repos en $CONFIG (campo \"repos\")" >&2; exit 1; }
                 echo "$repos" | {
                     while IFS= read -r r; do
                         p=$(resolve "$r") || { echo "no existe: $r" >&2; continue; }
                         on_save "$p" &
                     done
                     wait
                 }
             fi ;;
    --repo)  push 0 "${2:-.}" ;;
    -*)      echo "uso: $0 [ruta] | --watch [segundos] [ruta] | --on-save [ruta]" >&2; exit 1 ;;
    *)       push 0 "${1:-.}" ;;
esac