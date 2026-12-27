# EconTools.jl

Reusable tools for structural and applied economics projects. Each project keeps what is specific to its model;
EconTools holds what is the same in all of them.

## What do you need?

| Task | Guide | Reference |
|:---|:---|:---|
| Grids, income shocks, interpolation | [The basics](guide/basics.md) | [Numerical](reference/numerical.md) |
| Weighted means and medians by group, age groups, reshaping | [The basics](guide/basics.md) | [Data](reference/data.md) |
| Figures and tables for a paper | [The basics](guide/basics.md) | [Paper](reference/paper.md) |
| Numbers in the text of a paper, written by scripts | [Paper numbers](guide/paper_numbers.md) | [Paper](reference/paper.md) |
| Estimate a model by SMM on a cluster | [SMM](guide/smm.md) | [Estimation](reference/estimation.md) |
| Solve for an equilibrium object with cluster runs | [Fixed point](guide/fixed_point.md) | [Estimation](reference/estimation.md) |
| Survey moments with correct standard errors | [Survey](guide/survey.md) | [Data](reference/data.md) |
| Welfare as a consumption equivalent | [Welfare](guide/welfare.md) | [Estimation](reference/estimation.md) |
| Model parameters with descriptions and bounds | [The basics](guide/basics.md) | [Parameters](reference/parameters.md) |
| Check that a change left the results the same | [Checks](guide/checks.md) | [Workflow](reference/workflow.md) |
| Organise jobs on the clusters | [Jobs](guide/jobs.md) | |

New to the package? Start with [the basics](guide/basics.md). Looking for one function? Use the search box or
[the list of all functions](reference/index.md).

## Installation

EconTools is registered in its own registry, which each computer needs to add once:

```julia
using Pkg
Pkg.Registry.add("General")
Pkg.Registry.add(RegistrySpec(url = "https://github.com/pmarg/Registry"))
Pkg.add("EconTools")
```

To get a newer release in a project, run `Pkg.update("EconTools")` there.

## Help inside Julia

Type `?` and a function's name, for example `?tauchen`. It shows the same text as the reference pages.
