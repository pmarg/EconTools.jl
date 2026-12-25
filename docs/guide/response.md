# Coordinates, designs and local response surfaces

When each model evaluation is an expensive run, you choose the points to run by hand or by a design, and learn from them
how the moments respond to each parameter. These tools handle the four recurring steps:

1. **Coordinates.** Move each parameter in steps on a sensible scale: log for a positive parameter, logit for one
   between two bounds.
2. **Designs.** Which points to run: the centre and one step along each axis, plus joint moves.
3. **Local fits.** From the runs, the Jacobian (finite differences) or a local quadratic surface of every residual.
4. **Proposals.** Minimise the fitted surface in a box of a few steps to propose the next points.

The same Jacobian gives the AGS sensitivity and the standard errors of an estimate ([smm.md](smm.md), step 5).

## Coordinates

Coordinate i is

  zᵢ = (tᵢ(xᵢ) − tᵢ(x0ᵢ)) / stepᵢ,

with tᵢ the identity, log, or logit log((x − lb)/(ub − x)). So z = 0 is the centre `x0`, and one unit is one step. A
log step of 0.1 is about a 10% change whatever the parameter's level. A logit coordinate can never leave its bounds,
however far it moves.

```julia
using EconTools, DataFrames, StableRNGs

c = ParameterCoordinates(["alpha_hs", "alpha_col", "kappa", "share"],
                [0.8, 0.5, 1.0, 0.3],                 # the centre x0
                [0.1, 0.1, 0.05, 0.2];                # steps, on the transformed scale
                transform = [:log, :log, :identity, :logit],
                lb = [0, 0, 0, 0], ub = [Inf, Inf, Inf, 1])

to_coords(c, [0.88, 0.5, 1.05, 0.3])     # alpha_hs is one log step up (≈ 0.95), kappa one step
```

```julia
from_coords(c, [1, -1, 0, 2])            # back to parameters
```

`z_bounds(c)` gives the bounds in coordinates. A log coordinate with `lb = 0` has no lower bound in z, and an identity
coordinate with `lb = 0` and centre 1.0 stops at −1.0/0.05 = −20 steps.

## Designs

`axis_design` gives the centre and ±1 step along every axis: 1 + 2n points. Where −1 step would cross a bound it uses
+2 steps instead, so each axis keeps two points for a central-difference-quality slope.

```julia
Z, labels = axis_design(c)
X = from_coords(c, Z)                    # the parameter vectors to run, one per row
DataFrame(run = labels, alpha_hs = X[:, 1], kappa = X[:, 3])
```

`steps = [1, 2]` adds ±2 steps (to see curvature further out). `latin_hypercube(n, k)` gives `k` joint moves, each
coordinate stratified on [−1, 1]. Use them to check a fit away from the axes.

```julia
J8 = latin_hypercube(length(c), 8)
```

## Finite-difference Jacobian

Each run returns a residual vector. Here a stand-in for the model, three residuals that are smooth functions of the
four coordinates, with slopes `A` and some curvature:

```julia
A = [1.0 0.5 -0.3 0.0; 0.2 1.5 0.0 0.4; -0.5 0.0 2.0 0.1]
Hc = [0.4 0.0 0.0 0.0; 0.0 -0.6 0.0 0.0; 0.0 0.0 0.8 0.0]
truth(z) = [0.3, -0.2, 0.5] .+ A * z .+ 0.5 .* Hc * (z .^ 2)

R = reduce(vcat, (truth(Z[k, :])' for k in 1:size(Z, 1)))   # one row per run of the design
J, curv = fd_jacobian(Z, R)              # ∂r/∂z at the centre (per step), and the curvature on each axis
J ≈ A                                    # exact here: the residuals are quadratic along each axis
```

On each axis `fd_jacobian` passes a parabola through the centre and the two axis points and takes its slope at the
centre: the central difference for ±1, the one-sided second-order difference for +1, +2. Rows of `Z` that are not axis
points (joint moves) are ignored, so the whole round can be passed.

`J` is per step. Divide column i by `c.step[i]` for derivatives in the transformed parameter, or use it as is for
sensitivity in steps. `ls_sensitivity(J)` maps a shift in the weighted residuals to the estimate: column j is the
change in z (in steps) when weighted moment j rises by one.

## Local quadratic surface and proposals

`fit_local_quadratic` fits r(z) ≈ r₀ + J z + ½ H z² to every residual by least squares on all the points (one
curvature per coordinate, no cross terms). It needs at least 1 + 2n points: the axis design is exactly enough, and joint
moves add degrees of freedom.

Check the fit before trusting it. Fit on the centre and axes, and predict the joint moves the fit has not seen:

```julia
q = fit_local_quadratic(Z, R)            # the axis runs only

Rmix = reduce(vcat, (truth(J8[k, :])' for k in 1:size(J8, 1)))
pred = predict_local(q, J8)
maximum(abs.(pred .- Rmix))              # small: the surface predicts points it has not seen
```

Then minimise the predicted objective in boxes of 1, 2 and 3 steps, and run all three minimisers in the next round:

```julia
zl, zu = z_bounds(c)
proposals = [minimize_local(q; box = b, zl = zl, zu = zu)[1] for b in (1, 2, 3)]
Xnext = from_coords(c, reduce(vcat, (p' for p in proposals)))
```

A local surface is only trustworthy near the points it was fitted on. That is why several boxes are run and the next
round keeps whichever the model confirms. This is the manual version of what `BatchLM` automates. Use it when you want
to keep control of each round, for instance with some coordinates held fixed.

## In a project

ObesityClusters' coordinates include one that is not elementwise: the food level is scaled so that the type grid's mean
stays fixed as its spread changes. Keep such a coordinate in the project. Use `ParameterCoordinates` for the elementwise ones,
and compose (not run):

```julia notrun
c = ParameterCoordinates(names_elementwise, x0_elementwise, steps; transform = :log, lb = 0)
x_of(z) = assemble(from_coords(c, z[elementwise]), food_level(z[food_coords]))   # the project's own map
```

## Pitfalls

- **A step too small for the noise.** If the simulation's noise moves a residual by 0.1 tolerances, a step that moves it
  by 0.2 gives a Jacobian that is half noise. Prefer steps that move the main moments by about one tolerance.
- **Curvature over two steps.** With +1, +2 at a bound, the slope is still second-order accurate, but only if the
  residual is smooth over two steps.
- **Cross effects.** The local quadratic has no z_i z_j terms. If joint moves are predicted badly while the axes fit
  well, the parameters interact: shrink the box or add more joint moves and fit the linear model (`curvature = false`)
  closer in.

## Reference

| Function | Does |
|---|---|
| `ParameterCoordinates(names, x0, step; transform, lb, ub)` | scaled coordinates (identity, log, logit) |
| `to_coords(c, x)`, `from_coords(c, z)` | parameters ↔ coordinates (vectors or rows of a matrix) |
| `z_bounds(c)` | bounds in coordinates |
| `axis_design(c; steps)` | centre and axis points, with labels |
| `latin_hypercube(n, k; scale, rng)` | k stratified joint moves |
| `fd_jacobian(Z, R)` | Jacobian and axis curvature at the centre |
| `fit_local_quadratic(Z, R; curvature, weights)` | least-squares r₀ + J z + ½ H z² |
| `predict_local(q, z)` | predicted residuals |
| `minimize_local(q; box, zl, zu)` | the predicted objective's minimiser in a box |
