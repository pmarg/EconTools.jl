# EconTools guides

EconTools collects the tools that are the same in every structural project. Each project keeps what is specific to its
model: which moments it targets, what its parameters are, which object is the equilibrium, and what its utility function
is. These guides show how to use the tools on your own. Each one starts with the idea, gives a complete example you can
paste into a Julia session, shows how a project plugs in, and ends with the mistakes to avoid.

Every example in these guides is run by the test suite (`test/test_guides.jl`), so the code you read here works with
the version you have. The only exceptions are blocks marked "not run" (they need a project's files or a cluster).

## Which guide for which task

| I want to... | Guide | Main functions |
|---|---|---|
| Make grids and shocks, group statistics, figures, tables and parameters | [basics.md](basics.md) | `expspace`, `rouwenhorst`, `mean(df, var; by, w)`, `line_plot`, `save_latex_table`, `Parameter` |
| Estimate a model by SMM on a cluster, from start to finish | [smm.md](smm.md) | `MomentTable`, `BatchLM`, `ls_covariance`, `ags_sensitivity` |
| Hold my targets, compute residuals and the objective, see which moments fit worse | [moments.md](moments.md) | `MomentTable`, `attach_model`, `moment_residuals`, `compare_fit` |
| Move parameters in log or logit steps, build designs, get a Jacobian from runs | [response.md](response.md) | `ParameterCoordinates`, `axis_design`, `fd_jacobian`, `fit_local_quadratic`, `minimize_local` |
| Solve for an equilibrium object (a reference level, a price) that runs on a cluster | [fixed_point.md](fixed_point.md) | `BatchFixedPoint` |
| Compute data moments from NHANES, MEPS or the CPS with correct standard errors | [survey.md](survey.md) | `survey_mean`, `survey_bootstrap` |
| Build group means from cell means with the data's composition | [cells.md](cells.md) | `mean(df, var; by, w)`, `aggregate_cells` |
| Measure welfare as a consumption equivalent | [welfare.md](welfare.md) | `cev_crra`, `cev` |
| Write a paper's tables and numbers from scripts, and see what changed between versions | [paper_numbers.md](paper_numbers.md) | `latex_row`, `write_latex_rows`, `write_latex_macros`, `diff_macros` |
| Check that a refactoring left every number unchanged; check a solver's maximum | [checks.md](checks.md) | `golden_check`, `check_maximizer` |
| Lay out and list my jobs on the clusters: one folder per job, its purpose and state | [jobs.md](jobs.md) | `scripts/jobs.sh`, `scripts/ls.sh` |

Inside Julia, every function also has its own help: type `?` and its name (`?survey_mean`), or `@doc survey_mean`.

## The ask/tell pattern

The solvers for expensive models (`BatchLM` for estimation, `BatchFixedPoint` for equilibria) never call your model.
Each evaluation is a cluster run that takes minutes or hours, and many run at once in an array job. So the solver works
the other way round:

```
st = Solver(start; options)            # create once
while !converged(st)
    X = ask(st)                        # the points it wants, one per row
    Y = run_on_cluster(X)              # you: run them (an array job), read the results back
    tell!(st, X, Y)                    # give it the results
    save_state("state.jls", st)        # stop any time; load_state("state.jls") resumes
end
```

On a cluster the loop body is split across jobs: one short job asks and writes the batch as a grid file, the array job
runs it, and the next short job tells the results and asks again. Because the state is saved after every call, a wall
time or a maintenance shutdown costs nothing. The guides show this with a small model in place of the cluster, so the
loop runs in a few seconds.

## Shared conventions

- **Points are rows.** `ask` returns a matrix with one point per row; `tell!` takes the points and their results with
  one row per point. A row of results with a `NaN` (a failed run) is skipped.
- **Residuals are weighted.** A residual is (model − data) / tolerance, so the objective is the sum of squared
  residuals and one unit is one tolerance. `MomentTable` builds them.
- **Coordinates are in steps.** Inside the solvers, one unit is one finite-difference step of each parameter, so
  parameters on different scales are treated alike.
- **Raw data** are read from the shared folder: `raw_path("nhanes", "DEMO_J.xpt")` is
  `~/Dropbox/WorkingPapers/Data/nhanes/DEMO_J.xpt`, or the folder named by the environment variable `DATA_ROOT` (on a
  cluster).

## Changing EconTools

There is one working copy: `~/Dropbox/WorkingPapers/EconTools.jl`. Projects use registered releases, so a cluster
gets exactly the code you tested. To change EconTools: edit in that folder, add a test, run `julia --project=. -e
'using Pkg; Pkg.test()'`, bump the version in `Project.toml`, commit, tag and push, register the release in the
LocalRegistry, and then run `Pkg.update("EconTools")` in each project.
