#=
Generated tables and numbers for a paper (v2.9.0, 23 December 2026)

Every number a paper reports comes from a script: table body rows are written to a file that the LaTeX source reads
inside its tabular (with a primitive input, since `\input` breaks `\midrule` there:
`\makeatletter\newcommand{\inputrows}[1]{\@@input #1 }\makeatother`), and numbers quoted in the text are written as
`\newcommand` macros. Caption, header and notes stay in the LaTeX source.
=#

"""
    latex_signed(x; digits = 2) -> String

A change in math mode with its sign (`\$+0.29\$`, `\$-0.69\$`); a value that rounds to zero has no sign (`\$0.00\$`).
"""
function latex_signed(x::Real; digits::Int = 2)
    s = @sprintf("%.*f", digits, x)
    occursin(r"^-?0\.?0*$", s) && return "\$" * replace(s, "-" => "") * "\$"
    "\$" * (x > 0 ? "+" : "") * s * "\$"
end

"""
    latex_pct(x) -> String

A share as a whole per cent (`63\\%`); negatives in math mode (`\$-9\$\\%`).
"""
latex_pct(x::Real) = (p = round(Int, 100x); p < 0 ? "\$$(p)\$\\%" : "$(p)\\%")

"""
    latex_plain(x; digits = 2) -> String

A level without a plus sign (`0.16`); negatives in math mode (`\$-0.03\$`); a value that rounds to zero is `0.00`.
"""
function latex_plain(x::Real; digits::Int = 2)
    s = @sprintf("%.*f", digits, x)
    occursin(r"^-0\.?0*$", s) && return s[2:end]
    x < 0 ? "\$" * s * "\$" : s
end

"""
    latex_row(label, cells; width = 40) -> String

One table row: the label padded to `width`, the cells joined by ` & `, ended by `\\\\`.
"""
latex_row(label::AbstractString, cells; width::Int = 40) = rpad(label, width) * " & " * join(cells, " & ") * " \\\\"

"""
    write_latex_rows(path, lines; source = "") -> Int

Write table body lines (rows from `latex_row`, rules such as `\\midrule`) to `path`, after a comment naming the
generator (`source`). Returns the number of rows written.
"""
function write_latex_rows(path::AbstractString, lines::AbstractVector{<:AbstractString}; source::AbstractString = "")
    mkpath(dirname(path))
    write(path, "% generated" * (isempty(source) ? "" : " by " * source) * ": do not edit\n" * join(lines, "\n") * "\n")
    count(l -> endswith(rstrip(l), "\\\\"), lines)
end

"""
    write_latex_macros(path, macros; source = "")

Write `\\newcommand{name}{value}` for each `name => value` pair (names with their backslash, e.g. `"\\\\gapCluster"`).
"""
function write_latex_macros(path::AbstractString, macros; source::AbstractString = "")
    mkpath(dirname(path))
    open(path, "w") do io
        println(io, "% generated", isempty(source) ? "" : " by " * source, ": do not edit")
        for (k, v) in macros
            println(io, "\\newcommand{", k, "}{", v, "}")
        end
    end
end

"""
    latex_number(x; digits = 2) -> String

A number for a macro: fixed digits, negatives in math mode (`\$-0.69\$`) so the macro works in text.
"""
latex_number(x::Real; digits::Int = 2) = (s = @sprintf("%.*f", digits, x); startswith(s, "-") ? "\$" * s * "\$" : s)

"""
    read_latex_macros(path) -> Dict{String,String}

The `\\newcommand{name}{value}` definitions in a file (such as one written by [`write_latex_macros`](@ref)): name (with
its backslash) => value as written.
"""
function read_latex_macros(path::AbstractString)
    d = Dict{String,String}()
    for m in eachmatch(r"\\(?:re)?newcommand\{?(\\[A-Za-z@]+)\}?\{(.*)\}\s*$"m, read(path, String))
        d[m[1]] = m[2]
    end
    return d
end

# the number in a macro value (`$-0.69$`, `63\%`, `0.16`), or nothing
function _macro_number(s::AbstractString)
    t = replace(s, "\$" => "", "\\%" => "", "{" => "", "}" => "", "\\," => "", "," => "")
    m = match(r"^\s*([+-]?[0-9]*\.?[0-9]+(?:[eE][+-]?[0-9]+)?)\s*$", t)
    m === nothing ? nothing : parse(Float64, m[1])
end

"""
    diff_macros(old, new; rel = 0.10, abs_tol = 0.0) -> DataFrame

What changed between two versions of a paper's generated numbers: `old` and `new` are macro files (paths) or
dictionaries from [`read_latex_macros`](@ref). For the response letter and the change log: every sign flip, every
number that moved by more than `rel` (relative to the old value), and every macro added or removed.

# Keywords
- `rel`: the relative change that counts as large (0.10 = 10%).
- `abs_tol`: changes smaller than this in absolute value are never flagged as large (for numbers near zero, whose
  relative change is noisy).

# Returns
A `DataFrame` with `name`, `old`, `new` (values as written), `old_num`, `new_num` (parsed numbers, `NaN` when a value
is not a number), `change` (new − old) and `flag`: `"sign"`, `"large"`, `"changed"` (any other difference in the
text), `"added"`, `"removed"` or `""`. Sorted with the flagged rows first.

# Example
```julia
d = diff_macros("numbers_december.tex", "paper/tables/generated/numbers.tex")
filter(r -> r.flag in ("sign", "large"), d)
```
"""
function diff_macros(old, new; rel::Real = 0.10, abs_tol::Real = 0.0)
    a = old isa AbstractDict ? old : read_latex_macros(old)
    b = new isa AbstractDict ? new : read_latex_macros(new)
    rows = NamedTuple[]
    for k in sort(collect(union(keys(a), keys(b))))
        va, vb = get(a, k, missing), get(b, k, missing)
        na = va === missing ? nothing : _macro_number(va)
        nb = vb === missing ? nothing : _macro_number(vb)
        xa = na === nothing ? NaN : na; xb = nb === nothing ? NaN : nb
        flag = va === missing ? "added" : vb === missing ? "removed" :
               (na !== nothing && nb !== nothing) ?
                   (sign(xa) * sign(xb) < 0 ? "sign" :
                    abs(xb - xa) > abs_tol && abs(xb - xa) > rel * abs(xa) ? "large" : va == vb ? "" : "changed") :
               (va == vb ? "" : "changed")
        push!(rows, (name = k, old = coalesce(va, ""), new = coalesce(vb, ""), old_num = xa, new_num = xb,
                     change = xb - xa, flag = flag))
    end
    d = DataFrame(rows)
    order = Dict("sign" => 1, "large" => 2, "added" => 3, "removed" => 4, "changed" => 5, "" => 6)
    d.__o = [order[f] for f in d.flag]
    sort!(d, [:__o, :name])
    return select!(d, Not(:__o))
end
