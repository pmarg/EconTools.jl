# An SMM estimation from start to finish

This guide puts the pieces together on a model small enough to run in seconds. The steps are the same for a model
that takes an hour per run on a cluster; only the line that runs the model changes.

1. Data moments and their covariance (`survey_bootstrap`, [survey.md](survey.md)).
2. The targets as a `MomentTable` ([moments.md](moments.md)).
3. A function from parameters to weighted residuals.
4. The minimisation with `BatchLM`, by ask and tell.
5. Standard errors (`ls_covariance`) and the sensitivity of the estimate to each moment (`ags_sensitivity`).

## The estimator

The simulated method of moments chooses parameters θ to minimise

  Q(θ) = Σᵢ ((mᵢ(θ) − dᵢ) / tolᵢ)² = ‖r(θ)‖²,

where dᵢ are data moments, mᵢ(θ) the same moments in a simulated population and tolᵢ their tolerances. With tolᵢ the
standard error of dᵢ this is SMM with the diagonal weighting matrix W = diag(1/tolᵢ²).

`BatchLM` minimises a sum of squares without derivatives. Every iteration asks for a batch of points: Levenberg-Marquardt
candidates at several trust radii, plus geometry points that keep the Jacobian estimated. The Jacobian is re-estimated
from all the points evaluated so far, so no run is wasted. Coordinates are scaled by the steps `h` you choose, so pick
`h` as the change in each parameter that moves the moments visibly but not wildly (one finite-difference step).

## Step 1: data moments

The "data" here are 2,000 incomes, drawn once. The three moments are the mean, the standard deviation and the share
above 4. `survey_bootstrap` gives their estimates, standard errors and full covariance. With survey data you would add
`strata` and `psu`.

```julia
using EconTools, DataFrames, Statistics, StableRNGs, LinearAlgebra

data = DataFrame(y = exp.(1.0 .+ 0.5 .* randn(StableRNG(7), 2000)), w = ones(2000))

function income_moments(d)
    m = sum(d.w .* d.y) / sum(d.w)
    s = sqrt(sum(d.w .* (d.y .- m) .^ 2) / sum(d.w))
    return [m, s, sum(d.w .* (d.y .> 4)) / sum(d.w)]
end

boot = survey_bootstrap(income_moments, data; weight = :w, reps = 300)
boot.estimate, boot.se
```

## Step 2: the targets

```julia
targets = DataFrame(moment = ["mean", "sd", "share_above_4"], data = boot.estimate, tol = boot.se)
mt = MomentTable(targets)
```

## Step 3: parameters to residuals

The model simulates 20,000 people. The random draws are fixed once (common random numbers), so the moments are a smooth
function of θ and the differences between runs come from θ alone. A cluster model does the same with its fixed seeds.

```julia
const DRAWS = randn(StableRNG(11), 20_000)

function model_moments(θ)
    μ, σ = θ
    sim = DataFrame(y = exp.(μ .+ σ .* DRAWS), w = ones(length(DRAWS)))
    return DataFrame(moment = ["mean", "sd", "share_above_4"], model = income_moments(sim))
end

weighted_residuals(θ) = moment_residuals(attach_model(mt, model_moments(θ)))
weighted_residuals([1.0, 0.5])
```

## Step 4: minimise

`h` is the finite-difference step of each parameter, and `lb` keeps σ positive. The loop below is exactly what a cluster
does, except that `weighted_residuals` would be an array job.

```julia
st = BatchLM([0.8, 0.4], [0.02, 0.02]; lb = [-Inf, 0.01], batch = 6, Δmin = 1e-3)
for _ in 1:100
    converged(st) && break
    X = ask(st)
    R = reduce(vcat, (weighted_residuals(X[k, :])' for k in 1:size(X, 1)))
    tell!(st, X, R)
end
θ̂, Q, r̂ = best(st)
```

`best` returns the best point evaluated so far, its objective and its residuals. `st.log` records every iteration
(the trust radius, the best objective, how many points were told).

## Step 5: standard errors and sensitivity

The sandwich covariance of a minimum-distance estimator is (1 + 1/S) A Σᵣ A′ with A = (J′J)⁻¹J′, where J is the
Jacobian of the weighted residuals, Σᵣ the covariance of the weighted data moments, and S the ratio of simulated to
data observations (the 1/S term is the simulation noise). The residuals are divided by the tolerances, so Σᵣ is the
moments' covariance divided the same way:

```julia
J = jacobian(st)                                   # ∂r/∂θ at θ̂, estimated from every evaluated point
Σr = boot.cov ./ (boot.se * boot.se')              # covariance of (data moment / tol)
V = ls_covariance(J, Σr; S = length(DRAWS) / nrow(data))
se = sqrt.(diag(V))
```

The sensitivity of Andrews, Gentzkow and Shapiro (2017) tells a reader which moments pin down which parameter: column j
of Λ is the change in θ̂ when data moment j rises by one unit. With Σ, the standardised version gives the change in θ̂,
in its standard errors, per one-standard-error change in each moment.

```julia
Λ = ags_sensitivity(st, moment_weights(mt))                # moment units: n parameters × m moments
Λs = ags_sensitivity(st, moment_weights(mt); Σ = boot.cov)  # standardised
```

For a paper, compute the final J with a clean finite-difference design at θ̂ (`axis_design` and `fd_jacobian`,
[response.md](response.md)) and pass it to `ls_covariance` and `ags_sensitivity(G, W)` directly. `jacobian(st)` is a
regression on all the points of the search, which is right for the search but can be blurred by points far from θ̂.

## On a cluster

A run takes hours, so the loop is split into a small script with two commands (as ObesityClusters'
`jobs/smm_lm.jl`). `init` creates the solver, and `step` tells the finished batch and writes the next one as a grid file
for the array job (not run):

```julia notrun
using EconTools, CSV, DataFrames
cmd, dir = ARGS[1], ARGS[2]
if cmd == "init"
    st = BatchLM(x0, h; lb = lb, ub = ub, batch = 12)
else
    st = load_state(joinpath(dir, "state.jls"))
    k = st.iter
    X = Matrix(CSV.read(joinpath(dir, "batch_$k.csv"), DataFrame))         # the points of the batch
    R = reduce(vcat, (weighted_residuals_of_run(dir, k, i)' for i in 1:size(X, 1)))   # NaN rows for failed runs
    tell!(st, X, R)
end
if converged(st)
    println("converged: ", best(st)); exit(3)
end
X = ask(st)
CSV.write(joinpath(dir, "batch_$(st.iter).csv"), DataFrame(X, :auto))   # then turn it into a grid file and submit
save_state(joinpath(dir, "state.jls"), st)
```

A chain job runs `step`, submits the array, waits, and repeats until the exit code says converged. Earlier runs can be
told before the first `ask` (warm start): `tell!` accepts any points, not only the ones asked.

## Pitfalls

- **Common random numbers.** If each run draws new shocks, the objective is noisy, the Jacobian is wrong and the
  solver wanders. Fix the seeds.
- **Steps `h`.** Too small and simulation noise dominates the differences. Too large and the Jacobian averages over
  curvature. A step that moves the main moments by about one tolerance is a good start.
- **Bounds.** Pass `lb` and `ub` for parameters that must stay positive or below one. The solver never asks outside
  them.
- **Changing the targets mid-estimation.** The residual vectors are compared position by position, and the state
  holds every told residual. Start a new state if the moments or tolerances change, warm-started with the old runs'
  residuals recomputed under the new targets.
