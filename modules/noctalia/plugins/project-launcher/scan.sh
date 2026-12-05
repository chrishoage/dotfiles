#!/usr/bin/env bash
# Project scan for the project-launcher plugin.
#
# Usage: scan.sh <maxdepth> <skiphidden 0|1> <n-ignore> <ignore...> <root...>
#
# Per root: root + every descendant dir is a candidate; a dir containing .git is a
# leaf (printed, not descended); ignore-list names are pruned; hidden dirs pruned
# when skiphidden. Output is tab-tagged ("R" repo / "D" dir) then $HOME-relative.
maxd="$1"; shift
skiphidden="$1"; shift
nign="$1"; shift
names=()
i=0
while [ "$i" -lt "$nign" ]; do names+=("$1"); shift; i=$((i+1)); done
roots=("$@")
expr=()
if [ "${#names[@]}" -gt 0 ]; then
  expr+=( "(" )
  f=1
  for n in "${names[@]}"; do
    if [ "$f" -eq 1 ]; then f=0; else expr+=( -o ); fi
    expr+=( -name "$n" )
  done
  expr+=( ")" -prune -o )
fi
if [ "$skiphidden" = "1" ]; then
  expr+=( -type d -name ".*" -prune -o )
fi
expr+=( -type d -exec test -e "{}/.git" ";" -printf "R\t%p\n" -prune -o )
expr+=( -type d -printf "D\t%p\n" )
for rel in "${roots[@]}"; do
  case "$rel" in
    /*) continue ;;
    *..*) continue ;;
  esac
  rootdir="$HOME/$rel"
  [ -d "$rootdir" ] || continue
  find "$rootdir" -maxdepth "$maxd" "${expr[@]}" 2>/dev/null
done | while IFS=$'\t' read -r tag path; do
  printf "%s\t%s\n" "$tag" "${path#$HOME/}"
done | awk -F'\t' '!seen[$2]++'
