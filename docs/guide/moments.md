# Moment tables

A `MomentTable` holds the targets of an estimation: one row per moment, with its data value, its tolerance and, once
a run is attached, the model's value. Everything an estimation reports follows from it:

- the weighted residuals rᵢ = (modelᵢ − dataᵢ) / tolᵢ, the vector `BatchLM` minimises;
- the objective Σ rᵢ², so a moment's weight is 1 / tolᵢ²;
- how much of the objective each family of moments carries, and whether the model is above or below the data;
- the comparison of two fits: which moments got worse when a parameter is held (the κ profile asks exactly this).

## The idea: families and keys

Moments come in families (mean BMI, the obesity rate, exercise), and within a family they are indexed by keys
(education, region, age). A row is identified by its family name and its keys. That one convention lets a run's output
be matched to the targets whatever order the run writes them in, and lets every summary be split by family, by
education or by any other key.

The tolerance is the scale of a moment. The usual choice is the standard error of the data moment (from
[survey.md](survey.md)), which makes the objective the (diagonal) efficient one. A larger tolerance down-weights a
moment: tolerance × 2 is a quarter of the weight.

## Example

```julia
using EconTools, DataFrames

targets = DataFrame(
    moment = ["bmi", "bmi", "bmi", "bmi", "obese", "obese"],
    edu    = ["HS", "HS", "College", "College", "HS", "College"],
    age    = [30, 50, 30, 50, 0, 0],                    # 0: all ages
    data   = [28.4, 29.6, 26.9, 27.8, 0.39, 0.27],
    se     = [0.15, 0.15, 0.18, 0.18, 0.012, 0.014])

mt = MomentTable(targets; keys = [:edu, :age], tol = :se)
```

`keys` names the columns that, with `moment`, identify a row. If two rows share them, the constructor stops with an
error, because the model values could not be matched.

A run produces its moments in its own order and may compute more than the estimation uses. `attach_model` matches
them on the family and the keys, and ignores the rest:

```julia
run = DataFrame(
    moment = ["obese", "obese", "bmi", "bmi", "bmi", "bmi", "sd_bmi"],
    edu    = ["College", "HS", "HS", "HS", "College", "College", "HS"],
    age    = [0, 0, 50, 30, 50, 30, 0],
    model  = [0.29, 0.38, 29.9, 28.3, 27.7, 27.2, 6.1])

fit = attach_model(mt, run)
moment_residuals(fit)      # (model − data) / se, in the order of `targets`
```

```julia
moment_objective(fit)
```

Which families carry the objective, and on which side of the data the model is:

```julia
moment_contributions(fit)                        # one row per family
moment_contributions(fit; by = [:moment, :edu])  # each family split by education
moment_contributions(fit; by = nothing)          # moment by moment
```

The columns are `n` (moments in the group), `objective` (their summed squared residuals), `share` of the total,
`rmse` (in tolerances: about 1 means the group fits within its standard errors) and `mean_resid` (positive: the model
is above the data on average).

## Comparing two fits

The question "which moments deteriorate when the norm is switched off" is a comparison of two `MomentTable`s with
the same targets: the benchmark estimate and the re-estimate with κ = 0.

```julia
run_k0 = copy(run); run_k0.model = [0.31, 0.37, 30.4, 28.1, 27.6, 27.4, 6.0]
k0 = attach_model(mt, run_k0)

compare_fit(fit, k0; labels = ("bench", "k0"))
```

Each row has both objectives, `change` (the second minus the first: positive means the second fits that group worse)
and `worse`. The rows are sorted with the largest deterioration first, and the last row is the total.
`by = [:moment, :edu]` or `by = nothing` give finer splits:

```julia
compare_fit(fit, k0; by = nothing, labels = ("bench", "k0"))
```

## In a project

In ObesityClusters the targets live in the parameter files and each run writes `run_resid.csv`. A run summary would
build the table once and attach every run to it (not run):

```julia notrun
mt = MomentTable(targets_df; keys = [:edu, :cluster, :age], tol = :tol)
for run in runs
    fit = attach_model(mt, CSV.read(joinpath(run, "run_moments.csv"), DataFrame))
    tell_row = moment_residuals(fit)          # for BatchLM
    println(run, " ", moment_objective(fit))
end
```

To leave a moment out of the objective, drop its row from the targets. To change its weight, change its tolerance.
Neither requires the runs to change.

## Pitfalls

- **Key types must match.** `edu = "HS"` in the targets and `edu = 1` in the run do not match, and `attach_model`
  stops with an error naming the moment. Convert one side first.
- **A `NaN` model value makes the residual `NaN`.** `BatchLM` then skips the whole run, which is what you want for a
  failed run. For a summary, `moment_residuals(fit; skipnan = true)` drops those moments instead.
- **The row order of the targets is the order of the residual vector.** Keep the targets fixed during an estimation:
  `BatchLM` compares residual vectors position by position.

## Reference

| Function | Does |
|---|---|
| `MomentTable(df; keys, moment, data, tol, model)` | the targets, one row per moment |
| `attach_model(mt, model_df; model)` | a copy with a run's model values, matched on family and keys |
| `moment_residuals(mt; skipnan)` | (model − data) / tol |
| `moment_weights(mt)` | 1 / tol², the diagonal of W |
| `moment_objective(mt)` | Σ residual² |
| `moment_contributions(mt; by)` | objective, share, rmse and mean residual by group |
| `compare_fit(a, b; by, labels)` | which groups fit worse in `b` than in `a` |
