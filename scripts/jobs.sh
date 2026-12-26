# Job folders on the clusters, shared by every project (EconTools 2.11; the layout is in ~/Dropbox/WorkingPapers/Clusters/JOBS.md).
# Sourced, not run: a project's jobs/julia_env.sh sets PROJROOT (the project's folder on scratch, e.g. $WORKROOT/ObesityClusters) and
# CLUSTER, then sources this file. Each job is one folder with
#   job.txt   "key: value" lines: project, cluster, kind, name, purpose, submitted, commit, slurm (ids, appended on every
#             (re)submission), command
#   STATUS    one line "<date time> <state> [phase]": queued | running [<done>/<total>] [phase] | done [note] | failed <reason>
# SLURM is the authority on whether a job is alive (a killed job never writes STATUS): scripts/ls.sh combines the two.
#
#   job_new <name> <kind> <purpose> <command>   make $PROJROOT/<area>/<YYYYMMDD-HHMM>-<name> (-2, -3, ... if taken) with logs/,
#                                               job.txt and STATUS queued; print its path. The area is $JOB_AREA: jobs (default)
#                                               or smm (an estimation)
#   job_dir <name | path> [area]                a folder given by path, or the latest $PROJROOT/<area>/<YYYYMMDD-HHMM>-<name>
#                                               (area: jobs by default), so scripts take the short name of a dated folder
#   job_describe <dir> <kind> <name> <purpose> <command>   job.txt in an existing folder (an estimation's), unless it has one
#   job_slurm <dir> <id>...                     append SLURM job ids to job.txt
#   job_status <dir> <state> [phase ...]        write STATUS
#   job_on_exit <dir>                           on a non-zero exit of the calling script: STATUS failed exit <code>
#   job_purpose <config file>                   $DESC, else the config file's first comment line, else asked for at a terminal

job_purpose() {
    local p=${DESC:-}
    [ -z "$p" ] && [ -n "${1:-}" ] && [ -f "$1" ] && p=$(sed -n 's/^#[[:space:]]*//p' "$1" | head -1)
    if [ -z "$p" ] && [ -t 0 ]; then read -r -p "purpose of this job (one line): " p < /dev/tty; fi
    [ -z "$p" ] && { echo "WARNING: no purpose (set DESC=\"...\")" >&2; p=-; }
    printf '%s\n' "$p"
}

job_describe() {
    local dir=$1 kind=$2 name=$3 purpose=$4 cmd=$5 commit
    [ -f "$dir/job.txt" ] && return 0
    commit=$(git rev-parse --short=7 HEAD 2>/dev/null)$( [ -z "$(git status --porcelain --untracked-files=no 2>/dev/null)" ] || echo -dirty)
    {
        printf 'project: %s\n' "$(basename "${PROJROOT:-$dir/../..}")"
        printf 'cluster: %s\n' "${CLUSTER:-$(hostname -s)}"
        printf 'kind: %s\n' "$kind"
        printf 'name: %s\n' "$name"
        printf 'purpose: %s\n' "$purpose"
        printf 'submitted: %s\n' "$(date '+%F %H:%M')"
        printf 'commit: %s (%s)\n' "$commit" "$(git rev-parse --abbrev-ref HEAD 2>/dev/null)"
        printf 'slurm:\n'
        printf 'command: %s\n' "$cmd"
    } > "$dir/job.txt"
}

job_new() {
    local name=$1 kind=$2 purpose=$3 cmd=$4 base dir k=2
    : "${PROJROOT:?PROJROOT is not set (jobs/julia_env.sh)}"
    local area=${JOB_AREA:-jobs}
    base="$PROJROOT/$area/$(date +%Y%m%d-%H%M)-$name"
    dir=$base
    while ! mkdir "$dir" 2>/dev/null; do
        [ -d "$PROJROOT/$area" ] || mkdir -p "$PROJROOT/$area" || return 1
        [ -e "$dir" ] && { dir=$base-$k; k=$((k + 1)); }
    done
    mkdir -p "$dir/logs"
    job_describe "$dir" "$kind" "$name" "$purpose" "$cmd"
    job_status "$dir" queued
    printf '%s\n' "$dir"
}

job_dir() {
    local arg=$1 area=${2:-jobs} d=[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]-[0-9][0-9][0-9][0-9] m n
    [ -d "$arg" ] && { (cd "$arg" && pwd); return 0; }
    m=$(ls -d "$PROJROOT/$area"/$d-"$arg" "$PROJROOT/$area"/$d-"$arg"-[0-9]* 2>/dev/null | sort)
    [ -n "$m" ] || { echo "no folder $arg, and no $PROJROOT/$area/<YYYYMMDD-HHMM>-$arg" >&2; return 1; }
    n=$(printf '%s\n' "$m" | wc -l)
    m=$(printf '%s\n' "$m" | tail -1)
    [ "$n" -gt 1 ] && echo "note: $n folders named $arg in $area; using the latest, $(basename "$m")" >&2
    printf '%s\n' "$m"
}

job_slurm() {
    local dir=$1; shift
    [ $# -gt 0 ] && [ -f "$dir/job.txt" ] || return 0
    awk -v ids="$*" '/^slurm:/ { sub(/[[:space:]]*$/, ""); $0 = $0 " " ids; found = 1 } { print } END { if (!found) print "slurm: " ids }' \
        "$dir/job.txt" > "$dir/job.txt.tmp" && mv "$dir/job.txt.tmp" "$dir/job.txt"
}

job_status() {
    local dir=$1; shift
    printf '%s %s\n' "$(date '+%F %H:%M')" "$*" > "$dir/STATUS"
}

job_on_exit() {
    trap "rc=\$?; [ \$rc -eq 0 ] || job_status '$1' failed exit \$rc" EXIT
}
