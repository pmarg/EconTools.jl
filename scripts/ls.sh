#!/bin/bash
# List job folders and their state (EconTools 2.11; the layout is in ~/Dropbox/WorkingPapers/Clusters/JOBS.md, the files in jobs.sh).
# Usage: ls.sh [--active] [--all] [root ...]
#   root      a project's folder on scratch ($PROJROOT, the default) or a local download folder (e.g. results/jobs)
#   --all     every project under $WORKROOT (the folders next to $PROJROOT)
#   --active  only queued and running jobs
# A job is a folder with a job.txt two or three levels below a root (jobs/<folder>, smm/<name>, <cluster>/<folder>), outside legacy/.
# Its state comes from SLURM (sacct, for the ids in job.txt) while it is queued or running, and from STATUS once it has ended; a job
# that SLURM ended but whose STATUS still says running died without writing it (killed, time limit). Columns: submitted, folder,
# state, kind, purpose; "+" after the folder: packed for download (<cluster>-<folder>.tgz or <folder>.tgz next to it).
set -uo pipefail
ACTIVE=0; ALL=0; ROOTS=()
for a in "$@"; do
    case "$a" in
        --active) ACTIVE=1 ;;
        --all) ALL=1 ;;
        -h|--help) sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) ROOTS+=("$a") ;;
    esac
done
if [ $ALL = 1 ]; then
    for d in "${WORKROOT:?WORKROOT is not set}"/*/; do [ -d "$d/jobs" ] || [ -d "$d/smm" ] && ROOTS+=("${d%/}"); done
fi
[ ${#ROOTS[@]} -eq 0 ] && ROOTS=("${PROJROOT:?PROJROOT is not set: give a root}")
HAVE_SACCT=0; command -v sacct > /dev/null 2>&1 && HAVE_SACCT=1

field() { sed -n "s/^$1:[[:space:]]*//p" "$2" | head -1; }

# job.txt written before the shared format (ObesityClusters, 17-26 December 2026): "config <file>", "started|submitted <date>",
# "slurm job <id>" or "array <id> (...)" and "summary <id>"
legacy_fields() {
    local f=$1
    kind=grid
    purpose=$(sed -n 's/^config[[:space:]]*//p' "$f" | head -1); purpose=${purpose:+grid $(basename "$purpose" .txt)}
    submitted=$(sed -E -n 's/^(started|submitted)[[:space:]]*([0-9-]+ [0-9]+:[0-9]+).*/\2/p' "$f" | head -1)
    ids=$(sed -n -e 's/^slurm job[[:space:]]*\([0-9]*\).*/\1/p' -e 's/^array[[:space:]]*\([0-9]*\).*/\1/p' -e 's/^summary[[:space:]]*\([0-9]*\).*/\1/p' "$f" | tr '\n' ' ')
}

# SLURM's view of the ids: queued, running [<n>/<tasks>], ended ok, ended <states>, or nothing
slurm_state() {
    [ $HAVE_SACCT = 1 ] && [ -n "$1" ] || return 0
    sacct -n -X -P -j "$(echo $1 | tr ' ' ',')" --format=State 2>/dev/null | awk '
        { s = $1; n++; if (s == "PENDING") p++; else if (s == "RUNNING" || s == "COMPLETING") r++; else if (s == "COMPLETED") c++; else { bad[s]++; b++ } }
        END {
            if (n == 0) exit
            if (r > 0) { printf "running"; if (n > 1) printf " %d/%d tasks", r, n; print ""; exit }
            if (p > 0) { print "queued"; exit }
            if (b == 0) { print "ended ok"; exit }
            printf "ended"; for (s in bad) printf " %s", s; print ""
        }'
}

rows() {
for root in "${ROOTS[@]}"; do
    root=${root%/}
    find "$root" -mindepth 2 -maxdepth 3 -name job.txt -not -path '*/legacy/*' -not -path '*/rounds/*' 2>/dev/null | while read -r f; do
        dir=$(dirname "$f")
        if grep -q '^kind:' "$f"; then
            kind=$(field kind "$f"); purpose=$(field purpose "$f"); submitted=$(field submitted "$f"); ids=$(field slurm "$f")
        else
            legacy_fields "$f"
        fi
        status=""; [ -f "$dir/STATUS" ] && status=$(cut -d' ' -f3- "$dir/STATUS")
        slurm=$(slurm_state "$ids")
        case "$slurm" in
            running*) case "$status" in running*) state=$status ;; *) state=$slurm ;; esac ;;
            queued) state=queued ;;
            "ended ok") case "$status" in done*|failed*) state=$status ;; *) state=done ;; esac ;;
            ended*) case "$status" in done*|failed*) state=$status ;; *) state="died (${slurm#ended })" ;; esac ;;
            *) state=${status:--} ;;
        esac
        if [ $ACTIVE = 1 ]; then case "$state" in queued*|running*) ;; *) continue ;; esac; fi
        name=${dir#"$root"/}; { [ $ALL = 1 ] || [ ${#ROOTS[@]} -gt 1 ]; } && name="$(basename "$root")/$name"
        { [ -f "$dir.tgz" ] || ls "$(dirname "$dir")"/*-"$(basename "$dir")".tgz > /dev/null 2>&1; } && name="$name+"
        printf '%s\t%s\t%s\t%s\t%s\n' "${submitted:--}" "$name" "$state" "${kind:--}" "${purpose:--}"
    done
done
}
ROWS=$(rows | sort)
[ -z "$ROWS" ] && { echo "no jobs under ${ROOTS[*]}"; exit 0; }
W=$(tput cols 2>/dev/null || echo 160)
printf '%s\n' "$ROWS" | awk -F'\t' -v w="$W" '
    { for (i = 1; i <= 5; i++) { c[NR, i] = $i; if (i < 5 && length($i) > m[i]) m[i] = length($i) } }
    END {
        hdr[1] = "submitted"; hdr[2] = "folder"; hdr[3] = "state"; hdr[4] = "kind"; hdr[5] = "purpose"
        for (i = 1; i < 5; i++) if (length(hdr[i]) > m[i]) m[i] = length(hdr[i])
        rest = w - (m[1] + m[2] + m[3] + m[4] + 8); if (rest < 20) rest = 20
        printf "%-*s  %-*s  %-*s  %-*s  %s\n", m[1], hdr[1], m[2], hdr[2], m[3], hdr[3], m[4], hdr[4], hdr[5]
        for (r = 1; r <= NR; r++)
            printf "%-*s  %-*s  %-*s  %-*s  %s\n", m[1], c[r, 1], m[2], c[r, 2], m[3], c[r, 3], m[4], c[r, 4], substr(c[r, 5], 1, rest)
    }'
