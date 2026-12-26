# Job folders on the clusters

Several projects share each cluster's scratch, and each project runs on several clusters. A job you submitted last week
is hard to find, and it is hard to tell whether it is still queued, running, finished or dead. EconTools ships two shell
scripts so that every project lays out and lists its jobs the same way. The agreed layout is in
`~/Dropbox/WorkingPapers/Clusters/JOBS.md`.

- `scripts/jobs.sh` (sourced) makes a job's folder and writes its two small files.
- `scripts/ls.sh` (run) lists every job of a project with its state.

## The layout

```
$WORKROOT/                    the cluster's scratch (the Julia depot lives here)
  <Project>/                  $PROJROOT: everything one project writes
    jobs/<YYYYMMDD-HHMM>-<name>/    one folder per submission: job.txt, STATUS, logs/, the runs
    smm/<YYYYMMDD-HHMM>-<name>/     an estimation, with its rounds inside
    legacy/                         output from before this layout, with MOVED.tsv (old path, new path)
```

Every job folder describes itself:

- **`job.txt`** holds `key: value` lines: `project`, `cluster`, `kind`, `name`, `purpose` (one line), `submitted`,
  `commit`, `slurm` and `command`. The `slurm` line holds the SLURM job ids, and every resubmission appends to it.
- **`STATUS`** is one line, `<date time> <state> [phase]`. The state is `queued`, `running [<done>/<total>] [phase]`,
  `done [note]` or `failed <reason>`.

## Using it from a project

Find the scripts through the project's own environment, so each project uses the EconTools version it pins. Finding
the package does not load it, so this takes a fraction of a second:

```bash
ECONTOOLS_SCRIPTS=$(julia --project="$SRC_REPO" --startup-file=no -e \
    'print(joinpath(dirname(dirname(Base.find_package("EconTools"))), "scripts"))')
source "$ECONTOOLS_SCRIPTS/jobs.sh"
```

A submit script then calls:

```bash
JOB=$(job_new solver3_check grid "$(job_purpose "$CONFIG")" "bash jobs/grid_debug.sh $CONFIG")
id=$(sbatch --parsable --output="$JOB/logs/%A_%a.out" --error="$JOB/logs/%A_%a.err" ... )
job_slurm "$JOB" "$id"
```

An estimation is made the same way, in `smm/`: `JOB_AREA=smm job_new <name> smm "<purpose>" "<command>"`. Scripts that
take an estimation can accept its short name: `DIR=$(job_dir "$1" smm)` returns the folder if `$1` is a path, and otherwise
the latest `smm/<YYYYMMDD-HHMM>-$1`.

The job itself writes `job_status "$JOB" running 3/12`, then `job_status "$JOB" done` at the end. Calling
`job_on_exit "$JOB"` makes a non-zero exit write `failed exit <code>`. Under MPI, only rank 0 writes STATUS.

`job_purpose` returns `$DESC` if it is set. Otherwise it uses the config file's first comment line, and failing that,
it asks at a terminal. Two submissions with the same name in the same minute get `-2`, `-3`, and so on.

## Listing

```bash
bash "$ECONTOOLS_SCRIPTS/ls.sh"              # this project ($PROJROOT)
bash "$ECONTOOLS_SCRIPTS/ls.sh" --active     # only queued and running jobs
bash "$ECONTOOLS_SCRIPTS/ls.sh" --all        # every project on this cluster
bash "$ECONTOOLS_SCRIPTS/ls.sh" results/jobs # what you have downloaded (results/jobs/<cluster>/<folder>)
```

Each row shows when the job was submitted, its folder (a `+` means it is packed as `<folder>.tgz`), its state, kind and
purpose. While SLURM still knows the job (`sacct`), SLURM decides whether it is queued or running. After that, STATUS
says how it ended.

## Mistakes to avoid

- **Moving a folder to mark it finished.** Estimation chains, resubmissions and watchers hold absolute paths. The state
  lives in STATUS and SLURM, never in the folder's location.
- **Trusting STATUS alone.** A job killed at its time limit never writes STATUS, so it still says `running`. `ls.sh`
  shows it as `died (TIMEOUT)` because it asks SLURM.
- **Writing STATUS from every MPI rank or array task.** Only one writer per folder: rank 0, or the array's summary job.
- **Putting the SLURM id or the cluster in the folder name.** The id changes on resubmission, and the folder is already on
  its cluster. The cluster goes in front of the folder only once it is downloaded (`<cluster>-<folder>.tgz`).
