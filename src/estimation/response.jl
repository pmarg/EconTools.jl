#=
Estimation coordinates, designs and local response surfaces (v2.10.0, 24 December 2026)

For a model whose evaluations are expensive cluster runs, the parameters are moved in scaled coordinates z, in which one
unit is one design step: z = (t(x) − t(x₀)) / step, with t the identity, a log (positive parameters) or a logit (a
parameter between two bounds). A design is a set of points in z (axis moves, a Latin hypercube); the runs at those points
give residual vectors, from which a Jacobian (finite differences on the axes) or a local quadratic surface (least squares
on all the points) is fitted, and the surface is minimised in a box of a few steps to propose the next points.
Guide: docs/guide/response.md.
=#

"""
    ParameterCoordinates(names, x0, step; transform = :identity, lb = -Inf, ub = Inf)

Scaled coordinates for a parameter vector: coordinate i is zᵢ = (tᵢ(xᵢ) − tᵢ(x0ᵢ)) / stepᵢ, so z = 0 is `x0` and one unit
is one step.

# Arguments
- `names`: one name per parameter (strings or symbols; used to label designs and printouts).
- `x0`: the centre.
- `step`: the step of each coordinate, in units of the transformed parameter (a log step of 0.1 moves a positive
  parameter by about 10%).

# Keywords (each a scalar, applied to every parameter, or a vector with one entry per parameter)
- `transform`: `:identity`, `:log` (needs x > 0) or `:logit` (needs lb < x < ub; t(x) = log((x − lb)/(ub − x))).
- `lb`, `ub`: bounds on x. For `:logit` they are the bounds of the transform and must be finite; for the others they
  only limit designs (`axis_design`, `minimize_local`), through [`z_bounds`](@ref).

# Examples
```julia
c = ParameterCoordinates(["alpha", "kappa", "share"], [0.5, 1.2, 0.3], [0.1, 0.1, 0.2];
                transform = [:log, :log, :logit], lb = [0, 0, 0], ub = [Inf, Inf, 1])
z = to_coords(c, [0.55, 1.2, 0.3])      # [0.953, 0, 0]: alpha is about one log step up
x = from_coords(c, [1, 0, -1])
```
"""
struct ParameterCoordinates
    names::Vector{String}
    x0::Vector{Float64}
    step::Vector{Float64}
    transform::Vector{Symbol}
    lb::Vector{Float64}
    ub::Vector{Float64}
end

function ParameterCoordinates(names, x0, step; transform = :identity, lb = -Inf, ub = Inf)
    n = length(x0)
    vec_(v) = v isa AbstractVector ? collect(v) : fill(v, n)
    names = string.(collect(names)); step = Float64.(vec_(step)); tr = Symbol.(vec_(transform))
    lb = Float64.(vec_(lb)); ub = Float64.(vec_(ub)); x0 = Float64.(collect(x0))
    length(names) == n && length(step) == n && length(tr) == n && length(lb) == n && length(ub) == n ||
        throw(ArgumentError("ParameterCoordinates: names, step, transform, lb and ub need one entry per parameter"))
    all(step .> 0) || throw(ArgumentError("ParameterCoordinates: steps must be positive"))
    for i in 1:n
        tr[i] in (:identity, :log, :logit) || throw(ArgumentError("ParameterCoordinates: unknown transform $(tr[i])"))
        tr[i] == :log && x0[i] <= 0 && throw(ArgumentError("ParameterCoordinates: $(names[i]) has a log transform but x0 ≤ 0"))
        tr[i] == :logit && !(isfinite(lb[i]) && isfinite(ub[i]) && lb[i] < x0[i] < ub[i]) &&
            throw(ArgumentError("ParameterCoordinates: $(names[i]) has a logit transform: need finite lb < x0 < ub"))
        lb[i] <= x0[i] <= ub[i] || throw(ArgumentError("ParameterCoordinates: $(names[i]): x0 outside [lb, ub]"))
    end
    return ParameterCoordinates(names, x0, step, tr, lb, ub)
end

Base.length(c::ParameterCoordinates) = length(c.x0)

_t(tr, x, lb, ub) = tr == :identity ? x : tr == :log ? log(x) : log((x - lb) / (ub - x))
_tinv(tr, y, lb, ub) = tr == :identity ? y : tr == :log ? exp(y) : lb + (ub - lb) / (1 + exp(-y))

