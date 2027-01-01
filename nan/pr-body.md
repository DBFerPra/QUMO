<!-- claude-projects-attribution: {"github_login":"DBFerPra"} -->
_Requested by **Diego** · [project thread](https://claude.ai/code/project/chan_01DgF35A4wg5SqzJagS5cJzq?thread=cmsg_01DgF35A4wg5SqzJagS5cJzqGtdNUSxtZAnEyK5QU6xHHE)_

A NaN or infinite gate angle was accepted and simulated. `qumo.sample` of `rx(float("nan"), 0)` returned `{'1': 16}`, `statevector` returned NaN amplitudes, `transpile` dropped the rotation, and the gradient and VQE functions returned NaN. A Kraus matrix with a NaN entry passed the trace check, because every comparison with NaN is false. With this PR:

- the Python builder raises QM-E482 at the call that makes such an angle (a gate angle, a `Parameter`, the time of `qumo.trotter`);
- the circuit simulators that take rotations, the estimator primitive and the gradient and VQE functions raise QM-E482 on entry for an angle that is not finite once the parameters are bound;
- a Program that the interpreter runs (one with run-time control flow, or any Program with `method` `tableau`, `stabilizer`, `branching` or `gpu`) raises it at the gate that reads such an angle from an `input`, as it already did for an angle that reads a classical variable;
- the gradient and VQE functions also raise it for a parameter value that is NaN or infinite, as `sample` and `evolve` already did;
- a NaN or infinite Kraus entry is QM-E414.

`docs/reference/control-flow.md` already promises "Input values: a NaN or an infinity is QM-E482 on entry, on every surface", and `mps_evolve` already checked angles. This PR moves that check into the IR and calls it from the other entry points.

One commit, 044db5c3, on `main` a8b329a2 (version 0.8.5, Mojo 1.3.0 / MAX 26.8.0), 24 files (+653 / -37): 16 code files (14 Mojo, 2 Python), 4 docs files (`CHANGELOG.md`, `docs/reference/simulation.md`, `docs/guides/python.md`, `docs/guides/extending.md`), two new Mojo test files and two Python test files. No new error code: QM-E482 already covers "an input value is not finite" and QM-E414 "invalid or unsupported Kraus channel", so `docs/reference/errors.md` does not change.

## Reproduction

`main` eee4a956 against this commit, each built with `make py` and `make cli` on Mojo 1.3.0, Python 3.12.3, Linux x86-64, run on 2026-12-29, one interpreter per case. `nan` is `float("nan")`; `T = trotter([('X', nan)], 1.0)` is a one-term Hamiltonian with a NaN coefficient, and `A = Circuit(1).ry("t", 0).compose(T)`.

| Call | `main` | This PR |
|---|---|---|
| `qumo.sample(Circuit(1).rx(nan, 0).measure_all(), shots=16)`, also with `inf` | `{'1': 16}` | QM-E482 `rx(): the angle is nan, not a finite number` (`inf`) |
| `qumo.statevector(Circuit(1).rx(nan, 0))` / `qumo.expectation(..., "Z0")` | `[nan+nanj, nan+nanj]` / `nan` | QM-E482 at `rx()` |
| `qumo.transpile(Circuit(1).rx(nan, 0).measure_all(), basis=["rz", "sx", "cx"])` | `gphase(nan);` and the measurement; the rotation is gone | QM-E482 at `rx()` |
| `Circuit(1).rx(nan, 0).draw()` | `RX(9223372036854775.808)` | QM-E482 at `rx()` |
| `Circuit(1).rx(nan, 0).to_stim()` | QM-E701 `rotation angle nan is too large to tell from a multiple of pi/2` | QM-E482 at `rx()` |
| `Circuit(1).u(nan, 0, 0, 0)` | `U(nan, 0, 0) q[0];` | QM-E482 `u(): the angle is nan, ...` |
| `Circuit(1).rx(Parameter("t") * 1e200 * 1e200, 0)` | `rx(inf*t_1)` | QM-E482 `a Parameter needs a finite coefficient and offset, got coeff inf and offset 0.0` |
| `Circuit(1).rx(Parameter("t") * nan, 0)` | `rx(nan*t_1 - nan)` | QM-E482 (`coeff nan and offset nan`) |
| `qumo.sample(Circuit(1).rx(Parameter("t") * 1e300, 0).measure_all(), shots=16, params={"t": 1e300})` | `{'1': 16}`; `{'0': 8, '1': 8}` with `method="branching"` | QM-E482 `gate 'rx' (instruction #0) has angle inf.` |
| `qumo.probabilities(Circuit(1).kraus1("k", [[[nan, 0], [0, 1]]], 0))`, also with the entry `complex(1, nan)` | `[nan, 0.0]` | QM-E414 `Kraus operator 0 of 'k' has a NaN or infinite entry in row 0, column 0.` |
| `qumo.sample(qumo.trotter("X0", nan).measure_all(), shots=16)` | `{'1': 16}` | QM-E482 `trotter(): the time is nan, not a finite number` |
| `qumo.sample(T.measure_all(), shots=16)` | `{'1': 16}`; `{'0': 8, '1': 8}` with `method="branching"` | QM-E482 `gate 'rz' (instruction #1) has angle nan.` |
| `qumo.expectation(T, "Z0", device="gpu")` (no GPU here) | `nan` | the same QM-E482 |
| `qumo.value_and_gradient(Circuit(1).rx("t", 0), "Z0", {"t": nan})`, and `batch_value_and_gradient` with `[[nan]]` | `(nan, array([nan]))` | QM-E482 `input value 0 is nan.` |
| `qumo.value_and_gradient(A, "Z0", {"t": 0.1})` | `(nan, array([nan]))` | QM-E482 `gate 'rz' (instruction #2) has angle nan.` |
| `qumo.vqe(Circuit(1).ry("t", 0), "Z0", x0=[nan], maxiter=3)["energy"]` | `nan` | QM-E482 `input value 0 is nan.` |
| `qumo.vqe(A, "Z0", maxiter=3)["energy"]` (the default start point) | `nan` | QM-E482 `gate 'rz' (instruction #2) has angle nan.` |
| `qumo.qaoa_maxcut([(0, 1, nan)], p=1, maxiter=3)["expected_cut"]` | `-1e+300` | QM-E482 `gate 'rzz' (instruction #2) has angle nan.`, when the optimised circuit is sampled |
| `qumo.native.sample_program(qumo.native.load_program(P), 16, 1, params=[1e300])`, `P` below | `{'counts': {'0': 16}, ...}` | QM-E482 `float value is NaN, infinite or out of range for its target in shot 0 (line 6).` |
| `build/qumo run P.qasm --shots 16 --params '[1e300]'` | `0  16  1.0000` | `error[QM-E482]: float value is NaN, infinite or out of range for its target in shot 0`, `--> line 6` |

`P` is a Program with run-time control flow:

```
OPENQASM 3.0;
input float t;
qubit[1] q;
bit[1] c;
int i = 0;
while (i < 1) { rx(t*1e300) q[0]; i += 1; }
c[0] = measure q[0];
```

Each QM-E482 and QM-E414 above comes with a hint (`Hint: pass a finite number.`, `Hint: gate angles must be finite numbers; a NaN would run on as a NaN state.`, `Hint: every matrix entry must be a finite number.`).

The same on both: `Circuit(1).rx("t", 0).bind({"t": nan})` is QM-E482 `input value 0 is nan.`; `Circuit(1).rx(Parameter("t") * 1e300, 0).bind({"t": 1e300}).to_qasm()` writes `rx(inf) q[0];` (see "Out of scope"); `qumo.sample(Circuit(1).rx(1e300, 0).measure_all(), shots=16, seed=1)` gives `{'0': 2, '1': 14}`; `qumo.vqe(qumo.h2_ansatz(), qumo.h2_sto3g())["energy"]` gives `-1.13731`; `P` with `params=[1e-300]` gives `{'0': 11, '1': 5}` (seed 1).

In Mojo, on `main` eee4a956, the new `tests/test_non_finite.mojo` stops at its first case: `case 0, entry point 0: expected QM-E482, got: ran`. On `main` bacc7be (Mojo 1.2.0, 2026-12-23), 16 of its 17 entry points ran `h(0); rx(nan, 1)` and returned (`mps_evolve` already refused it), `propagate_pauli` returned the expectation `nan`, and on the host emulator `evolve_gpu` ran it and `sample_gpu` gave a misleading `QM-E473: cannot sample a state with zero norm`.

## What changed

- **`Circuit.check_finite_angles(params)`** (`qumo/ir/circuit.mojo`). This is `mps_evolve`'s check, moved into the IR with the same messages: QM-E482 `gate 'rx' (instruction #0) has angle inf.` for an angle that is not finite once `params` are bound (a product `coeff * value` past the largest double included, and all three angles of `U`), and QM-E482 `the circuit's global phase is nan.` A non-empty `params` of the wrong length is QM-E101, with the simulators' text, so the method never reads past `params`. An empty `params` checks only the constant angles; the callers that pass one either have no parameters or report the symbolic ones themselves (branching as unbound, QM-E413; the estimator without parameter sets as QM-E102).
- **The callers**, one line each, after the entry point's own count check:
  - `evolve`, `sample` and `sample_split` (`qumo/sim/runner.mojo`), `density_evolve`, `sample_ptsbe` (`_static_checks`), `mps_evolve` (its inline loop removed), `propagate_pauli`, and `GpuStateVector.evolve` (`qumo/gpu/statevector_gpu.mojo`), which covers `evolve_gpu`, `sample_gpu`, `gpu_value_and_gradient` and the GPU branch of the expectation dispatch;
  - `sample_branching`, with an empty `params`;
  - `run_estimator` (`qumo/exec/primitives.mojo`), per parameter set, because its exact path runs `evolve_into` directly, and with an empty `params` when the PUB has no sets and no parameters.

  `expectation` runs `evolve`. `sample_auto` and the `device=` dispatch end in `sample` or the GPU state vector, unless they pick the stabilizer or Pauli-frame sampler for a Clifford circuit; those refuse a NaN angle as not Clifford (QM-E701) and do not use the global phase.
- **`check_finite_inputs(circuit, params)`** (`qumo/algorithms/gradients.mojo`): `check_finite_values(params)`, then `check_finite_angles(params)` when the count is right (a wrong count is left to `ExpectationEngine._check`, QM-E804, as on `main`). It runs once per call in `expectation_value`, `gradient`, `value_and_gradient`, per parameter set in `batch_expectation` and `batch_value_and_gradient`, and in `value_and_gradient_on` (`gradients_device.mojo`) on the CPU path; its GPU route gets `check_finite_values(params)`, and the angles are checked in `GpuStateVector.evolve`. In `vqe`, `vqe_with` and the CVaR branch of `vqe` (`variational.mojo`) it checks the start point that the optimiser gets: `x0` if given, otherwise the seeded default, so the usual `qumo.vqe(ansatz, h)` checks the ansatz's constant angles too. It is not in `ExpectationEngine._check`, which runs on every optimiser step: a NaN step from a line search would then raise instead of being left to the optimiser.
- **Programs with run-time control flow** (`qumo/ir/program.mojo`, `cfg_of`). The interpreter runs such a Program block by block, and `_check_angles` (`qumo/sim/program_runner.mojo`) checks, before each block, the gates that `cfg_of` lists in `slot_ops`. That list held only the gates whose angle reads a classical variable, so an `input` angle that overflows once bound ran (`P` above). It now lists every gate with a symbolic angle, and the `mirrored` list it used is removed. The check stays at the gate: a gate in a run-time branch that a shot does not take is not checked, and the error names the shot and the source line. With `method` `auto` or `statevector`, a Program without run-time regions is flattened and goes through `sample()`, as before; with `tableau`, `stabilizer`, `branching` or `gpu`, `sample_program` runs every Program in the interpreter, so the wider check reaches those Programs too (see "Behaviour changes").
- **Kraus channels** (`qumo/ir/kraus.mojo`): `validate` refuses a NaN or infinite entry, real or imaginary part, with QM-E414 and its row and column, before the trace check. The range checks of `amplitude_damping`, `phase_damping` and `thermal_relaxation` are negated (`not (gamma >= 0.0 and gamma <= 1.0)`), so a NaN parameter is refused too.
- **Python** (`python/qumo/circuit.py`, `python/qumo/algorithms.py`):
  - The float fast path of the rotation methods takes a float only when `theta - theta == 0.0`, which is false for NaN and the infinities. Those go to `_angle`, which raises QM-E482 for any `Real` that is not finite, numpy scalars included.
  - `Parameter.__init__` refuses a coefficient or offset that is not finite. Every arithmetic operator builds its result there, so `Parameter("t") * nan`, `Parameter("t") + inf` and `Parameter("t") * 1e200 * 1e200` raise at the expression.
  - `u()` takes back the parameter names that its earlier angles declared when a later angle is refused, for any exception (QM-E482, a `TypeError`, or the `OverflowError` of `10**400`). The circuit is as it was before the call, as `docs/guides/python.md` promises for builder mistakes.
  - `qumo.trotter` refuses a time that is not finite with QM-E482.
- **Docs.** `docs/reference/simulation.md` gets a paragraph with the rule, the list of entry points, what does not check (the building blocks and `validate()`), what the QIR exporter, `to_qasm`, `bind()`, `draw` and `transpile` do with such an angle, and that a Program with run-time control flow checks it at the gate. `docs/guides/python.md` ("Errors") names `rx(float("nan"), 0)` and the `Parameter` case among the builder mistakes. `docs/guides/extending.md` says a NaN or infinite Kraus entry is QM-E414. `CHANGELOG.md` gets one entry under "Unreleased" / "Fixed".

### Why not `Circuit.validate()`

Every entry point already runs `validate()`, so one check there would cover all of them. It would also break three things: the QIR exporter reports such an angle with QM-E591 and its own message (`python/tests/test_qir.py`), and `to_qasm2` with QM-E552; a Program with run-time control flow reports it at the gate that reads it, with the source line, which `validate()` cannot; and `validate()` has no `params`, so it cannot see an angle that overflows only once bound.

## Behaviour changes

- **Was a result, now QM-E482.** Every case of the table. Through `qumo.*` it is a `qumo.QumoError` with `e.code == "QM-E482"`. Through `qumo.native.*` it is a bare `Exception`, and in Mojo an `Error`, with the same text.
- **Was accepted, now QM-E414.** A Kraus matrix with a NaN or infinite entry, and a NaN damping parameter. An infinite entry was refused before as "not trace preserving"; it now gets the entry's row and column.
- **Was counts, now QM-E482 at the gate.** A Program with run-time control flow whose gate reads an `input` that makes its angle overflow (`P` above), through `qumo.native.sample_program` and `qumo run`.
- **Programs without run-time regions, with `method` `tableau`, `stabilizer`, `branching` or `gpu`.** These methods run the interpreter. For `E` = `input float t; qubit[1] q; bit[1] c; h q[0]; rx(t*1e300) q[0]; c[0] = measure q[0];` and `qumo.native.sample_program(qumo.native.load_program(E), 16, 7, params=[1e300], method=m)` (run on eee4a956 and this commit, 2026-12-29):
  - on `main`, `branching` gives `{'1': 7, '0': 9}`, `gpu` (the CPU interpreter here) `{'0': 16}`, and `tableau` and `stabilizer` QM-E701 `rotation angle inf is too large to tell from a multiple of pi/2`;
  - with this PR all four give QM-E482 `float value is NaN, infinite or out of range for its target in shot 0 (line 0).`, and `auto` and `statevector`, which give `{'1': 16}` on `main`, give `gate 'rx' (instruction #1) has angle inf.` through `sample()`.

  Such a Program is one block, so a gate under an `if` that no shot takes is refused too: `c[0] = measure q[0]; if (c[0]) { rx(t*1e300) q[0]; } c[0] = measure q[0];` with `1e300` gives `{'0': 16}` on all six methods on `main`, and QM-E482 on all six with this PR. With a finite value (`0.5`), each of the six methods gives what it gives on `main`, for both Programs.

  The `(line 0)` is new: such a Program is built by `Program.from_circuit`, whose one block has line 0 (`Stmt.line` is "0 when built by API"), and on `main` this check never fired for it, because none of its gates reads a classical variable. The CLI does not show it: `qumo run` has no method option, and `qumo run E.qasm --params '[1e300]'`, with or without `--device gpu`, gives `error[QM-E482]: gate 'rx' (instruction #1) has angle inf`.
- **Was a deferred error, now raised by the call.** In Python, a NaN angle is refused where it is written, not by the simulator. `to_stim` and `to_qir` of such a circuit now raise QM-E482 at `rx()` instead of QM-E701 and QM-E591.
- **The gradient and VQE functions refuse a NaN or infinite value.** A caller that passed NaN on purpose and filtered NaN results gets QM-E482. That is the documented contract above. An optimiser's own steps are not checked, so a run that starts finite is not stopped.
- **Unchanged.** Finite angles, however large (`rx(1e300)` samples as before). `bind()`, `to_qasm` (which writes `inf` on purpose), the QIR exporter, `transpile` and `draw` of a circuit that gets a non-finite angle after the builder, through `bind()` or from Mojo. `Circuit.validate()`. The stabilizer and Pauli-frame simulators on a circuit, which already refuse a NaN angle as not Clifford (QM-E701).

## Cost

The check reads each instruction's angles once per call; the gradient and VQE functions check once per call (per parameter set in the batches), not per optimiser step. In a Program with run-time control flow, a gate that reads an `input` now gets the per-angle check that a gate reading a variable already had, each time it runs.

Every number below was measured on 2026-12-23 with Mojo 1.2.0, on `main` bacc7be against 47a3b3e, the first version of this commit, and was not re-run on eee4a956 or with Mojo 1.3.0. The later review changes do not touch these paths, and the rebase did not change the lines the commit adds or removes. Intel Xeon @ 2.10GHz with 4 vCPUs, Ubuntu 24.04.5, best-of timings run alternately, three rounds each.

| What (`mojo build`) | `main` | This PR |
|---|---|---|
| `check_finite_angles`, 460 rotations on 10 qubits, best of 200 | (new) | 1.95 ns per instruction; `validate()` 5.8 ns |
| `check_finite_angles`, 10^6 instructions, best of 9 | (new) | 12.2 to 12.6 ns per instruction; `validate()` 22.6 to 23.6 ns |
| `evolve`, 2 / 4 qubits, 419 / 447 instructions, best of 2000 | 21.2 / 24.9 µs | 22.2 / 26.0 µs |
| `evolve`, 10 / 16 qubits, 466 / 474 instructions | 75.8 / 5985 µs | 74.7 / 5843 µs |
| `sample`, 1024 shots, 2 / 10 qubits | 49.2 / 181.7 µs | 47.7 / 165.8 µs |

So the check costs about 1 µs on a circuit of about 450 instructions (layers of `ry` and `rz` with a line of CNOTs), a third to a half of `validate()`, which every entry point already runs. That shows on a 2- or 4-qubit `evolve` (+4 to 5%) and is lost in the noise from 10 qubits up.

- **Programs.** An independent reviewer timed a 2-qubit `while` loop of 2000 iterations of `rx(t)`, `ry(t*0.5)`, `rz(t+0.1)` and `cx`, 200 shots: 87.7 to 93.0 ms before and 91.4 to 105.0 ms after (0 to 15% slower, within a large noise); on 12 qubits, 200 iterations and 50 shots, no difference. I did not time it myself.
- **The Python builder** pays a subtraction on the float fast path and, in `u()`, a `try` and a list length. `c.rz(0.25, i)` in a loop took 528 to 544 ns per gate on `main` and 555 to 570 ns with this PR, about 25 ns (5%) more; `cx`, `rx(np.float64(0.25), i)` and `u` overlapped within the noise of a shared machine.

## How it was checked

On this commit, 044db5c3 on a8b329a2, with Mojo 1.3.0 (421b1046) / MAX 26.8.0, Linux x86-64 and Python 3.12.3, on 2027-01-01:

- **`make py`, `make cli`:** OK.
- **The Python suite**, `PYTHONPATH=python $PY -m pytest -q python/tests`: 179 passed.
- **Mojo tests**, 19 files, all OK: the 17 listed below, plus `test_defect_regressions` and `test_qasm2_export`, which #258 changed next to this PR's code.
- **`make check-layering`:** OK. **`make check-docs`:** PASS (1467 links in 138 files, 0 broken). **CI's ruff step:** `All checks passed!`. **`git diff --check`:** clean.
- **The bug is still on `main`:** with a8b329a2's simulator, `rx(float("nan"), 0)` followed by `measure_all()` still samples `{'1': 16}`.

Before the rebase, on b6cbf020 on eee4a956, with the same toolchain, on 2026-12-29:

- **`make py`, `make cli`:** OK.
- **The Python suite**, `PYTHONPATH=python $PY -m pytest -q python/tests`, with `build/qumo` present: 179 passed, none skipped.
- **Mojo tests**, `.venv/bin/mojo run -I . tests/<file>.mojo`, 17 files, all OK: `test_non_finite`, `test_gpu_non_finite` (host emulator), `test_program`, `test_program_qasm`, `test_branching`, `test_mps`, `test_pauli_prop`, `test_algorithms`, `test_exec`, `test_noise_sim`, `test_ir`, `test_mcp` (it scans the sources for QM codes), `test_qir_export`, `test_sim`, `test_gpu_frame`, `test_error_hints` and `test_cli_frontdoor`.
- **The new tests fail on `main`.** On `main` eee4a956, with its own build and this commit's test files copied in, `tests/test_non_finite.mojo` stops at `case 0, entry point 0: expected QM-E482, got: ran`, and the 18 new cases of `python/tests/test_circuit.py` fail.
- **`tests/check_neutrality.sh`**, **`make check-layering`:** OK. **`make check-docs`:** PASS (1451 links in 137 files, 0 broken). **CI's ruff step** (`uvx ruff@0.17.6 check --select E9,F63,F7,F82 python plugins/hardware agents/qumo_agents agents/tests examples bench`): `All checks passed!`. **`git diff --check`:** clean.

The new tests:

- **`tests/test_non_finite.mojo`:** 7 circuits (`h(0)` and a declared parameter `t`, then `rx(nan)`, `u(0.1, inf, 0.2)`, `rzz(-inf)`, `crx(nan)`, a NaN global phase, `ry(t * 1e300)` or `rz(t + nan)`, run with `params = [1e300]`) on 17 entry points: `evolve`, `expectation`, `density_evolve`, `mps_evolve`, `sample`, `sample_split`, `sample_auto`, `sample_ptsbe`, `sample_branching`, `run_estimator`, `expectation_value`, `value_and_gradient_on("cpu")`, `batch_value_and_gradient`, `vqe` with `x0`, `vqe` and its CVaR branch with the default start, and `propagate_pauli`. Each refusal is QM-E482 with a hint, except branching on the two symbolic circuits (QM-E413, unbound) and `vqe` with the default start on `ry(t * 1e300)`, whose angle at the seeded start is finite. It also covers a noisy circuit, finite cases that must still run, a NaN read back from circuit JSON, NaN values on the gradient and VQE entry points (a wrong count stays QM-E804), the Kraus cases, the five call sites that the 17 entry points do not reach (`gradient`, `value_and_gradient`, `batch_expectation`, `vqe_with`, `run_estimator` without parameter sets), and `P` at `1e300` (QM-E482 naming line 6) and `1e-300` (runs).
- **`tests/test_gpu_non_finite.mojo`:** 3 circuits on `evolve_gpu` (fp64 and fp32), `sample_gpu`, `gpu_value_and_gradient` and the emulated expectation, with `emulate=True` on the host, and a finite circuit that still runs.
- **`python/tests/test_circuit.py`:** 7 new tests, 19 cases: NaN, `inf`, `-inf` and `np.float64("nan")` in the builder (the circuit unchanged, no name left by a refused `u()`), eight `Parameter` cases, an angle that overflows once bound on each Python entry point, NaN values, `qumo.trotter`, Kraus, and finite cases that must still run.
- **`python/tests/test_qir.py`:** the QM-E591 case for a non-finite angle (`nan-angle`, now `inf-angle`) is made through `bind()`, because the builder refuses `rx(nan)`.

Run on the earlier commits only, with Mojo 1.2.0 on 2026-12-23, and not re-run on eee4a956:

- The first version was 47a3b3e. An independent review found the Program gap and five call sites without a test, and 0abfe0f (on bacc7be) added the fixes and their tests. On 0abfe0f, each of those six checks was removed in turn on a scratch copy, and `tests/test_non_finite.mojo` failed each time.
- On `main` bacc7be, `tests/test_gpu_non_finite.mojo` stopped at the same place as `tests/test_non_finite.mojo`.
- 61 Mojo test files passed on 47a3b3e: 58 of the 98 that `make test` ran then (among them every file that imports a changed simulator, estimator, gradient, VQE or Kraus module directly) and 3 of the 4 GPU files on the host emulator. 36 files passed again on 0abfe0f.

## Not run, and why

- **macOS.** Everything here ran on Linux x86-64. CI's `checks` job runs `make test-python` on macos-15 as well as ubuntu-latest, so the Python tests get their first macOS run there. The pull-request Mojo tests run on ubuntu-latest only, so `tests/test_non_finite.mojo` does not run on macOS in CI. The code uses `isfinite` and comparisons in Mojo and `math.isfinite` in Python.
- **`tests/test_gpu_non_finite.mojo` in CI.** `make test` leaves out `tests/test_gpu*.mojo` (`Makefile:11`), and CI does not run `make test-gpu-fallback` (the header of `.github/workflows/ci.yml` lists it among the checks to run locally), so no CI job runs this file. It was run here by hand on the host emulator. No real GPU was available; on a device the same host-side line runs before any kernel.
- **The rest of `make test` on a8b329a2.** 17 of its 101 files (100 on `main` and the new one) were run here, plus 2 of the 4 GPU files. The pull-request CI runs all the Mojo shards, on ubuntu-latest.
- **`make test-py` and `make examples`.** `make test-py` needs `make py-hw` and the vendor SDKs, which are not set up here. No file under `examples/`, `cli/` or `plugins/` changes.
- **The timings** of "Cost", on eee4a956 or a8b329a2.

## Rebase and merges

- **Rebased onto `main` a8b329a2** (2027-01-01, version 0.8.5), which adds #242, #249 to #255 and #258. One conflict, in `qumo/ir/circuit.mojo`: #258 adds `_check_tables` where this PR adds `check_finite_angles`, and both are kept unchanged. The CHANGELOG bullet stays where it was, after the IonQ bullet in the older "Fixed" list under "Unreleased".
- **Merges**, checked with `git merge-tree --write-tree` on 2027-01-01: each pair of this branch and the sibling branches `fix/python-lone-surrogate` (6a2f181a), `fix/python-hint-62-clbits` (3af88f10), `feat/qir-ccz-three-calls` (3bc2e9c7) and `fix/stim-repeat-precount` (e914fda9) merges cleanly, and all five merge into a8b329a2 one after another without a conflict.
- **Rebased onto `main` eee4a956** (2026-12-28, version 0.8.0), which has #197 (Mojo 1.3.0), #198, #206 to #211 and the docs move of #225, without conflicts. The docs changes now go to `docs/reference/simulation.md`, `docs/guides/python.md` and `docs/guides/extending.md`. The CHANGELOG bullet is the sixth under "Unreleased" / "Fixed", after the IonQ bullet, away from the first place, where the open #242 adds a bullet.
- **Earlier merges**, checked with `git merge-tree --write-tree` on 2026-12-29: no conflict with the open #236 and #242, nor with the sibling branches `fix/python-lone-surrogate` (6a2f181a), `fix/python-hint-62-clbits` (3af88f10) and `feat/qir-ccz-three-calls` (3bc2e9c7). Each pair of the four branches merges cleanly. The `u()` rollback here and the lone-surrogate branch's name checks in `_declare` work together: on the merge of the two branches, a lone surrogate, a NUL or a NaN in a later angle of `u()` leaves no name declared (Python side, checked on 2026-12-29).

## Out of scope (follow-ups)

- **`bind()`, the exporters, `transpile` and `draw`** for a circuit that gets a non-finite angle after the Python builder: `Circuit(1).rx(Parameter("t") * 1e300, 0).bind({"t": 1e300})` gives `rx(inf)`. Every circuit simulator that takes rotations refuses the bound circuit (but see `transpile` below). The exporters have their own codes (QIR QM-E591, OpenQASM 2 QM-E552), `to_qasm` writes `inf` on purpose, and a check in `validate()` or in `Circuit.add` would break those (see above).
- **`draw` prints NaN as `9223372036854775.808`**, an integer conversion of NaN. A separate bug.
- **`transpile` and a Clifford remainder.** `transpile` drops a rotation whose angle is not finite and keeps `gphase(nan)`. When what is left is Clifford, `sample` picks the stabilizer, which does not use the global phase, and returns counts: a 40-qubit GHZ circuit with `rx(Parameter("t") * 1e300, 5)`, measured, bound to `1e300` and transpiled to `basis=["rz", "sx", "x", "cx"]`, samples on `stabilizer:tableau` with this commit, as it did on `main` bacc7be. A follow-up could refuse such an angle on entry to `transpile`; it has five entry points in `python/qumo_py.mojo` (`py_transpile`, `py_transpile_calibrated`, `py_transpile_ai`, `py_transpile_ai_report`, `py_transpile_program`).
- **The building blocks and the Mojo-only algorithms that call them with their own inputs:** `evolve_into`, `build_plan`, `ExpectationEngine`'s per-step methods, the quantum-kernel embeddings (`embedding_states`, `kernel_matrix`, `kernel_value_and_grad`) and `mpf`. `docs/reference/simulation.md` already says that `evolve_into` and `build_plan` skip the pure-state entry check, and now lists the building blocks among what does not check angles. None of them is in `python/qumo_py.mojo` or the CLI, and they return NaN rather than counts.
- **QAOA's internal objective.** `qumo.qaoa_maxcut` optimises on it unchecked. A NaN edge weight is refused only when the optimised circuit is sampled (the table above).
- **The GPU gradient function itself.** `gpu_value_and_gradient` checks the angles in `GpuStateVector.evolve` but not the values: on bacc7be (host emulator), a NaN value of a parameter that no gate reads gave a result (`0.8775825618903726` for `ry(0.5)` and `Z0`). `value_and_gradient_on` checks the values before its GPU route. The check was left out of `gpu_value_and_gradient` while #197, which changed that function, was open; it can be a follow-up now.
- **Raw native builders and NaN Hamiltonian coefficients:** `qumo.native.hamiltonian_circuit(["X"], [nan], 1.0)` still builds `rz(nan)`, and so does `qumo.trotter` with a NaN coefficient. Every circuit simulator refuses the circuit.
- **NaN coefficients of an observable.** They are not angles: `qumo.vqe(Circuit(1).ry("t", 0), [("Z", nan)], maxiter=3)["energy"]` and `qumo.ground_energy([("Z", nan)])` give `nan` on `main` and with this PR.
- **Noise probabilities through the Mojo API and `extend_packed`'s raw buffers:** different inputs.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_011izveTVTu4nfUTysjcrD7M
