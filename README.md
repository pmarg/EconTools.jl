# EconTools.jl

[![CI](https://github.com/pmarg/EconTools.jl/actions/workflows/CI.yml/badge.svg)](https://github.com/pmarg/EconTools.jl/actions/workflows/CI.yml)
[![Documentation](https://img.shields.io/badge/docs-website-blue.svg)](https://pmarg.github.io/EconTools.jl/dev/)

Reusable tools for structural and applied economics projects: estimation of expensive models on a cluster (SMM by batch
Levenberg-Marquardt, moment tables, response surfaces, batch fixed points), survey-weighted data moments with
design-based standard errors, welfare, grids and Markov chains, data manipulation, publication tables and figures, and
checks for numerical code.

**Documentation: [pmarg.github.io/EconTools.jl](https://pmarg.github.io/EconTools.jl/dev/)**, with search and a page for every function.

**Start with the guides: [docs/guide/README.md](docs/guide/README.md).** Each one explains the idea, gives a complete
example that runs (the test suite runs every one of them), shows how a project plugs in, and lists the pitfalls.

| Guide | For |
|---|---|
| [basics.md](docs/guide/basics.md) | grids and shocks, group statistics, figures, tables, parameters |
| [smm.md](docs/guide/smm.md) | an SMM estimation from start to finish: targets, minimisation, standard errors, sensitivity |
| [moments.md](docs/guide/moments.md) | targets, weighted residuals, objective, which moments fit worse |
| [response.md](docs/guide/response.md) | log/logit coordinates, designs, finite-difference Jacobians, local response surfaces |
| [fixed_point.md](docs/guide/fixed_point.md) | equilibrium objects computed by cluster runs |
| [survey.md](docs/guide/survey.md) | NHANES/MEPS/CPS moments with correct standard errors and covariances |
| [cells.md](docs/guide/cells.md) | group means with a chosen composition |
| [welfare.md](docs/guide/welfare.md) | consumption equivalents |
| [paper_numbers.md](docs/guide/paper_numbers.md) | a paper's tables and numbers from scripts; what changed between versions |
| [checks.md](docs/guide/checks.md) | bitwise regression tests; is the solver's maximum the maximum |
| [jobs.md](docs/guide/jobs.md) | job folders on the clusters: layout, job.txt and STATUS, listing every job's state (shell scripts in `scripts/`) |

Every function also has its own help in Julia: `?survey_mean`.

## Installation

EconTools is registered in the LocalRegistry (github.com/pmarg/Registry):

```julia
using Pkg
Pkg.Registry.add(RegistrySpec(url = "https://github.com/pmarg/Registry"))   # once per machine
Pkg.add("EconTools")
```

## Development

One working copy, `~/Dropbox/WorkingPapers/EconTools.jl`. To change it: edit, add a test, run
`julia --project=. -e 'using Pkg; Pkg.test()'`, bump the version in `Project.toml`, commit, tag and push, register with
LocalRegistry, then `Pkg.update("EconTools")` in each project.

To see the documentation before pushing, run `julia --project=docs docs/make.jl` (the first time, first
`julia --project=docs -e 'using Pkg; Pkg.instantiate()'`) and open `docs/build/index.html`.
