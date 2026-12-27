# The basics

The functions used most often in a project: grids and shocks for the model, group statistics for the data, figures and
tables for the paper, and parameters that carry their own description.

## Grids and shocks

```julia
using EconTools

# 50 points, closer together near zero (the third argument is the curvature)
assets = expspace(0.0, 100.0, 2.0, 50)

# y′ = ρy + ε, ε ~ N(0, σ²): the grid, the transition matrix and its cumulative sums
ρ, σ = 0.96, 0.10
z, Π, Π_cdf = rouwenhorst(5, ρ, σ)
```

`Π[i, j]` is the probability of moving from `z[i]` to `z[j]`, so each row sums to one:

```julia
@assert all(isapprox.(sum(Π, dims = 2), 1))
```

`tauchen(N, ρ, σ, μ, n_std)` returns the same three objects by Tauchen's method. Prefer `rouwenhorst` for a persistent
process or few points: it matches the variance and the persistence of the process exactly.

`bilerp_flat` interpolates a function of two states, for example a value function between grid points:

```julia
bmi = collect(range(18.0, 40.0, length = 12))
V = [log(1 + a) - 0.01 * (b - 22)^2 for a in assets, b in bmi]  # assets × BMI
v = bilerp_flat(assets, bmi, V, 12.5, 26.3)
```

## Statistics by group

`mean`, `median`, `quantile`, `var` and `std` accept a data frame and a column. `by` gives the groups and `w` the weights:

```julia
using DataFrames

df = DataFrame(age = [26, 31, 33, 42, 47, 58],
               edu = ["HS", "College", "HS", "College", "HS", "HS"],
               bmi = [24.1, 23.0, 27.5, 25.2, 29.4, 30.1],
               weight = [2, 1, 3, 1, 2, 1])

mean(df, :bmi)                                      # one number
by_edu = mean(df, :bmi; by = :edu, w = :weight)     # a data frame with columns edu and bmi
median(df, :bmi; by = :edu)
quantile(df, :bmi, 0.9)
```

`assign_groups!` adds a column with group numbers. Group 1 is 25-34 here, group 2 is 35-44, and the last one is 55 and over:

```julia
assign_groups!(df, :age, :age_group, 25:10:55)
@assert df.age_group == [1, 1, 1, 2, 3, 4]
by_age = mean(df, :bmi; by = [:edu, :age_group], w = :weight)
```

The standard errors of a survey with strata and clusters need `survey_mean` ([survey.md](survey.md)).

## Figures

`line_plot` draws one panel in the house style: solid lines, no markers, no grid, legend below. The colors come in named
sets: `DATA_MODEL_COLORS` (data black, model orange), `EDU_COLORS` (high school red, college blue, average black) and
`PALETTE` for everything else.

```julia
ages = 25:5:60
data = [23.3, 24.8, 26.0, 27.0, 27.7, 28.4, 29.0, 29.3]
model = [23.5, 24.7, 25.6, 26.7, 27.7, 28.7, 29.8, 30.8]

fig = line_plot(ages, [data, model]; labels = ["Data", "Model"], colors = DATA_MODEL_COLORS,
                xlabel = "Age", ylabel = "BMI")
```

`group_line_plot` draws several panels with one shared legend. To compare data and model by education, use one panel per
group:

```julia
panels = group_line_plot([(ages, [data, model]), (ages, [data .- 1.2, model .- 1.3])];
                         titles = ["High school", "College"], labels = ["Data", "Model"],
                         colors = DATA_MODEL_COLORS, xlabel = "Age", ylabel = "BMI", ymin = 20, ymax = 32)
```

`save_figure` writes two files: a `.tex` for `\input` in the paper and a `.pdf` to look at. It needs LaTeX:

```julia notrun
save_figure(panels, "figures/bmi_age_education")
```

Any other pgfplots axis option can be given as a keyword, with underscores for spaces: `xtick = [25, 40, 55]`.

## Tables

```julia
file = joinpath(mktempdir(), "bmi_education.tex")
save_latex_table(by_edu, file; caption = "BMI by education", label = "bmi_education",
                 notes = ["Weighted means."], source = "NLSY79", format_cols = [2], num_format = "%.1f")
```

For tables whose layout lives in the paper and whose rows come from a script, see [paper_numbers.md](paper_numbers.md).

## Parameters

A `Parameter` holds a value and says what it is. A `BoundedParameter` also has the bounds an estimation may use. Group them
in a struct with keyword defaults:

```julia
@kwdef struct Preferences{A, B} <: ParameterGroup
    β::A = Parameter(0.96, "Discount factor")
    σ::B = BoundedParameter(2.0, 0.5, 5.0, "Risk aversion")
end

U = Preferences()
U.β                         # 0.96: the value itself, not the Parameter
description(U, :σ)          # "Risk aversion"

U2 = U ← (:β, 0.98)         # a copy with one value changed (type \leftarrow and Tab)
U3 = U ← ((:β, 0.98), (:σ, 3.0))
@assert U.β == 0.96 && U2.β == 0.98 && U3.σ == 3.0
```

## Pitfalls

- **`w` is a frequency weight.** The weighted mean is right for any weights, but `var` and `std` with survey weights treat
  the sum of the weights as the sample size. Use `survey_mean` for standard errors.
- **Missing values** make a statistic missing. Pass `skipmissing = true` to drop them.
- **`bilerp_flat` does not extrapolate.** A point outside the grid gets the value at the edge, so check that the grid covers
  the states the simulation visits.
- **`assign_groups!` gives 0 to values below the first threshold.** Drop them before taking means by group.
