# A paper's numbers from scripts

Every model number in a paper should come from a script that reads the result files, never be typed by hand. Then a
new estimate updates every table and every number in the text in one command, and nothing is left stale. The pattern
has two parts:

- **Table rows.** A script writes the body rows of each table to a `.tex` file. The paper keeps the caption, header and
  notes, and reads the rows inside its `tabular`.
- **Numbers in the text.** A script writes `\newcommand` macros (`\shareTaxes` → `40\%`). The text uses the macros.

When the results change, `diff_macros` lists what changed: sign flips, large moves, numbers added or removed. That list
feeds the response letter and the change log.

## Formatting numbers

```julia
using EconTools

latex_signed(0.248)        # "\$+0.25\$": a change, with its sign
latex_signed(-0.004)       # "\$0.00\$": no sign on a zero
latex_pct(0.404)           # "40\\%": a share as whole per cent
latex_plain(-0.03)         # "\$-0.03\$": a level; negatives in math mode
latex_number(1.2345)       # "1.23": for a macro
```

## Table rows

```julia
dir = mktempdir()
rows = [latex_row("Taxes", [latex_signed(0.40), latex_signed(-0.40), latex_pct(0.40)]),
        latex_row("Wages", [latex_signed(0.20), latex_signed(-0.30), latex_pct(0.25)]),
        "\\midrule",
        latex_row("Both", [latex_signed(0.60), latex_signed(-0.70), latex_pct(0.65)])]
write_latex_rows(joinpath(dir, "decomposition.tex"), rows; source = "analysis/paper_tables.jl")
print(read(joinpath(dir, "decomposition.tex"), String))
```

In the paper, read the rows with a primitive `\input`. A plain `\input` inside a `tabular` breaks `\midrule`
("Misplaced \noalign"):

```latex
\makeatletter\newcommand{\inputrows}[1]{\@@input #1 }\makeatother   % preamble
...
\begin{tabular}{lrrr}
\toprule
 & North & South & Share \\
\midrule
\inputrows{tables/generated/decomposition}
\bottomrule
\end{tabular}
```

## Numbers in the text

```julia
write_latex_macros(joinpath(dir, "numbers.tex"), ["\\shareTaxes" => latex_pct(0.40), "\\gapRegions" => latex_number(1.2)];
                   source = "analysis/paper_tables.jl")
read_latex_macros(joinpath(dir, "numbers.tex"))
```

`\input{tables/generated/numbers}` in the preamble, then "taxes account for \shareTaxes{} of the gap".

## What changed between two versions

Keep a copy of `numbers.tex` from the version a referee saw. After a re-estimate, compare:

```julia
old = joinpath(dir, "numbers_submitted.tex")
write_latex_macros(old, ["\\shareTaxes" => "50\\%", "\\gapRegions" => "1.20", "\\effectTransfer" => "\$-0.05\$", "\\countOld" => "3"])
new = joinpath(dir, "numbers.tex")
write_latex_macros(new, ["\\shareTaxes" => "40\\%", "\\gapRegions" => "1.21", "\\effectTransfer" => "\$0.02\$", "\\countNew" => "4"])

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

Keep one script that writes every table's rows and `numbers.tex`, and one small file that names the result folders it
reads. A new estimate then changes only that file.

## Reference

| Function | Does |
|---|---|
| `latex_signed`, `latex_pct`, `latex_plain`, `latex_number` | number formats |
| `latex_row(label, cells; width)` | one table row |
| `write_latex_rows(path, lines; source)` | table body rows, with a "generated, do not edit" header |
| `write_latex_macros(path, pairs; source)` | `\newcommand` macros |
| `read_latex_macros(path)` | the macros in a file |
| `diff_macros(old, new; rel, abs_tol)` | what changed between two versions |
