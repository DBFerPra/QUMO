<!-- claude-projects-attribution: {"github_login":"DBFerPra"} -->
_Requested by **Diego** · [project thread](https://claude.ai/code/project/chan_01DgF35A4wg5SqzJagS5cJzq?thread=cmsg_01DgF35A4wg5SqzJagS5cJzqGtdNUSxtZAnEyK5QU6xHHE)_

## What was wrong

`from_stim` charged its 50,000,000-line budget while `_run_block` built the circuit. Text past the budget was therefore refused only after the budget had been spent. On `a8b329a2`, through the Python extension:

| input | time | peak RSS |
|---|---|---|
| `REPEAT 1000000000 {\nH 0\n}\n` (26 bytes) | 9.0 s | 4,685 MB |
| 25 nested `REPEAT 2` around `H 0` | 8.3 s | 2,354 MB |

Both end in QM-E734. Some over-budget text never gets there: in an independent review, 4 of 60 sampled over-budget texts aborted the process on main, on an 18,253,611,008-byte allocation (SIGILL, exit 132, 15 GB machine), for example `REPEAT 999999999999999999 {\nR 0\nM(0.2) 1\nDETECTOR rec[-1]\n}\n`. This PR refuses all 4 with QM-E734 in under 1 ms. The same path serves `qumo.from_stim` and the MCP tool `qumo_stim_import`.

## The fix

`_count_unrolled` (in `qumo/qec/stim_text.mojo`) computes exactly what `_run_block` charges, without running a line. The charges are one per line run (the `REPEAT` line too) and one per pass.

- **How it counts:** it walks the first pass of each `REPEAT` and multiplies the other passes out, so it does not overflow.
- **What it returns:** the line at which the budget is passed.
- **Where it runs:** `from_stim` calls it after `_max_qubit` and before the builder.
- **Structural errors:** a `REPEAT` nested too deeply, a bad count, an unclosed block or a stray `}` that comes before the budget is passed is left to `_run_block`, which reports it as before.
- **Refactoring:** the block-end scan moves to `_block_end`, shared by both walks. `_run_block` keeps its own budget checks as a backstop.

Measured at `5a33e7da`, which differs from this PR's `e914fda9` only in comments and docs wording (Mojo 1.3.0; 4 cores, 15 GB, Linux; median of 3 runs, alternated with main; the machine is noisy):

| input | main | this PR |
|---|---|---|
| `REPEAT 1000000000 { H 0 }` | 9.0 s, 4,685 MB | under 1 ms, 26 MB, same message and line |
| 25 nested `REPEAT 2` | 8.3 s, 2,354 MB | under 1 ms, 26 MB, same message and line |
| d=11 surface-code memory text, 176 KB (two series, median of 7 each) | 4.9 ms / 7.5 ms | 5.0 ms / 7.3 ms: no measurable change |
| **slower:** 1M lines of `H 0` under 256 nested `REPEAT 1` | 0.90 s | 1.29 s to 1.35 s (+44 to +51 %, two series of 3) |

The slower row is expected: the counter repeats the block-end scans once, which is O(lines × nesting).

## One behaviour change

Text past the budget whose instruction error would run before the budget is passed now gets the budget error, as the qubit bound of `_max_qubit` already did. For example, `REPEAT 1000000000 {\nX_ERROR(2) 0\n}\n` gave `line 2: X_ERROR probability 2.0 is outside [0, 1].` and now gives `line 2: more than 50000000 instructions after unrolling.`

In two cases this changes the error code from QM-E732 to QM-E734: `PAULI_CHANNEL_2` with other than 15 probabilities, and `E`, `CORRELATED_ERROR` or `ELSE_CORRELATED_ERROR` with no targets. Text within the budget imports, or fails, exactly as before.

## Not changed

- **`parse_dem`.** Over-budget DEM text also builds before it is refused: a 1,423-byte `repeat 1000000000 { error(0.1) D0 … D299 }` took 12.8 s and 2,734 MB before QM-E735 on main. It needs a counter that does not raise and its own precedence analysis, so it is left for a follow-up.
- **The budget counts lines, not operations.** Text within it can still be large: the 160-byte `REPEAT 200000 { H 0 1 … 49 }` imports at a 3.2 GB peak, and the 30-byte `REPEAT 24999999 {\nMPP X0*Z1\n}\n` aborts on the same 18 GB allocation, on main and here alike. A budget on operations would be a separate change.

## Tests

`tests/test_stim_interop.mojo`:

- **New `test_unrolled_count`:**
  - exact counts, checked against `_run_block`'s own `b.count`;
  - the crossing line at every budget for a nested text;
  - saturation;
  - deferral to `_run_block`.
- **Additions to `test_nesting_and_budget`:**
  - over-budget bodies that would fail on their first run, so only a count made first gives the budget error;
  - the messages and lines main gives;
  - structural errors that come first;
  - the name rule (`REPEAT(1)`, `Repeat`, `REPEAT[t]`, `} 3`);
  - the boundary at exactly 50,000,000 lines.

With this PR's test file, `test_nesting_and_budget` fails on `a8b329a2` at its first new assertion, which gives the X_ERROR message. (`test_unrolled_count` needs the new function, so it cannot run there.)

## Checks run

At `5a33e7da`, Mojo 1.3.0 (re-run at `e914fda9`: `test_stim_interop.mojo` OK, `make check-docs` PASS, `git diff --check` clean):

- `tests/test_stim_interop.mojo`: OK.
- `tests/test_dem_compare.mojo`: OK.
- `tests/test_mcp.mojo`: OK.
- `make py`, then `pytest -q python/tests`: 154 passed, 6 skipped (these need `build/qumo`).
- `uvx ruff@0.17.6 check --select E9,F63,F7,F82 python plugins/hardware agents/qumo_agents agents/tests examples bench`: all checks passed.
- `make check-docs`: PASS, 1467 links.
- `make check-layering`: PASS.
- `git diff --check`: clean.

`make test` and `make examples` were not run.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_011izveTVTu4nfUTysjcrD7M
