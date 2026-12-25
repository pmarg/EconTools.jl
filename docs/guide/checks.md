# Checks for numerical code

## Bitwise regression tests

A speed-up, a refactoring or a clean-up should leave every number exactly as it was. The test for that is not "the
results look similar" but "every array is bitwise identical". `golden_check` does this in two steps:

1. Run a reduced version of the model (few ages, a coarse grid, a small simulation, fixed seeds) that takes minutes,
   collect its outputs in a dictionary, and store their SHA-256 digests once (`save = true`). Commit the digest file.
2. After every change that should not move the numbers, run the same reduced model and compare (the default).

```julia
using EconTools, StableRNGs

function reduced_model()
    rng = StableRNG(1)
    V = cumsum(rand(rng, 50, 4); dims = 1)                  # stand-ins for value functions and a panel
    panel_bmi = 25 .+ 3 .* randn(rng, 1000)
    return Dict("V" => V, "policy" => V ./ 2, "panel_bmi" => panel_bmi)
end

file = joinpath(mktempdir(), "golden_sha256.txt")
golden_check(reduced_model(), file; save = true)           # once, then commit the file

pass, report = golden_check(reduced_model(), file)          # after each change
pass
```

A change that moves one number by one bit fails:

```julia
out = reduced_model(); out["policy"][1] = nextfloat(out["policy"][1])
pass, report = golden_check(out, file)
report
```

`report.status` is `same`, `DIFFERENT`, `missing` (in the file but not produced) or `new` (produced but not in the file;
not a failure).

When a change is meant to move the numbers (a bug fix, a new parameter), store new digests with `save = true` and say so
in the commit message. The test then guards the new numbers.

Bitwise equality requires the same Julia version and fixed seeds. Where results depend on the order of a parallel
reduction, it also requires the same number of threads or MPI ranks. Run the test the same way each time (one rank, one
thread). ObesityClusters' `test/regression.jl` follows this pattern.

## Is the solver's maximum the maximum?

A local optimiser (golden section, BOBYQA, Brent) warm-started from the last state's solution can stay on a local
maximum when the objective has two peaks. That happens with portfolio shares, discrete-continuous choices, or a
non-concave value function near a constraint. `check_maximizer` tests the solver's answer at one state:

- it evaluates the objective at ±`perturb` × (range) around the answer in every coordinate: is it at least a **local**
  maximum?
- it evaluates it at `starts` points spread over the whole box: is there a **better peak elsewhere**?

```julia
f(x) = exp(-(x[1] - 0.2)^2 / 0.01) + 2 * exp(-(x[1] - 0.8)^2 / 0.01)    # two peaks; the global one at 0.8

r = check_maximizer(f, [0.2], [0.0], [1.0])                  # a solver that stopped at the lower peak
(r.ok, r.local_gain, r.global_gain, r.best_x)
```

How to read the result:

| | `local_gain ≤ 0` | `local_gain > 0` |
|---|---|---|
| `global_gain ≤ 0` | correct maximum (`ok`) | not converged: tighten the solver's tolerance |
| `global_gain > 0` | a local maximum: the solver needs a multistart or a grid first stage | both problems |

```julia
check_maximizer(f, [0.8], [0.0], [1.0]).ok
```

In a model, run it on a sample of states taken from a solved value function: pick states at random, rebuild the
objective of the choice at each state, and pass the stored policy as `xhat`. A handful of failures among thousands of
states can move aggregate moments, so look at where they are (near a borrowing limit, at kinks).

## Reference

| Function | Does |
|---|---|
| `golden_check(outputs, file; save)` | store or compare SHA-256 digests of arrays |
| `golden_digest(x)` | the digest of one array |
| `check_maximizer(f, xhat, lb, ub; starts, perturb, rng)` | local and global test of a maximum |
