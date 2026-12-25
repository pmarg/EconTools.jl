#=
Checks for numerical code (v2.10.0, 24 December 2026)
- golden_check: a regression test that compares a computation's output with stored checksums, bit for bit, so that a
  refactoring or a speed-up that should not move any number can be verified in minutes;
- check_maximizer: whether a local solver's maximum is the maximum, by multistart and perturbation.
Guide: docs/guide/checks.md.
=#
using SHA

"""
    golden_digest(x) -> String

SHA-256 (hex) of a numerical array's `Float64` bytes (integers and booleans are converted to `Float64` first; a number
counts as a one-element array). Equal digests mean bitwise-equal arrays.
"""
golden_digest(x::AbstractArray{<:Real}) = bytes2hex(sha256(reinterpret(UInt8, vec(Array{Float64}(x)))))
golden_digest(x::Real) = golden_digest([x])

"""
    golden_check(outputs, file; save = false) -> (pass, report)

A bitwise regression test. `outputs` is a dictionary name => numerical array (or number) from a reduced run of your
code. With `save = true` their digests are written to `file` (commit it); otherwise they are compared with the digests
in `file`.

# Returns
- `pass::Bool`: every array in `file` is present and bitwise identical (always `true` after a save).
- `report::DataFrame`: `name`, `status` (`"same"`, `"DIFFERENT"`, `"missing"` from outputs, `"new"`: not in `file`).

# Example
```julia
out = Dict("V" => V, "policy_c" => c, "panel_bmi" => panel.bmi)
pass, rep = golden_check(out, "test/golden/sha256.txt")             # compare
golden_check(out, "test/golden/sha256.txt"; save = true)            # only after a change meant to move numbers
```
Bitwise equality needs the same Julia version, the same number of threads or ranks where results depend on the order
of reductions, and fixed random seeds.
"""
function golden_check(outputs::AbstractDict, file::AbstractString; save::Bool = false)
    dig = Dict(string(k) => golden_digest(v) for (k, v) in outputs)
    if save
        mkpath(dirname(abspath(file)))
        open(file, "w") do io
            println(io, "# golden_check digests: SHA-256 of each array's Float64 bytes")
            for k in sort(collect(keys(dig)))
                println(io, k, " ", dig[k])
            end
        end
        return true, DataFrame(name = sort(collect(keys(dig))), status = "saved")
    end
    isfile(file) || error("golden_check: no $file (run once with save = true)")
    ref = Dict(String(split(l)[1]) => String(split(l)[2]) for l in readlines(file) if !startswith(l, "#") && !isempty(strip(l)))
    names = sort(collect(union(keys(ref), keys(dig))))
    status = [!haskey(dig, k) ? "missing" : !haskey(ref, k) ? "new" : dig[k] == ref[k] ? "same" : "DIFFERENT" for k in names]
    return all(s -> s in ("same", "new"), status), DataFrame(name = names, status = status)
end

"""
    check_maximizer(f, xhat, lb, ub; starts = 200, perturb = 1e-6, rng = StableRNG(1)) -> NamedTuple

Is `xhat` the maximum of `f` on the box [`lb`, `ub`]? For a solver's answer at one state (a consumption-saving choice,
a portfolio share), evaluates `f` at `starts` points spread over the box (a Latin hypercube) and at `xhat` moved by
±`perturb` × (ub − lb) in each coordinate, and reports any point that does better.

# Arguments
- `f`: the objective (to maximise), a function of a vector.
- `xhat`: the solver's answer; `lb`, `ub`: the bounds of the choice.

# Returns
A named tuple: `ok` (no point beats `xhat` by more than a relative 1e-10), `fhat` = f(xhat), `best_x`, `best_f` (the
best point found, `xhat` if none is better), `gain` (best_f − fhat), `local_gain` (the best gain among the
perturbations alone: positive means `xhat` is not even a local maximum) and `global_gain` (among the spread points: a
positive value with `local_gain ≤ 0` is a different local maximum, so the solver needs a multistart).
"""
function check_maximizer(f, xhat::AbstractVector, lb::AbstractVector, ub::AbstractVector; starts::Int = 200,
                         perturb::Real = 1e-6, rng = StableRNG(1))
    n = length(xhat); fhat = f(xhat)
    tolf = 1e-10 * max(abs(fhat), 1.0)
    best_x, best_f = copy(Float64.(xhat)), fhat
    local_gain = -Inf
    for i in 1:n, s in (-1, 1)
        x = copy(Float64.(xhat)); x[i] = clamp(x[i] + s * perturb * (ub[i] - lb[i]), lb[i], ub[i])
        fx = f(x); local_gain = max(local_gain, fx - fhat)
        fx > best_f && ((best_x, best_f) = (x, fx))
    end
    global_gain = -Inf
    U = (latin_hypercube(n, starts; rng = rng) .+ 1) ./ 2
    for k in 1:starts
        x = lb .+ U[k, :] .* (ub .- lb)
        fx = f(x); global_gain = max(global_gain, fx - fhat)
        fx > best_f && ((best_x, best_f) = (x, fx))
    end
    return (ok = best_f - fhat <= tolf, fhat = fhat, best_x = best_x, best_f = best_f, gain = best_f - fhat,
            local_gain = local_gain, global_gain = global_gain)
end
