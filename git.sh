#!/bin/sh
# Imprime en JSON el estado de un repo git.
# Uso: git.sh [directorio]

cd "${1:-.}" 2>/dev/null || { echo "directorio invalido" >&2; exit 1; }
git rev-parse --is-inside-work-tree >/dev/null 2>&1 || { echo "no es un repo git" >&2; exit 1; }

repo=$(basename "$(git rev-parse --show-toplevel)")

# Una sola llamada a git status: branch, ahead, behind, staged, modified, untracked, conflicts
set -- $(git status --porcelain=v2 --branch | awk '
    /^# branch.oid/  { oid = substr($3, 1, 7) }
    /^# branch.head/ { branch = $3 }
    /^# branch.ab/   { ahead = substr($3, 2); behind = substr($4, 2) }
    /^[12] /         { if (substr($2, 1, 1) != ".") staged++
                       if (substr($2, 2, 1) != ".") modified++ }
    /^u /            { conflicts++ }
    /^\? /           { untracked++ }
    END {
        if (branch == "(detached)") branch = "detached@" oid
        print branch, ahead + 0, behind + 0, staged + 0, modified + 0, untracked + 0, conflicts + 0
    }')
branch=$1 ahead=$2 behind=$3 staged=$4 modified=$5 untracked=$6 conflicts=$7

state=clean
[ $((staged + modified + untracked)) -gt 0 ] && state=dirty
[ "$conflicts" -gt 0 ] && state=conflicts

# Ultimo commit (vacio si el repo aun no tiene commits)
IFS=$(printf '\t') read -r hash subject when <<EOT
$(git log -1 --format='%h%x09%s%x09%cr' 2>/dev/null)
EOT

jq -n \
    --arg repo "$repo" --arg branch "$branch" --arg state "$state" \
    --argjson ahead "$ahead" --argjson behind "$behind" \
    --argjson staged "$staged" --argjson modified "$modified" \
    --argjson untracked "$untracked" --argjson conflicts "$conflicts" \
    --arg hash "$hash" --arg subject "$subject" --arg when "$when" \
    '{repo: $repo, branch: $branch, state: $state,
      ahead: $ahead, behind: $behind,
      staged: $staged, modified: $modified, untracked: $untracked, conflicts: $conflicts,
      commit: {hash: $hash, subject: $subject, when: $when}}'