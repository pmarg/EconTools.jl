#=
Batch fixed point for equilibrium objects computed by expensive runs (v2.10.0, 24 December 2026)

An equilibrium object x (a vector of prices, taxes, reference levels, ...) solves x = T(x), where T(x) is what a
simulation implies when agents take x as given. Each evaluation of T is a cluster run, so the solver, like BatchLM,
never calls the model: it asks for points, the user runs them and tells it the implied values back.

The update is Newton's method on g(x) = T(x) − x with an estimated Jacobian: from the slope of T that the user expects
(`slope`, e.g. the response of a cluster's mean to its reference, from a pass-through run), refined by least squares
on every point evaluated so far once there are enough. With `slope = 0` and no data the first step is the plain
iteration x ← T(x); with a slope s it is x ← x + g/(1 − s), the damped update that converges in one step when T is
linear with slope s. Guide: docs/guide/fixed_point.md.
=#

"""
    BatchFixedPoint(x0; slope = 0.0, tol = 1e-3, batch = 1, probe = 0.0, maxstep = Inf)

State of the solution of x = T(x), started at `x0`, with evaluations of T done outside Julia.

# Arguments
- `x0`: the first guess (a vector; a scalar problem is a vector of length one).

# Keywords
- `slope`: the expected Jacobian of T, dT/dx: a scalar (the same slope on the diagonal, none across coordinates), a
  vector (one per coordinate) or a matrix. It sets the first steps; once the evaluated points identify the Jacobian it
  is estimated from them. 0 gives the plain iteration x ← T(x); values in (0, 1) are typical for a reference level that
  responds partly to its own value.
- `tol`: convergence when the largest |T(x) − x| at a point is below `tol` (in the units of x).
- `batch`: points per round. With `batch > 1`, the extra points are the Newton point moved by `probe` in one coordinate
  each (cycling through the coordinates), which identifies the Jacobian sooner; useful when a round costs a queue wait
  and the cluster has room for more runs.
- `probe`: the size of those moves (default: 1% of the largest |x0|, or 0.01).
- `maxstep`: the largest move of any coordinate in one step (a trust limit).

# Example
```julia
st = BatchFixedPoint([30.0, 29.0, 28.0]; slope = 0.25, tol = 0.005)
while !converged(st)
    X = ask(st)                   # guesses to run, one per row
    TX = run_and_measure(X)       # yours: the value each run implies, one row per guess
    tell!(st, X, TX)
    save_state("fp.jls", st)      # resume later with load_state
end
x, gap = best(st)
```
"""
mutable struct BatchFixedPoint
    X::Matrix{Float64}          # evaluated points (k × n)
    TX::Matrix{Float64}         # T at those points
    S0::Matrix{Float64}         # prior Jacobian of T
    xnext::Vector{Float64}
    tol::Float64
    batch::Int
    probe::Float64
    maxstep::Float64
    iter::Int
    stage::Symbol               # :iterate, :converged
    log::Vector{NamedTuple}
end

function BatchFixedPoint(x0::AbstractVector; slope = 0.0, tol::Real = 1e-3, batch::Int = 1, probe = nothing,
                         maxstep::Real = Inf)
    n = length(x0)
    S0 = slope isa AbstractMatrix ? Float64.(slope) : slope isa AbstractVector ? Matrix(Diagonal(Float64.(slope))) :
         Float64(slope) * Matrix(1.0I, n, n)
    size(S0) == (n, n) || throw(ArgumentError("BatchFixedPoint: slope must be a scalar, n-vector or n × n matrix"))
    pr = probe === nothing ? 0.01 * max(maximum(abs.(x0)), 1.0) : Float64(probe)
    return BatchFixedPoint(zeros(0, n), zeros(0, n), S0, Float64.(x0), Float64(tol), batch, pr, Float64(maxstep), 0,
                           :iterate, NamedTuple[])
end

"""
    ask(st::BatchFixedPoint) -> Matrix{Float64}

The guesses to evaluate next, one per row (`batch` rows; none once converged). Row 1 is the solver's best guess of the
fixed point; the others are probes around it.
"""
function ask(st::BatchFixedPoint)
    n = length(st.xnext)
    st.stage == :converged && return zeros(0, n)
    rows = [copy(st.xnext)]
    for j in 1:st.batch-1
        z = copy(st.xnext); z[mod1(j + st.iter, n)] += st.probe; push!(rows, z)
    end
    return reduce(vcat, (r' for r in rows))
end

"""
    tell!(st::BatchFixedPoint, X, TX) -> st

Report guesses `X` (rows) and the values `TX` (rows) that T implied at them. Rows with a `NaN` are skipped; points need
not be the ones asked (earlier runs can be told too). The next guess is a Newton step from the point with the smallest
gap |T(x) − x|, with the Jacobian estimated from all points (see [`fp_jacobian`](@ref)).
"""
function tell!(st::BatchFixedPoint, X::AbstractMatrix, TX::AbstractMatrix)
    size(X) == size(TX) || throw(ArgumentError("tell!: X and TX need the same shape"))
    ok = [!any(isnan, TX[k, :]) && !any(isnan, X[k, :]) for k in 1:size(X, 1)]
    st.X = vcat(st.X, Float64.(X[ok, :])); st.TX = vcat(st.TX, Float64.(TX[ok, :]))
    isempty(st.X) && return st
    st.iter += 1
    gaps = [maximum(abs.(st.TX[k, :] .- st.X[k, :])) for k in 1:size(st.X, 1)]
    b = argmin(gaps)
    push!(st.log, (iter = st.iter, told = count(ok), gap = gaps[b]))
    if gaps[b] < st.tol
        st.stage = :converged; st.xnext = st.X[b, :]
        return st
    end
    xb = st.X[b, :]; g = st.TX[b, :] .- xb
    G = fp_jacobian(st) - I                         # Jacobian of g = T − x
    step = -(G \ g)
    m = maximum(abs.(step)); m > st.maxstep && (step .*= st.maxstep / m)
    st.xnext = xb .+ step
    return st
end

"""
    fp_jacobian(st::BatchFixedPoint) -> Matrix{Float64}

The Jacobian of T used for the next step: the prior `slope` until the evaluated points identify it, then the least-
squares slope of T on the points (T(x) ≈ a + S x over the most recent 3n points), shrunk towards the prior when the
points are nearly collinear (ridge, as BatchLM's Jacobian).
"""
function fp_jacobian(st::BatchFixedPoint; μ::Real = 1e-6)
    k, n = size(st.X)
    k < n + 1 && return st.S0
    idx = max(1, k - 3n + 1):k
    X = st.X[idx, :]; T = st.TX[idx, :]
    xm = vec(mean(X; dims = 1)); tm = vec(mean(T; dims = 1))
    Xc = X .- xm'; Tc = T .- tm'
    scale = max(maximum(abs.(Xc)), eps())
    # ridge towards the prior: (Xc'Xc + λI) S' = Xc'Tc + λ S0'
    λ = μ * scale^2 * length(idx) + (rank(Xc; rtol = 1e-8) < n ? scale^2 : 0.0)
    return Matrix(((Xc' * Xc + λ * I) \ (Xc' * Tc .+ λ .* st.S0'))')
end

"""
    converged(st::BatchFixedPoint) -> Bool
"""
converged(st::BatchFixedPoint) = st.stage == :converged

"""
    best(st::BatchFixedPoint) -> (x, gap)

The evaluated guess with the smallest largest gap max |T(x) − x|, and that gap (`(st.xnext, Inf)` before any tell).
"""
function best(st::BatchFixedPoint)
    isempty(st.X) && return (copy(st.xnext), Inf)
    gaps = [maximum(abs.(st.TX[k, :] .- st.X[k, :])) for k in 1:size(st.X, 1)]
    b = argmin(gaps)
    return (st.X[b, :], gaps[b])
end

save_state(path::AbstractString, st::BatchFixedPoint) = (serialize(path, st); path)
