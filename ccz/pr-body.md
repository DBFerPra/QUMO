<!-- claude-projects-attribution: {"github_login":"DBFerPra"} -->
_Requested by **Diego** · [project thread](https://claude.ai/code/project/chan_01DgF35A4wg5SqzJagS5cJzq?thread=cmsg_01DgF35A4wg5SqzJagS5cJzqGtdNUSxtZAnEyK5QU6xHHE)_

The QIR export wrote every `ccz` as 13 calls: `cx`, `t` and `t__adj`, the Clifford+T form that `expand_rule` gives. `ccz` is `ccx` with an H on its target before and after (H X H = Z, so there is no global phase), and `ccx` is already in the exporter's gate set. With this PR a `ccz(a, b, c)` is written as 3 calls, `h(c) ccx(a, b, c) h(c)`. This was listed as a follow-up in #114.

One commit, 3bc2e9c7, on `main` eee4a956 (Mojo 1.3.0 / MAX 26.8.0). It was written on fe8513c (Mojo 1.2.0) and rebased without conflicts; the lines it adds and removes did not change.

Five files: `qumo/ir/qir.mojo`, `tests/test_qir_export.mojo`, `bench/qir_perf.py`, `docs/reference/ai-native.md`, `CHANGELOG.md`. No new error code, no change to `expand_rule`, the compiler or the simulators.

## What changed

- **`_lower` in `qumo/ir/qir.mojo`.** A new branch, beside the exporter's one-qubit rules (`sx`, `sxdg`, `p`, `u`): when the gate is `ccz` and the gate set has `ccx` and `h`, it emits `h(q2)`, `ccx(q0, q1, q2)`, `h(q2)` and adds no phase. Without those two gates in the set it falls through to `expand_rule` as before (the exporter's set always has both). It is one rewrite step, far under `_MAX_LOWERING_STEPS` = 64. Pass 1 (count and size) and pass 2 (write) call `_lower` with the same gate set, so the line count and the size bound still come from the gates that are written.
- **Module docstring.** `ccz` is listed with the exporter's own rules, and "Calls per opcode" moves `ccz` from 13 to the 3-call group. The docstring says that basis translation still uses the 13-gate form.
- **`tests/test_qir_export.mojo`.** `spec_calls(ccz)` is 3. `test_limits` checks the 2^20-line limit with 3 calls per `ccz`. A new test, `test_ccz_is_h_ccx_h`, is described below.
- **`bench/qir_perf.py`.** `LOWERED_CALLS["ccz"]` is 3, and the docstring says "3 5 3 7 6 6 3 calls" and "3 to 7 on the lowered mix". With 13 the script's equal-work check would stop with `output check failed`.
- **`docs/reference/ai-native.md`.** "(multi-qubit gates by `expand_rule`)" becomes "(multi-qubit gates by `expand_rule`, `ccz` as `h ccx h`)".
- **`CHANGELOG.md`.** One bullet under Unreleased, Changed.

## Why only the QIR export

`expand_rule` is shared. Basis translation calls it with the target's gate set (the `expand_rule` call in `qumo/compiler/basis.mojo`), so a `ccz` rule there would change the compiler's output for every basis that has `ccx` and not `ccz`. That is a different change, with its own tests, and this PR does not make it. `git diff main -- qumo/ir/gateset.mojo qumo/compiler qumo/sim` is empty.

## Why it is exact

Let P = |11><11| on the two controls. Then CCX = (1 - P) (x) I + P (x) X, and with H on the target, (I (x) H) CCX (I (x) H) = (1 - P) (x) I + P (x) H X H = (1 - P) (x) I + P (x) Z = CCZ. Nothing is left over, so `qir_lower_gate(ccz)` returns phase 0, as it did, and no phase comment is added. CCZ is symmetric in its three qubits, so the H can go on any of them; it goes on the last operand, which is `ccx`'s target.

Tests and checks against references that do not come from this lowering:

