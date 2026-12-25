# A paper's numbers from scripts

Every model number in a paper should come from a script that reads the result files, never be typed by hand. Then a
new estimate updates every table and every number in the text in one command, and nothing is left stale. The pattern
has two parts:

- **Table rows.** A script writes the body rows of each table to a `.tex` file. The paper keeps the caption, header and
  notes, and reads the rows inside its `tabular`.
- **Numbers in the text.** A script writes `\newcommand` macros (`\cfShareRef` → `63\%`). The text uses the macros.

When the results change, `diff_macros` lists what changed: sign flips, large moves, numbers added or removed. That list
feeds the response letter and the change log.

## Formatting numbers

```julia
using EconTools

latex_signed(0.287)        # "\$+0.29\$": a change, with its sign
latex_signed(-0.004)       # "\$0.00\$": no sign on a zero
latex_pct(0.634)           # "63\\%": a share as whole per cent
latex_plain(-0.03)         # "\$-0.03\$": a level; negatives in math mode
latex_number(1.1051)       # "1.11": for a macro
```

## Table rows

```julia
dir = mktempdir()
rows = [latex_row("Reference BMI", [latex_signed(0.69), latex_signed(-0.71), latex_pct(0.63)]),
        latex_row("Education shares", [latex_signed(0.10), latex_signed(-0.12), latex_pct(0.10)]),
        "\\midrule",
        latex_row("Place", [latex_signed(0.83), latex_signed(-0.84), latex_pct(0.75)])]
write_latex_rows(joinpath(dir, "cluster_decomp.tex"), rows; source = "analysis/paper_tables.jl")
print(read(joinpath(dir, "cluster_decomp.tex"), String))
```

In the paper, read the rows with a primitive `\input`. A plain `\input` inside a `tabular` breaks `\midrule`
("Misplaced \noalign"):

```latex
\makeatletter\newcommand{\inputrows}[1]{\@@input #1 }\makeatother   % preamble
...
\begin{tabular}{lrrr}
\toprule
 & Hot & Cold & Share \\
\midrule
\inputrows{tables/generated/cluster_decomp}
\bottomrule
\end{tabular}
```

## Numbers in the text

```julia
write_latex_macros(joinpath(dir, "numbers.tex"), ["\\cfShareRef" => latex_pct(0.63), "\\cfGapCluster" => latex_number(1.105)];
                   source = "analysis/paper_tables.jl")
read_latex_macros(joinpath(dir, "numbers.tex"))
```

`\input{tables/generated/numbers}` in the preamble, then "the reference accounts for \cfShareRef{} of the gap".

## What changed between two versions

Keep a copy of `numbers.tex` from the version a referee saw. After a re-estimate, compare:

```julia
old = joinpath(dir, "numbers_submitted.tex")
write_latex_macros(old, ["\\cfShareRef" => "71\\%", "\\cfGapCluster" => "1.10", "\\cfEffect" => "\$-0.05\$", "\\cfOld" => "3"])
new = joinpath(dir, "numbers.tex")
write_latex_macros(new, ["\\cfShareRef" => "63\\%", "\\cfGapCluster" => "1.11", "\\cfEffect" => "\$0.02\$", "\\cfNew" => "4"])

diff_macros(old, new; rel = 0.10)
```

Flags, in the order they are listed:

| flag | means |
|---|---|
| `sign` | the number changed sign (report it) |
| `large` | it moved by more than `rel` of its old value (report it) |
| `added`, `removed` | a macro exists in only one version |
| `changed` | any other difference (small moves, a change of text) |
| (empty) | identical |

`abs_tol` keeps numbers near zero from being flagged `large` for tiny absolute moves.

## In a project

ObesityClusters' `analysis/paper_tables.jl` reads the result folders named in `paper/tables/generated/sources.toml` and
writes every table's rows and `numbers.tex`. A new estimate changes only `sources.toml`.

## Reference

| Function | Does |
|---|---|
| `latex_signed`, `latex_pct`, `latex_plain`, `latex_number` | number formats |
| `latex_row(label, cells; width)` | one table row |
| `write_latex_rows(path, lines; source)` | table body rows, with a "generated, do not edit" header |
| `write_latex_macros(path, pairs; source)` | `\newcommand` macros |
| `read_latex_macros(path)` | the macros in a file |
| `diff_macros(old, new; rel, abs_tol)` | what changed between two versions |
