#=
Project workflow helpers (v2.9.0, 23 December 2026)

- data_root, raw_path: the raw-data folder shared by projects, named by the environment variable DATA_ROOT
- parse_settings, dedupe_settings: run settings written as KEY=value tokens (a run's line in a grid file, a job's
  environment), each key once at its last value, which is the value `env` applies when a key is repeated
=#

"""
    data_root() -> String

The raw-data folder shared by projects: `ENV["DATA_ROOT"]`. Set it on each computer; without it, a default folder in
the home directory is used.
"""
data_root() = get(ENV, "DATA_ROOT", joinpath(homedir(), "Dropbox", "WorkingPapers", "Data"))

"""
    raw_path(parts...) -> String

A path inside the shared raw-data folder, e.g. `raw_path("nhanes", "DEMO_J.xpt")`.
"""
raw_path(parts::AbstractString...) = joinpath(data_root(), parts...)

"""
    parse_settings(s) -> Vector{Pair{String,String}}

The `KEY=value` tokens of `s` in order, each key once at its last value (as `env` applies repeated keys). Tokens
without `=` are skipped, so a grid line's leading run name can be passed as is.
"""
function parse_settings(s::AbstractString)
    toks = [t for t in split(s) if occursin('=', t)]
    keys_ = [String(split(t, '='; limit = 2)[1]) for t in toks]
    [keys_[i] => String(split(toks[i], '='; limit = 2)[2]) for i in eachindex(toks) if findnext(==(keys_[i]), keys_, i + 1) === nothing]
end

"""
    dedupe_settings(s) -> String

`s` with each `KEY=value` token's key once, at its last value; the order of the kept tokens is preserved and tokens
without `=` are kept where they are.
"""
function dedupe_settings(s::AbstractString)
    toks = split(s)
    key(t) = occursin('=', t) ? split(t, '='; limit = 2)[1] : nothing
    k = key.(toks)
    join([t for (i, t) in enumerate(toks) if k[i] === nothing || findnext(==(k[i]), k, i + 1) === nothing], " ")
end