- **New test `test_ccz_is_h_ccx_h`.** For all 6 orders of the operands, `qir_lower_gate` returns phase 0.0 and exactly `[h(t), ccx(a, b, t), h(t)]`. On each of the 8 basis states, those three gates (QUMO's H and CCX, whose matrices `test_gate_meanings_from_qsharp` checks against the Q# definitions) give the column of CCZ = diag(1, 1, 1, 1, 1, 1, 1, -1) written in the test, to 1e-15 per entry; the worst difference is 2.22e-16. For a module with one `ccz(0, 1, 2)`, the body is exactly the three calls, as text, and `h` and `ccx` are the only gates declared.
- **The new tests fail on the old code.** With this commit's `tests/test_qir_export.mojo` on `main` eee4a956 (Mojo 1.3.0), the file stops in `test_gate_set_and_lowering` at `ccz: calls`. On fe8513c (Mojo 1.2.0) it stopped there with left 13, right 3; run alone there, `test_ccz_is_h_ccx_h` stopped at `assert_equal(len(out), 3)` (13 vs 3), and `test_limits` at QM-E592 `#80659 'ccz'`.
- **Existing tests.** `test_gate_set_and_lowering` checks every opcode's lowering, phase included, against the simulator's own `apply_ccz` (a sign flip, `qumo/sim/runner.mojo:169`) on an entangled 3-qubit state in two layouts. `test_readback_all_opcodes` and `test_readback_random_circuits` read the module text back, simulate it and compare with the circuit.
- **`bench/crosscheck/qir.py`** (pyqir 0.12.9, llvm-as 18, qir-runner 0.9.7, QDK 1.34.0), on fe8513c + this commit with Mojo 1.2.0, 2026-12-22: `qir cross-check OK`. The `state` section compares qir-runner's own state (`dumpmachine`) with `qumo statevector` up to global phase: 68 cases (34 opcodes x 2 layouts, `ccz` included), worst difference 3.56e-16. Not re-run on eee4a956.
- **A probe outside the repository**, on the same tree and date. 8 modules from this branch: a 5-qubit entangled state followed by `ccz` in the orders (0,1,2), (4,0,2), (2,4,0), (1,3,4), (3,2,1) and (4,3,0); a mix of `cswap(1,3,4)`, `ccz(4,3,0)` and `ccz(0,2,4)` twice; and a module that calibrates the bit order. pyqir 0.12.9 `verify()` returns None for all 8 and `llvm-as-18` exits 0. qir-runner's state matches a numpy reference that applies CCZ = diag(1, ..., 1, -1) written by hand: worst difference 2.23e-16 up to global phase. Without the `ccz` the same states differ by 0.055 to 0.55. Not re-run on eee4a956.

## What a consumer sees, and the numbers that change

- A `ccz` now calls and declares `__quantum__qis__h__body` and `__quantum__qis__ccx__body` instead of `cx`, `t` and `t__adj`. `ccx` has been in the exporter's gate set from the start (every `ccx` and `cswap` already uses it), and qir-runner, the QDK and `pyqir.qis` have it. A consumer that has no `ccx` can no longer run a module with `ccz`.
- This means fewer calls and lines in the module, not a lower cost to run it. A target with no native Toffoli decomposes `ccx` again. This PR makes no speed or cost claim.
- Calls per `ccz`: 13 to 3. A module of `ccz` gates now holds 349,524 of them under the 2^20-line limit, not 80,659 (`(2^20 - 2) // 3` and `// 13`, as `test_limits` asserts). A `ccx` on three 7-digit ids was already the longest line the size bound allows for (168 bytes, the Cost paragraph of the module docstring), so the bound (about 231 MB) does not change; `test_worst_case_size` still passes.
- `test_readback_all_opcodes` now counts 199 calls (219 on `main` eee4a956).
- **`bench/qir_perf.py`.** Measured on fe8513c with Mojo 1.2.0 (2026-12-22), not re-run on eee4a956: its input files are byte for byte the same as before the change (only the keys of `LOWERED_CALLS` choose the gates, checked by comparing the files). The lowered mix writes 47,190 QIR calls at 10^4 gates (was 61,500) and 471,133 at 10^5 (was 614,603), so the script prints 4.72 and 4.71 QIR calls per gate instead of 6.15. Lowered-mix figures measured before this change, such as the peak RSS of the lowered rows in the CHANGELOG entry of the `bench/qir_perf.py` RSS fix and any posted on #112 or #113, are not comparable with runs after it. The native mix does not change. The script's timings are not quoted here.

## How it was checked

**On this commit, 3bc2e9c7 on eee4a956, with Mojo 1.3.0 (421b1046) / MAX 26.8.0, Linux x86-64, 2026-12-29:**

- `.venv/bin/mojo run -I . <file>`, all OK:
  - `tests/test_qir_export.mojo`: `test_qir_export OK`, printing `ccz as h ccx h, 6 operand orders x 8 basis states: worst entry difference 2.220446049250313e-16` and `read-back of every opcode: 199 calls`. On `main` eee4a956 the same file of `main` prints `219 calls`.
  - `tests/test_mcp.mojo`, `tests/test_cli_frontdoor.mojo`, `tests/test_qasm2_export.mojo`, `tests/test_ir.mojo`: OK.
  - `examples/foundations/qir_export.mojo`: `ALL CHECKS PASSED (6)`.
- `git diff --check`: clean. `make check-docs`: PASS (1451 links in 137 files, 0 broken). `make check-layering`: OK.
- The exporter's gate set is built from the `qis` table (#209, now in `main`); it has `ccx` and `h`, so the new branch is taken.

**On fe8513c + this commit (ca470d8e), with Mojo 1.2.0, Python 3.12, Linux x86-64, 4 CPUs, 2026-12-22.** Not re-run on eee4a956:

- `make cli` and `make py`, then `PYTHONPATH=python <venv>/bin/python -m pytest -q python/tests/test_qir.py`: 19 passed, none skipped (the venv has numpy, pytest and pyqir 0.12.9, so the pyqir parse of the `_mixed` case, which has a `ccz`, runs, and `test_same_text_as_the_cli` compares the Python text with the CLI's). All of `python/tests`: 160 passed.
- `bench/crosscheck/qir.py --qumo build/qumo`: `qir cross-check OK` (above).
- `python3 bench/qir_perf.py --qumo build/qumo --sizes 100000 --lowered-sizes 10000 100000 --reps 3`: exit 0; the equal-work lines read `(100000, 16, 16, True)` for the native mix and `(47190, 16, 16, True)` and `(471133, 16, 16, True)` for the lowered mix, `as expected`.
- CI's lint step, `uvx ruff@0.17.6 check --select E9,F63,F7,F82 python plugins/hardware agents/qumo_agents agents/tests examples bench`: `All checks passed!`
- **`make test`** (every `tests/test_*.mojo` except the GPU files, plus `check-neutrality`, `check-layering` and `test-rl`): exit 0 in 75 min. 97 of 97 `tests/` files PASS; `check-neutrality`, `check-layering` and `check-independence` OK; 20 of 20 RL test files PASS; no FAIL.
- **`make examples`** (fast tier, `-j 2`, after `make cli` and `make py`): 147 PASS, 3 SKIP, 1 FAIL, 1 TIMEOUT. The FAIL is `examples/heterogeneous/web_mcp/web_mcp_demo.py`: all 19 of its CHECK lines pass, then it stops with `QM-E951: qiskit-ibm-runtime is not installed`, because that SDK is not in the example Python. It fails the same way on fe8513c (19/19 CHECK lines, same QM-E951). The TIMEOUT is `examples/control_flow/repeat_until_success.mojo`, over the runner's 120 s limit while another build shared the 4 CPUs. Run alone afterwards (`examples/run_examples.py --only ...`), it passes in 24 s. It does not use the QIR exporter. The SKIPs need pymatching (2) or torch (1). `examples/foundations/qir_export.mojo`, the only example that exports QIR, passes (6/6).

**Merges** (`git merge-tree --write-tree`, 2026-12-29): no conflict with the open #236 and #242, nor with the sibling branches `fix/python-lone-surrogate` (6a2f181a), `fix/non-finite-angles` (b6cbf020) and `fix/python-hint-62-clbits` (3af88f10). Each pair of the four branches merges cleanly. The CHANGELOG bullet is the last under "Unreleased" / "Changed".

## Not run

- On eee4a956 with Mojo 1.3.0: `make test`, `make examples`, `make cli`, `make py`, the Python tests, `bench/crosscheck/qir.py`, `bench/qir_perf.py` and the probe. They ran on fe8513c with Mojo 1.2.0 (above). The pull-request CI runs the Mojo test shards and the Python tests.
- The GPU tests (`make test` leaves them out; no GPU here).
- Any Azure Quantum target or hardware. The exporter was never tried on one.

## Out of scope

- A `ccz` rule in `expand_rule`, which would change basis translation (above).
- Cancelling adjacent gates in the exporter. A user `h(c)` followed by `ccz(a, b, c)` now writes `h h` on `c`. That is exact, just not minimal; the exporter never optimizes, and the old 13-call form could leave such pairs too. Run the compiler first for a shorter module.
- The lowering of any other gate (`ch`, `crx`, `cp`, ...): their call counts do not change.
- New timings or before-and-after benchmarks, and the older CHANGELOG entries, which describe what was measured at the time.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_011izveTVTu4nfUTysjcrD7M
