# Equilibrium objects by batch fixed point

Many counterfactuals end with an equilibrium condition: the object agents take as given must equal what their choices
imply. In ObesityClusters it is the reference BMI of each region: people respond to it, and in equilibrium it equals the
region's mean BMI. A wage, a tax rate that balances a budget, or a price works the same way. Write the object as a
vector x. A run with x taken as given implies T(x), and an equilibrium is a fixed point

  x = T(x).

Each evaluation of T is a cluster run, so `BatchFixedPoint` works by ask and tell like `BatchLM` ([README](README.md)).

## The update

Newton's method on g(x) = T(x) − x:

  x_new = x − (S − I)⁻¹ g(x),

where S is the Jacobian of T. Two cases explain the role of S:

- **S = 0**, the plain iteration: x_new = T(x). It converges when T responds weakly to x, but slowly when the response
  is strong.
- **S = s I with 0 < s < 1**, the "pass-through" s: each coordinate's T moves by s per unit of x. The update is
  x_new = x + g(x) / (1 − s). If T is linear with that slope, this lands on the fixed point in one step. It is the
  hand rule Δ = (m − b)/(1 − s) for the reference level, done by the solver.

You give the slope you expect (`slope`). Once the evaluated points identify the Jacobian (n + 1 points with some spread),
the solver estimates it by least squares on the recent points and uses that instead. A wrong prior slope therefore costs
an extra round or two, not convergence.

## Example: three regions

The mean BMI of each region responds to its own reference with a pass-through of about 0.25, and a little to the other
regions'. This stand-in T is what a round of runs would return.

```julia
using EconTools

base = [22.0, 21.5, 20.8]
P = [0.25 0.02 0.00; 0.02 0.24 0.02; 0.00 0.02 0.23]
T(x) = base .+ P * x .+ 0.002 .* (x .- 28) .^ 2        # region means implied by references x

st = BatchFixedPoint([30.0, 29.0, 28.0]; slope = 0.25, tol = 1e-4)
for _ in 1:20
    converged(st) && break
    X = ask(st)                                          # the references to run, one row per run
    TX = reduce(vcat, (T(X[k, :])' for k in 1:size(X, 1)))   # the means the runs imply
    tell!(st, X, TX)
end
x, gap = best(st)
```

```julia
st.log                                                    # one entry per round: points told, the best gap
```

`best` returns the evaluated guess with the smallest largest gap max |T(x) − x|, so the reported equilibrium is always a
point that was actually run.

## More points per round

A round is one array job, and its cost is mostly the queue wait. With `batch = n + 1` each round runs the Newton guess
plus a probe in each coordinate. The Jacobian is then identified from the first round, and later steps are full Newton
steps:

```julia
st2 = BatchFixedPoint([30.0, 29.0, 28.0]; slope = 0.0, batch = 4, probe = 0.2, tol = 1e-4)
for _ in 1:20
    converged(st2) && break
    X = ask(st2)
    tell!(st2, X, reduce(vcat, (T(X[k, :])' for k in 1:size(X, 1))))
end
best(st2), st2.iter
```

Even with the uninformative prior `slope = 0.0`, this converges in a few rounds.

## Decomposing a policy effect

The project's decomposition uses three runs of the same policy:

- **Benchmark**: the original steady state.
- **Baseline**: the policy with the reference held at the benchmark's value. This is the mechanical (partial-equilibrium)
  effect.
- **Converged**: the policy at the fixed point. This adds the equilibrium (externality) effect.

The baseline run is the first point to tell, and its implied means are the first T. Telling it before the first `ask`
saves a round (not run):

```julia notrun
st = BatchFixedPoint(ref_benchmark; slope = pass_through, tol = 0.005)
tell!(st, ref_benchmark', means_of(baseline_run)')      # the baseline: the policy at the benchmark's reference
# ... rounds as above ...
ref_eq, gap = best(st)
mechanical = means_of(baseline_run) .- means_of(benchmark_run)
equilibrium = means_of(converged_run) .- means_of(baseline_run)
```

## On a cluster

As with `BatchLM`: a short script loads the state, tells the round's results, asks, writes the next round as a grid
file and saves the state. `save_state(path, st)` and `load_state(path)` work for both solvers.

## Pitfalls

- **Simulation noise in T.** Set `tol` above the noise in the simulated means, otherwise the solver chases noise. Run
  the benchmark twice with different seeds to see the size of the noise.
- **Stability.** The fixed point is locally stable under the plain iteration when the eigenvalues of S are inside
  (−1, 1). A pass-through near 1 means many equilibria are nearly as good, and the solver will report a large Jacobian
  condition number (check `fp_jacobian(st)`). That is a result about the model, not a numerical failure.
- **`maxstep`.** When T is far from linear, limit the step (`maxstep = 1.0`, in units of x) so a poor first slope cannot
  throw the guess far away.

## Reference

| Function | Does |
|---|---|
| `BatchFixedPoint(x0; slope, tol, batch, probe, maxstep)` | the solver state |
| `ask(st)` | the guesses to run |
| `tell!(st, X, TX)` | report guesses and the values T implied |
| `converged(st)`, `best(st)` | stop rule; best point and its gap |
| `fp_jacobian(st)` | the Jacobian of T used for the next step |
| `save_state`, `load_state` | resume across jobs |
