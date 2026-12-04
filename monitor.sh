#!/bin/sh
# Envia el estado de un repo a PhoneBox, un widget "Pushed value" por cada dato.
# Todos los repos usan las mismas keys: el ultimo que envia es el que se ve.
# Uso: monitor.sh [ruta]                 -> un envio (default: repo del directorio actual)
#      monitor.sh --watch [s] [ruta]     -> envia cada s segundos (default 10)
#      (--repo <ruta> tambien se acepta, por compatibilidad con hooks viejos)
#
# Keys: cada widget usa "<key_prefix>-<nombre>" (ej: git-branch, git-staged),
# salvo que en config.json le pongas una "key" propia en widgets.<nombre>.key.
# Con "enabled": false un widget deja de enviarse.
# La lista "repos" de config.json la usa install-hooks.sh, no este script.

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

# push TTL REPO  (TTL=0: el valor no expira)
push() {
    data=$(sh "$DIR/git.sh" "$2") || return 1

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

    # un POST por widget, en paralelo
    echo "$lines" | {
        while IFS=$(printf '\t') read -r key payload; do
            [ -n "$key" ] || continue
            curl -sf -m "$TIMEOUT" -X POST "$URL/api/push/$key" \
                -H "Content-Type: application/json" -d "$payload" >/dev/null \
                || echo "no se pudo enviar a $URL/api/push/$key" >&2 &
        done
        wait
    }
}

case "$1" in
    --watch) shift
             interval=10
             case "$1" in ''|*[!0-9]*) ;; *) interval=$1; shift ;; esac
             # ttl = 3 intervalos: si el monitor se corta, los widgets se apagan solos
             while true; do push $((interval * 3)) "${1:-.}"; sleep "$interval"; done ;;
    --repo)  push 0 "${2:-.}" ;;
    -*)      echo "uso: $0 [ruta] | --watch [segundos] [ruta]" >&2; exit 1 ;;
    *)       push 0 "${1:-.}" ;;
esac