"""
    to_coords(c, x) -> Vector{Float64}
    to_coords(c, X::AbstractMatrix) -> Matrix{Float64}

The scaled coordinates z of a parameter vector `x` (or of each row of `X`).
"""
to_coords(c::ParameterCoordinates, x::AbstractVector) =
    [(_t(c.transform[i], x[i], c.lb[i], c.ub[i]) - _t(c.transform[i], c.x0[i], c.lb[i], c.ub[i])) / c.step[i] for i in eachindex(x)]
to_coords(c::ParameterCoordinates, X::AbstractMatrix) = reduce(vcat, (to_coords(c, X[k, :])' for k in 1:size(X, 1)))

"""
    from_coords(c, z) -> Vector{Float64}
    from_coords(c, Z::AbstractMatrix) -> Matrix{Float64}

The parameter vector at coordinates `z` (or at each row of `Z`): the inverse of [`to_coords`](@ref).
"""
from_coords(c::ParameterCoordinates, z::AbstractVector) =
    [_tinv(c.transform[i], _t(c.transform[i], c.x0[i], c.lb[i], c.ub[i]) + z[i] * c.step[i], c.lb[i], c.ub[i]) for i in eachindex(z)]
from_coords(c::ParameterCoordinates, Z::AbstractMatrix) = reduce(vcat, (from_coords(c, Z[k, :])' for k in 1:size(Z, 1)))

"""
    z_bounds(c) -> (zl, zu)

The bounds `lb`, `ub` in coordinates (±Inf where a bound is infinite, and always ±Inf for a logit coordinate, whose
transform keeps it inside its bounds).
"""
function z_bounds(c::ParameterCoordinates)
    zl = similar(c.x0); zu = similar(c.x0)
    for i in eachindex(c.x0)
        if c.transform[i] == :logit
            zl[i], zu[i] = -Inf, Inf
        else
            t0 = _t(c.transform[i], c.x0[i], c.lb[i], c.ub[i])
            lo = c.transform[i] == :log && c.lb[i] <= 0 ? -Inf : _t(c.transform[i], c.lb[i], c.lb[i], c.ub[i])
            hi = isfinite(c.ub[i]) ? _t(c.transform[i], c.ub[i], c.lb[i], c.ub[i]) : Inf
            zl[i] = (lo - t0) / c.step[i]; zu[i] = (hi - t0) / c.step[i]
        end
    end
    return zl, zu
end

"""
    axis_design(n; steps = [1.0], zl = fill(-Inf, n), zu = fill(Inf, n)) -> (Z, labels)
    axis_design(c::ParameterCoordinates; steps = [1.0]) -> (Z, labels)

The centre and moves along each axis: for each coordinate i and each step s in `steps`, the points zᵢ = +s and zᵢ = −s
(other coordinates at 0). Where −s would cross the lower bound `zl` the point moves to +2s instead (and +s → −2s at the
upper bound), so each coordinate keeps two distinct points on one side, which is what [`fd_jacobian`](@ref) needs.

# Returns
- `Z`: one point per row; row 1 is the centre.
- `labels`: one string per row (`"centre"`, `"alpha+1"`, `"alpha-1"`, ... with `ParameterCoordinates`; `"z3+1"` without).

# Examples
```julia
Z, labels = axis_design(c)                        # 1 + 2n points
X = from_coords(c, Z)                             # the parameter vectors to run
```
"""
function axis_design(n::Integer; steps = [1.0], zl = fill(-Inf, n), zu = fill(Inf, n), names = ["z$i" for i in 1:n])
    rows = [zeros(n)]; labels = ["centre"]
    fmt(s) = isinteger(s) ? string(Int(s)) : string(s)
    for i in 1:n, s in steps
        for sgn in (1, -1)
            z = zeros(n); v = sgn * s
            v < zl[i] && (v = 2s)                     # below the lower bound: a second step up
            v > zu[i] && (v = -2s)                    # above the upper bound: a second step down
            (zl[i] <= v <= zu[i]) || throw(ArgumentError("axis_design: no room for steps on coordinate $(names[i])"))
            z[i] = v; push!(rows, z)
            push!(labels, names[i] * (v > 0 ? "+" : "-") * fmt(abs(v)))
        end
    end
    return reduce(vcat, (r' for r in rows)), labels
end
axis_design(c::ParameterCoordinates; steps = [1.0]) = (b = z_bounds(c); axis_design(length(c); steps = steps, zl = b[1], zu = b[2], names = c.names))

"""
    latin_hypercube(n, k; scale = 1.0, rng = StableRNG(1)) -> Matrix{Float64}

`k` points in `n` coordinates, each coordinate uniform on [−scale, scale] and stratified: every one of the `k` equal
slices of each coordinate's range holds exactly one point. Joint moves for checking a local fit away from the axes, or
the geometry points of a design.
"""
function latin_hypercube(n::Integer, k::Integer; scale::Real = 1.0, rng = StableRNG(1))
    U = hcat([(randperm(rng, k) .- rand(rng, k)) ./ k for _ in 1:n]...)
    return scale .* (2 .* U .- 1)
end

"""
    fd_jacobian(Z, R; centre = nothing) -> (J, curvature)

Jacobian of the residuals at the centre from an axis design: the slope at z = 0 of the parabola through the centre and
the two points on each axis (the central difference for ±h; for +h, +2h at a bound, the one-sided second-order
difference), or a straight line when an axis has a single point.

# Arguments
- `Z`: the design points, one per row (from [`axis_design`](@ref) or any design with a centre and axis points; other
  rows, such as joint moves, are ignored).
- `R`: the residual vector of each point, one per row.

# Keywords
- `centre`: the row of the centre; by default the row of `Z` that is all zeros.

# Returns
- `J`: m × n, the derivative of each residual with respect to each coordinate (per step).
- `curvature`: m × n, the second derivative along each axis (`NaN` where an axis has one point).

Divide the columns of `J` by the steps to get derivatives in the transformed parameters.
"""
function fd_jacobian(Z::AbstractMatrix, R::AbstractMatrix; centre = nothing)
    size(Z, 1) == size(R, 1) || throw(ArgumentError("fd_jacobian: Z and R need one row per point"))
    n, m = size(Z, 2), size(R, 2)
    c = centre === nothing ? findfirst(k -> all(iszero, Z[k, :]), 1:size(Z, 1)) : centre
    c === nothing && throw(ArgumentError("fd_jacobian: no centre (a row of zeros) in Z"))
    r0 = R[c, :]
    J = fill(NaN, m, n); H = fill(NaN, m, n)
    for i in 1:n
        ax = [k for k in 1:size(Z, 1) if k != c && Z[k, i] != 0 && all(iszero, Z[k, [1:i-1; i+1:n]])]
        isempty(ax) && throw(ArgumentError("fd_jacobian: no axis point for coordinate $i"))
        if length(ax) == 1
            a = Z[ax[1], i]; J[:, i] = (R[ax[1], :] .- r0) ./ a
        else
            # the two axis points nearest the centre: r(z) = r0 + g z + ½ h z² through (0, r0), (a, ra), (b, rb)
            ax = ax[sortperm(abs.(Z[ax, i]))][1:2]
            a, b = Z[ax[1], i], Z[ax[2], i]
            a == b && throw(ArgumentError("fd_jacobian: two axis points at the same step on coordinate $i"))
            da, db = R[ax[1], :] .- r0, R[ax[2], :] .- r0
            J[:, i] = (da .* b^2 .- db .* a^2) ./ (a * b * (b - a))
            H[:, i] = 2 .* (db .* a .- da .* b) ./ (a * b * (b - a))
        end
    end
    return J, H
end

"""
    LocalQuadratic

A local model of the residuals, r(z) ≈ r0 + J z + ½ H z² (H z² elementwise: one curvature per residual and coordinate,
no cross terms), fitted by [`fit_local_quadratic`](@ref). Fields `r0` (m), `J` (m × n), `H` (m × n), and `rmse` (the
fit's root mean squared error per residual, in the residuals' units). Evaluate with [`predict_local`](@ref).
"""
struct LocalQuadratic
    r0::Vector{Float64}
    J::Matrix{Float64}
    H::Matrix{Float64}
    rmse::Vector{Float64}
end

"""
    fit_local_quadratic(Z, R; curvature = true, weights = nothing) -> LocalQuadratic

Least-squares fit of each residual on the design points: r(z) = r0 + J z + ½ H z² with one curvature per coordinate
(`curvature = true`, needs at least 1 + 2n points, e.g. the axis design) or the linear model r0 + J z
(`curvature = false`, at least 1 + n points).

# Arguments
- `Z`: design points (rows, coordinates); `R`: their residual vectors (rows). Rows of `R` with a `NaN` are dropped.

# Keywords
- `weights`: one weight per point (e.g. larger near the centre); by default all equal.

Check the fit before trusting it: fit on the centre and axes and compare [`predict_local`](@ref) with the joint moves
(points the fit has not seen), as in the guide.
"""
function fit_local_quadratic(Z::AbstractMatrix, R::AbstractMatrix; curvature::Bool = true, weights = nothing)
    ok = [!any(isnan, R[k, :]) for k in 1:size(R, 1)]
    Z = Float64.(Z[ok, :]); R = Float64.(R[ok, :])
    k, n = size(Z)
    X = curvature ? hcat(ones(k), Z, 0.5 .* Z .^ 2) : hcat(ones(k), Z)
    k >= size(X, 2) || throw(ArgumentError("fit_local_quadratic: $(k) points for $(size(X, 2)) coefficients per residual"))
    w = weights === nothing ? ones(k) : Float64.(weights[ok])
    sw = sqrt.(w)
    B = (sw .* X) \ (sw .* R)                       # (1 + n [+ n]) × m
    rmse = vec(sqrt.(mean(abs2, R .- X * B; dims = 1)))
    H = curvature ? Matrix(B[n+2:end, :]') : zeros(size(R, 2), n)
    return LocalQuadratic(B[1, :], Matrix(B[2:n+1, :]'), H, rmse)
end

"""
    predict_local(q, z) -> Vector{Float64}
    predict_local(q, Z::AbstractMatrix) -> Matrix{Float64}

The residuals the local model `q` predicts at `z` (or at each row of `Z`). The predicted objective is
`sum(abs2, predict_local(q, z))`.
"""
predict_local(q::LocalQuadratic, z::AbstractVector) = q.r0 .+ q.J * z .+ 0.5 .* (q.H * (z .^ 2))
predict_local(q::LocalQuadratic, Z::AbstractMatrix) = reduce(vcat, (predict_local(q, Z[k, :])' for k in 1:size(Z, 1)))

"""
    minimize_local(q; box = 1.0, zl = -Inf, zu = Inf, starts = 20, rng = StableRNG(1)) -> (z, f)

Minimise the objective the local model predicts, ‖r0 + J z + ½ H z²‖², over the box |zᵢ| ≤ `box` steps intersected
with the bounds [`zl`, `zu`] (from [`z_bounds`](@ref)). Projected Gauss-Newton with Levenberg-Marquardt damping, from
the centre and from `starts` random points of the box; the best result is returned.

A local model is only trustworthy near the points it was fitted on, so the usual use is a few boxes (1, 2, 3 steps),
running all of their minimisers in the next round and keeping whichever the model actually confirms.

# Returns
- `z`: the minimiser, in coordinates (map back with [`from_coords`](@ref)).
- `f`: the predicted objective there.
"""
function minimize_local(q::LocalQuadratic; box::Real = 1.0, zl = -Inf, zu = Inf, starts::Int = 20, rng = StableRNG(1),
                        maxiter::Int = 200)
    n = size(q.J, 2)
    lo = max.(-box, zl isa AbstractVector ? zl : fill(zl, n)); hi = min.(box, zu isa AbstractVector ? zu : fill(zu, n))
    all(lo .<= 0 .<= hi) || throw(ArgumentError("minimize_local: the centre is outside the bounds"))
    f(z) = sum(abs2, predict_local(q, z))
    function descend(z)
        z = clamp.(z, lo, hi); μ = 1e-3
        for _ in 1:maxiter
            r = predict_local(q, z); Jz = q.J .+ q.H .* z'            # ∂r/∂z at z
            g = Jz' * r
            step = -((Jz' * Jz + μ * I) \ g)
            znew = clamp.(z .+ step, lo, hi)
            if f(znew) < f(z) - 1e-14
                done = maximum(abs.(znew .- z)) < 1e-10
                z = znew; μ = max(μ / 3, 1e-12)
                done && break
            else
                μ *= 10
                μ > 1e12 && break
            end
        end
        return z
    end
    best = descend(zeros(n))
    for _ in 1:starts
        z = descend(lo .+ rand(rng, n) .* (hi .- lo))
        f(z) < f(best) && (best = z)
    end
    return best, f(best)
end
