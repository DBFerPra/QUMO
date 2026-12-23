<!-- claude-projects-attribution: {"github_login":"DBFerPra"} -->
_Requested by **Diego** · [project thread](https://claude.ai/code/project/chan_01DgF35A4wg5SqzJagS5cJzq?thread=cmsg_01DgF35A4wg5SqzJagS5cJzqGtdNUSxtZAnEyK5QU6xHHE)_

A NaN or infinite gate angle was accepted and simulated. `qumo.sample` of `rx(float("nan"), 0)` returned `{'1': 16}`, `statevector` returned NaN amplitudes, `transpile` dropped the rotation, and the gradient and VQE functions returned NaN. A Kraus matrix with a NaN entry passed the trace check, because every comparison with NaN is false. With this PR:

- the Python builder raises QM-E482 at the call that makes such an angle (a gate angle, a `Parameter`, the time of `qumo.trotter`);
- the circuit simulators that take rotations, the estimator primitive and the gradient and VQE functions raise QM-E482 on entry for an angle that is not finite once the parameters are bound;
- a Program that the interpreter runs (one with run-time control flow, or any Program with `method` `tableau`, `stabilizer`, `branching` or `gpu`) raises it at the gate that reads such an angle from an `input`, as it already did for an angle that reads a classical variable;
- the gradient and VQE functions also raise it for a parameter value that is NaN or infinite, as `sample` and `evolve` already did;
- a NaN or infinite Kraus entry is QM-E414.

`docs/CONTROL_FLOW.md` already promises "Input values: a NaN or an infinity is QM-E482 on entry, on every surface", and `mps_evolve` already checked angles. This PR moves that check into the IR and calls it from the other entry points.

One commit, 0abfe0f, on `main` (bacc7be), 24 files (+653 / -37): 16 code files (14 Mojo, 2 Python), 4 docs files (`CHANGELOG.md`, `docs/SIMULATION.md`, `docs/PYTHON.md`, `docs/EXTENDING.md`), two new Mojo test files and two Python test files. No new error code. QM-E482 is "a float reached an integer or a gate angle as NaN, infinite or out of range of the target type, an input value is not finite, ..." and QM-E414 is "invalid or unsupported Kraus channel", so `docs/ERRORS.md` does not change.

## Reproduction

`main` (bacc7be), `build/qumo_py.so` built with Mojo 1.2.0, Python 3.12.3, Linux x86-64. Each case ran in its own interpreter. `nan` is `float("nan")`, and `trotter([('X', nan)], 1.0)` is a one-term Hamiltonian with a NaN coefficient.

| Call | `main` | This PR |
|---|---|---|
| `qumo.sample(Circuit(1).rx(nan, 0).measure_all(), shots=16)` | `{'1': 16}` | QM-E482 `rx(): the angle is nan, not a finite number` |
| The same with `float("inf")` | `{'1': 16}` | QM-E482 (`inf`) |
| `qumo.statevector(Circuit(1).rx(nan, 0))` | `[nan+nanj, nan+nanj]` | QM-E482 at `rx()` |
| `qumo.expectation(Circuit(1).rx(nan, 0), "Z0")` | `nan` | QM-E482 at `rx()` |
| `qumo.transpile(Circuit(1).rx(nan, 0).measure_all(), basis=["rz", "sx", "cx"])` | `gphase(nan);` and the measurement; the rotation is gone | QM-E482 at `rx()` |
| `Circuit(1).rx(nan, 0).draw()` | `RX(9223372036854775.808)` | QM-E482 at `rx()` |
| `Circuit(1).rx(nan, 0).to_stim()` | QM-E701 `rotation angle nan is too large to tell from a multiple of pi/2` | QM-E482 at `rx()` |
| `Circuit(1).u(nan, 0, 0, 0)` | `U(nan, 0, 0) q[0];` | QM-E482 `u(): the angle is nan, ...` |
| `Circuit(1).rx(Parameter("t") * 1e200 * 1e200, 0)` | `rx(inf*t_1)` | QM-E482 `a Parameter needs a finite coefficient and offset, got coeff inf and offset 0.0` |
| `Circuit(1).rx(Parameter("t") * nan, 0)` | `rx(nan*t_1 - nan)` | QM-E482 (`coeff nan and offset nan`) |
| `qumo.sample(Circuit(1).rx(Parameter("t") * 1e300, 0).measure_all(), shots=16, params={"t": 1e300})` | `{'1': 16}` | QM-E482 `gate 'rx' (instruction #0) has angle inf.` |
| The same with `method="branching"` | `{'0': 8, '1': 8}` | the same QM-E482 |
| `qumo.probabilities(Circuit(1).kraus1("k", [[[nan, 0], [0, 1]]], 0))` | `[nan, 0.0]` | QM-E414 `Kraus operator 0 of 'k' has a NaN or infinite entry in row 0, column 0.` |
| `kraus1` with the entry `complex(1, nan)` | accepted | the same QM-E414 |
| `qumo.sample(qumo.trotter("X0", nan).measure_all(), shots=16)` | `{'1': 16}` | QM-E482 `trotter(): the time is nan, not a finite number` |
| `qumo.sample(trotter([('X', nan)], 1.0).measure_all(), shots=16)` | `{'1': 16}` | QM-E482 `gate 'rz' (instruction #1) has angle nan.` |
| The same with `method="branching"` | `{'0': 8, '1': 8}` | the same QM-E482 |
| `qumo.expectation(trotter([('X', nan)], 1.0), "Z0", device="gpu")` (no GPU here) | `nan` | the same QM-E482 |
| `qumo.value_and_gradient(Circuit(1).rx("t", 0), "Z0", {"t": nan})` | `(nan, array([nan]))` | QM-E482 `input value 0 is nan.` |
| `qumo.batch_value_and_gradient(Circuit(1).rx("t", 0), "Z0", [[nan]])` | `(array([nan]), array([[nan]]))` | the same QM-E482 |
| `qumo.value_and_gradient(A, "Z0", {"t": 0.1})`, with `A = Circuit(1).ry("t", 0).compose(trotter([('X', nan)], 1.0))` | `(nan, array([nan]))` | QM-E482 `gate 'rz' (instruction #2) has angle nan.` |
| `qumo.vqe(Circuit(1).ry("t", 0), "Z0", x0=[nan], maxiter=3)["energy"]` | `nan` | QM-E482 `input value 0 is nan.` |
| `qumo.vqe(A, "Z0", maxiter=3)["energy"]` (the default start point) | `nan` | QM-E482 `gate 'rz' (instruction #2) has angle nan.` |
| `qumo.qaoa_maxcut([(0, 1, nan)], p=1, maxiter=3)["expected_cut"]` | `-1e+300` | QM-E482 `gate 'rzz' (instruction #2) has angle nan.`, when the optimised circuit is sampled |
| `qumo.native.sample_program(qumo.native.load_program(P), 16, 1, params=[1e300])`, with `P` below | `{'counts': {'0': 16}, ...}` | QM-E482 `float value is NaN, infinite or out of range for its target in shot 0 (line 6).` |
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

The same on both:
- `Circuit(1).rx("t", 0).bind({"t": nan})`: QM-E482 `input value 0 is nan.`, as before.
- `Circuit(1).rx(Parameter("t") * 1e300, 0).bind({"t": 1e300}).to_qasm()`: `rx(inf) q[0];` (see "Out of scope").
- `qumo.sample(Circuit(1).rx(1e300, 0).measure_all(), shots=16, seed=1)`: `{'0': 2, '1': 14}`.
- `qumo.vqe(qumo.h2_ansatz(), qumo.h2_sto3g())["energy"]`: `-1.13731`.
- `P` with `params=[1e-300]`: `{'0': 11, '1': 5}` (seed 1).

In Mojo, on `main`, 16 of the 17 entry points of the new `tests/test_non_finite.mojo` ran `h(0); rx(nan, 1)` (with a declared parameter that no gate uses) and returned; `mps_evolve` already refused it. `propagate_pauli` of `rx(nan)` on `Z0` returned the expectation `nan`. On the host emulator, `evolve_gpu` ran it too, and `sample_gpu` gave a misleading `QM-E473: cannot sample a state with zero norm`.

## What changed

- **`Circuit.check_finite_angles(params)`** (`qumo/ir/circuit.mojo`). This is `mps_evolve`'s check, moved into the IR with the same messages:
  - QM-E482 `gate 'rx' (instruction #0) has angle inf.` for an angle that is not finite once `params` are bound. That includes a product `coeff * value` past the largest double, and all three angles of `U`.
  - QM-E482 `the circuit's global phase is nan.` for a global phase that is not finite.
  - A non-empty `params` of the wrong length is QM-E101, with the simulators' text, so the method never reads past `params`.
  - An empty `params` checks only the constant angles. The callers that pass one either have no parameters or report the symbolic ones themselves: branching as unbound (QM-E413), the estimator without parameter sets as QM-E102.
- **The callers.** One line each, after the entry point's own count check:
  - `evolve`, `sample` and `sample_split` (`qumo/sim/runner.mojo`), `density_evolve`, `sample_ptsbe` (`_static_checks`), `mps_evolve` (its inline loop removed), `propagate_pauli`, and `GpuStateVector.evolve` (`qumo/gpu/statevector_gpu.mojo`), which covers `evolve_gpu`, `sample_gpu`, `gpu_value_and_gradient` and the GPU branch of the expectation dispatch;
  - `sample_branching`, with an empty `params` (constant angles; a symbolic one stays QM-E413);
  - `run_estimator` (`qumo/exec/primitives.mojo`), per parameter set, because its exact path runs `evolve_into` directly, and with an empty `params` when the PUB has no sets and no parameters;
  - `expectation` runs `evolve`. `sample_auto` and the `device=` dispatch end in `sample` or the GPU state vector, unless they pick the stabilizer or Pauli-frame sampler for a Clifford circuit. Those refuse a NaN angle as not Clifford (QM-E701) and do not use the global phase.
- **`check_finite_inputs(circuit, params)`** (`qumo/algorithms/gradients.mojo`): `check_finite_values(params)`, then `check_finite_angles(params)` when the count is right. A wrong count is left to `ExpectationEngine._check` (QM-E804), as on `main`. It runs once per call:
  - in `expectation_value`, `gradient`, `value_and_gradient`, and per parameter set in `batch_expectation` and `batch_value_and_gradient`;
  - in `value_and_gradient_on` (`gradients_device.mojo`) on the CPU path. Its GPU route gets `check_finite_values(params)`, and the angles are checked in `GpuStateVector.evolve`;
  - in `vqe`, `vqe_with` and the CVaR branch of `vqe` (`variational.mojo`), on the start point that the optimiser gets: `x0` if given, otherwise the seeded default. So `qumo.vqe(ansatz, h)` with no `x0`, the usual call, checks the ansatz's constant angles too.

  It is not in `ExpectationEngine._check`, which runs on every optimiser step. A NaN step from a line search would then raise instead of being left to the optimiser.
- **Programs with run-time control flow** (`qumo/ir/program.mojo`, `cfg_of`). Such a Program never reaches `sample()`: the interpreter runs it block by block, and `_check_angles` (`qumo/sim/program_runner.mojo`) checks, before each block, the gates that `cfg_of` lists in `slot_ops`. That list held only the gates whose angle reads a classical variable, so an `input` angle that overflows once bound ran (`P` above). The condition now lists every gate with a symbolic angle, and the `mirrored` list it used is removed. The check stays at the gate: a gate in a run-time branch that a shot does not take is not checked, and the error names the shot and the source line. It is the same `resolve` and `isnan`/`isinf` per angle that the gates reading a variable already had, now also for the gates reading an `input`, each time such a gate runs. With `method` `auto` or `statevector`, a Program without run-time regions is flattened and goes through `sample()`, as before. With `tableau`, `stabilizer`, `branching` or `gpu`, `sample_program` runs every Program in the interpreter, so the wider check reaches those Programs too (see "Behaviour changes").
- **Kraus channels** (`qumo/ir/kraus.mojo`): `validate` refuses a NaN or infinite entry, real or imaginary part, with QM-E414 and its row and column, before the trace check. The range checks of `amplitude_damping`, `phase_damping` and `thermal_relaxation` are negated (`not (gamma >= 0.0 and gamma <= 1.0)`), so a NaN parameter is refused too.
- **Python** (`python/qumo/circuit.py`, `python/qumo/algorithms.py`):
  - The float fast path of the rotation methods takes a float only when `theta - theta == 0.0`, which is false for NaN and the infinities. Those go to `_angle`, which raises QM-E482 `rx(): the angle is nan, not a finite number` for any `Real` that is not finite, numpy scalars included.
  - `Parameter.__init__` refuses a coefficient or offset that is not finite. Every arithmetic operator builds its result there, so `Parameter("t") * nan`, `Parameter("t") + inf` and `Parameter("t") * 1e200 * 1e200` raise at the expression.
  - `u()` takes back the parameter names that its earlier angles declared when a later angle is refused, for any exception (QM-E482, a `TypeError`, or the `OverflowError` of `10**400`). The circuit is as it was before the call, as docs/PYTHON.md promises for builder mistakes.
  - `qumo.trotter` refuses a time that is not finite with QM-E482.
- **Docs.** `docs/SIMULATION.md` gets a paragraph with the rule, the list of entry points, and what does not check: the building blocks and `validate()`. It also says what the QIR exporter, `to_qasm`, `bind()`, `draw` and `transpile` do with such an angle, and that a Program with run-time control flow checks it at the gate. `docs/PYTHON.md` ("Errors") names `rx(float("nan"), 0)` and the `Parameter` case among the builder mistakes. `docs/EXTENDING.md` says a NaN or infinite Kraus entry is QM-E414 (only the NaN one passed the trace check before). `CHANGELOG.md` gets one entry under "Unreleased" / "Fixed".

### Why not `Circuit.validate()`

Every entry point already runs `validate()`, so one check there would cover all of them. It would also break three things:
- The QIR exporter reports such an angle with QM-E591 and its own message (`python/tests/test_qir.py`), and #207's `to_qasm2` with QM-E552.
- A Program with run-time control flow reports such an angle at the gate that reads it, with the source line, which `validate()` cannot.
- `validate()` has no `params`, so it cannot see an angle that overflows only once bound.

## Behaviour changes

- **Was a result, now QM-E482.** Every case of the table. Through `qumo.*` it is a `qumo.QumoError` with `e.code == "QM-E482"`. Through `qumo.native.*` it is a bare `Exception`, and in Mojo an `Error`, with the same text.
- **Was accepted, now QM-E414.** A Kraus matrix with a NaN or infinite entry, and a NaN damping parameter. An infinite entry was refused before as "not trace preserving"; it now gets the entry's row and column.
- **Was counts, now QM-E482 at the gate.** A Program with run-time control flow whose gate reads an `input` that makes its angle overflow (`P` above), through `qumo.native.sample_program` and `qumo run`.
- **Programs without run-time regions, with `method` `tableau`, `stabilizer`, `branching` or `gpu`.** These methods run the interpreter. For `E` = `input float t; qubit[1] q; bit[1] c; h q[0]; rx(t*1e300) q[0]; c[0] = measure q[0];` and `qumo.native.sample_program(qumo.native.load_program(E), 16, 7, params=[1e300], method=m)`:
  - on `main`, `branching` gave `{'1': 7, '0': 9}` and `gpu` (the CPU interpreter here) `{'0': 16}`, and `tableau` and `stabilizer` gave QM-E701 `rotation angle inf is too large to tell from a multiple of pi/2`;
  - with this PR all four give QM-E482 `float value is NaN, infinite or out of range for its target in shot 0 (line 0).`, and `auto` and `statevector`, which gave `{'1': 16}` on `main`, give `gate 'rx' (instruction #1) has angle inf.` through `sample()`.

  Such a Program is one block, so a gate under an `if` that no shot takes is refused too. `c[0] = measure q[0]; if (c[0]) { rx(t*1e300) q[0]; } c[0] = measure q[0];` with `1e300` gave `{'0': 16}` on all six methods on `main`; it is now QM-E482 on all six. With a finite value (`0.5`), each of the six methods gives what it gave on `main`, for both Programs.

  The `(line 0)` is new with this PR. Such a Program is built by `Program.from_circuit`, whose one block has line 0 (`Stmt.line` is "0 when built by API"), and on `main` this check never fired for it, because none of its gates reads a classical variable. The CLI does not show it: `qumo run` has no method option, and `qumo run E.qasm --params '[1e300]'`, with or without `--device gpu`, gives `error[QM-E482]: gate 'rx' (instruction #1) has angle inf`.
- **Was a deferred error, now raised by the call.** In Python, a NaN angle is refused where it is written, not by the simulator. `to_stim` and `to_qir` of such a circuit now raise QM-E482 at `rx()` instead of QM-E701 and QM-E591.
- **The gradient and VQE functions refuse a NaN or infinite value.** A caller that passed NaN on purpose and filtered NaN results gets QM-E482. That is the documented contract above. An optimiser's own steps are not checked, so a run that starts finite is not stopped.
- **Unchanged.** Finite angles, however large (`rx(1e300)` samples as before). `bind()`, `to_qasm` (which writes `inf` on purpose), the QIR exporter, `transpile` and `draw` of a circuit that gets a non-finite angle after the builder, through `bind()` or from Mojo. `Circuit.validate()`. The stabilizer and Pauli-frame simulators on a circuit, which already refuse a NaN angle as not Clifford (QM-E701).

## Cost

The check reads each instruction's angles once per call: about 2 ns per instruction on a circuit that stays in cache, a third to a half of the time of `validate()`, which every entry point already runs. The gradient and VQE functions check once per call (per parameter set in the batches), not per optimiser step. In a Program with run-time control flow, a gate that reads an `input` now gets the per-angle check that a gate reading a variable already had, each time it runs. An independent reviewer timed it, best of 11 runs in three rounds, 47a3b3e and this commit run alternately: a 2-qubit `while` loop of 2000 iterations of `rx(t)`, `ry(t*0.5)`, `rz(t+0.1)` and `cx`, 200 shots, took 87.7 to 93.0 ms before and 91.4 to 105.0 ms after (0 to 15% slower, within a large noise), and the same loop on 12 qubits, 200 iterations and 50 shots, 16.5 to 17.8 ms before and 16.8 to 17.1 ms after (no difference). I did not time it myself.

Best-of timings, `main` (bacc7be) against 47a3b3e, the first version of this commit (the review changes do not touch these paths), on the same machine and run alternately, three rounds each (Mojo 1.2.0, `mojo build`):

| What | `main` | This PR |
|---|---|---|
| `check_finite_angles`, 460 rotations on 10 qubits, best of 200 | (new) | 1.95 ns per instruction; `validate()` 5.8 ns |
| `check_finite_angles`, 10^6 instructions, best of 9 | (new) | 12.2 to 12.6 ns per instruction; `validate()` 22.6 to 23.6 ns |
| `evolve`, 2 qubits, 419 instructions, best of 2000 | 21.2 µs | 22.2 µs |
| `evolve`, 4 qubits, 447 instructions | 24.9 µs | 26.0 µs |
| `evolve`, 10 qubits, 466 instructions | 75.8 µs | 74.7 µs |
| `evolve`, 16 qubits, 474 instructions, best of 50 | 5985 µs | 5843 µs |
| `sample`, 1024 shots, 2 / 10 qubits | 49.2 / 181.7 µs | 47.7 / 165.8 µs |

So the cost is about 1 µs on a circuit of about 450 instructions, which shows on a 2- or 4-qubit `evolve` (+4 to 5%) and is lost in the noise from 10 qubits up.

The Python builder pays a subtraction on the float fast path (`theta - theta == 0.0`), and `u()` a `try` and a list length. Per gate, best of 25 rounds (`rz`, `cx`, `rx(np.float64)`) and best of 15 (`timeit`, `rz` and `u`), three alternating runs each:

| Call | `main` | This PR |
|---|---|---|
| `c.rz(0.25, i)` in a loop | 528 to 544 ns | 555 to 570 ns |
| `c.rz(0.25, 3)`, `timeit` | 534 to 599 ns | 543 to 550 ns |
| `c.cx(i, i + 1)` (no angle) | 351 to 378 ns | 360 to 372 ns |
| `c.rx(np.float64(0.25), i)` | 905 to 998 ns | 919 to 932 ns |
| `c.u(0.1, 0.2, 0.3, 1)`, `timeit` | 2576 to 2700 ns | 2685 to 2960 ns, and one run at 4802 ns |

These overlap, apart from the first row, where this PR is about 25 ns (5%) slower per gate. The machine is shared, so the runs are noisy.

How it was measured: Intel Xeon @ 2.10GHz with 4 vCPUs, Ubuntu 24.04.5, nothing else running. The `evolve` and `sample` circuits are layers of `ry` and `rz` on every qubit with a line of CNOTs, as many layers as fit in about 460 instructions. The 10^6-instruction circuit alternates `rx(constant)`, `ry(t * 0.5 + 0.1)` and `cx` on 20 qubits, with `t` bound. Each Python run used its own tree's `python/` and `build/qumo_py.so`.

## How it was checked

Mojo 1.2.0 (2016d0cd), Linux x86-64 (Intel Xeon @ 2.10GHz, 4 vCPUs, Ubuntu 24.04.5), Python 3.12.3 with NumPy 2.5.5 and pytest 9.2.0. The first version of this commit was 47a3b3e; an independent review found the Program gap and five call sites without a test, and this commit adds the fixes below. Unless a line says 47a3b3e, the results are for this commit, built with `make py` and `make cli`.

- **The new tests catch the bug.**
  - `tests/test_non_finite.mojo` (new): 7 circuits on 17 entry points. Each circuit is `h(0)` and a declared parameter `t`, then `rx(nan)`, `u(0.1, inf, 0.2)`, `rzz(-inf)`, `crx(nan)`, a NaN global phase, `ry(t * 1e300)` or `rz(t + nan)`, all run with `params = [1e300]`. The entry points are `evolve`, `expectation`, `density_evolve`, `mps_evolve`, `sample`, `sample_split`, `sample_auto`, `sample_ptsbe`, `sample_branching`, `run_estimator`, `expectation_value`, `value_and_gradient_on("cpu")`, `batch_value_and_gradient`, `vqe` with `x0`, `vqe` and its CVaR branch with the default start, and `propagate_pauli`. Each refusal is QM-E482 with a hint, except two: branching on the two symbolic circuits is QM-E413 (unbound), and `vqe` with the default start runs `ry(t * 1e300)`, whose angle at the seeded start is finite. The file also checks the messages, a noisy circuit (trajectories), finite cases that must still run (`ry(t * 1e300)` at `1e-300` against `cos` and `sin` by hand, `rx(1e300)`, a T gate on branching), a NaN read back from circuit JSON, NaN values on the four gradient and VQE entry points (a wrong count stays QM-E804), and the Kraus cases (NaN and infinite entries, a NaN imaginary part, a two-qubit channel, the three constructors with a NaN).
  - Two more tests in that file reach the call sites that the 17 entry points do not: `gradient`, `value_and_gradient`, `batch_expectation`, `vqe_with` (`NelderMead(5)`, default start) and `run_estimator` with a PUB without parameter sets, each on a NaN constant angle; and `P` with `params = [1e300]`, which must be QM-E482 naming line 6, and with `1e-300`, which must still run.
  - Each of those six checks (the five call sites and the `cfg_of` condition) was removed in turn on a scratch copy, and `tests/test_non_finite.mojo` then failed each time: `other entry point 0` to `4` (`expected QM-E482, got: ran`), and `program input angle` for `cfg_of`.
  - `tests/test_gpu_non_finite.mojo` (new): 3 circuits on `evolve_gpu` (fp64 and fp32), `sample_gpu`, `gpu_value_and_gradient` and the emulated expectation, all with `emulate=True` on the host, and a finite circuit that still runs.
  - `python/tests/test_circuit.py`: 7 new tests, 19 cases. The builder refuses NaN, `inf`, `-inf` and `np.float64("nan")` in `rx`, `rzz`, `p` and each angle of `u`, and leaves the circuit unchanged, with no name declared by a refused `u()` (also for a `TypeError` and for `10**400`). Eight `Parameter` cases are refused: six expressions whose coefficient or offset is not finite, and the constructor with a NaN coefficient or an infinite offset. An angle that overflows once bound is refused by `sample` (`auto`, `statevector`, `ptsbe`, `branching`, `device="gpu"`), `statevector`, `bind()` then `sample`, `value_and_gradient`, `batch_value_and_gradient` and `vqe`. A NaN value is refused by the gradient functions and `vqe`, and `qumo.vqe` with the default start refuses a NaN constant angle. Also `qumo.trotter`, a NaN Hamiltonian coefficient, Kraus, and finite cases that must still run.
  - `python/tests/test_qir.py`: the QM-E591 case for a non-finite angle (`nan-angle`, now `inf-angle`) is made through `bind()`, because the builder refuses `rx(nan)`.

  On `main` (bacc7be with these four test files copied in): `tests/test_non_finite.mojo` stops at `case 0, entry point 0: expected QM-E482, got: ran`, `tests/test_gpu_non_finite.mojo` at the same place, and `python/tests/test_circuit.py` with `test_qir.py` gives 18 failed, 47 passed. On this commit: `test_non_finite OK` (59 s), `test_gpu_non_finite OK`, 65 passed.
- **`make py`, `make cli`:** OK.
- **The Python suite**, `PYTHONPATH=python $PY -m pytest -q python/tests` with `build/qumo` present: 179 passed, none skipped.
- **Mojo tests, `.venv/bin/mojo run -I . tests/<file>.mojo`.** On this commit, `test_non_finite` and 35 more files, all OK: the files that use Programs, the OpenQASM parser or the device gradients, and `test_algorithms`, `test_dispatch`, `test_gpu` and `test_prelude`. They are `test_algorithm_tools`, `test_algorithms`, `test_cli_frontdoor`, `test_collect`, `test_conditions`, `test_dispatch`, `test_draw`, `test_float_text`, `test_golden`, `test_gpu` (host emulator), `test_gpu_adjoint`, `test_gpu_non_finite`, `test_mc`, `test_mcp`, `test_pass_report_2q_depth`, `test_pass_table`, `test_prelude`, `test_program`, `test_program_backends`, `test_program_compile`, `test_program_compile_regressions_angles`, `test_program_compile_regressions_layout`, `test_program_compile_regressions_verifier`, `test_program_qasm`, `test_program_regressions_constants`, `test_program_regressions_limits`, `test_program_regressions_semantics`, `test_program_surfaces`, `test_qasm`, `test_qasm2_export`, `test_qasm_angle_literals`, `test_qasm_limits`, `test_qasm_qiskit26`, `test_register_condition` and `test_stim_interop`.
- **On 47a3b3e, the first version, all OK (only the files above were run again on this commit):** `test_non_finite` (46 s), `test_gpu_non_finite` (19 s, host emulator), `test_pauli_prop`, `test_branching`, `test_sim`, `test_mps`, `test_noise_sim`, `test_qir_export`, `test_ir`, `test_exec`, `test_dispatch`, `test_conditions`, `test_algorithms`, `test_algorithms_tier1`, `test_qkernels`, `test_qml`, `test_qgeometry`, `test_prelude`, `test_golden`, `test_gpu_adjoint`, `test_program`, `test_program_regressions_semantics`, `test_program_regressions_limits`, `test_program_regressions_constants`, `test_program_backends`, `test_qasm_angle_literals`, `test_circuit_json_bounds`, `test_cli_frontdoor`, `test_mcp` (it scans the sources for QM codes), `test_program_surfaces` and `test_gpu` (host emulator). Then the other 30 files that import one of the changed simulator, estimator, gradient, VQE or Kraus modules directly, also all OK: `test_ai_route`, `test_ai_transpiler`, `test_algorithm_tools`, `test_algorithms_ext`, `test_bench_circuits`, `test_collect`, `test_compiler`, `test_complex_excitations`, `test_cseq`, `test_draw`, `test_ft_encode`, `test_mc`, `test_mitigation`, `test_pass_table`, `test_pauli_noise_semantics`, `test_pbc`, `test_program_compile`, `test_program_compile_regressions_verifier`, `test_program_qasm`, `test_qasm`, `test_qasm2_export`, `test_qasm_limits`, `test_qasm_qiskit26`, `test_readout_mitigation`, `test_register_condition`, `test_shot_allocation`, `test_sim_blocking`, `test_stabilizer`, `test_trotter_error` and `test_wrap_layout`. 61 files in all: 58 of the 98 that `make test` runs, and 3 of the 4 GPU files.
- **`tests/check_neutrality.sh`, `tests/check_layering.sh`:** OK.
- **Lint.** CI's ruff step, `uvx ruff@0.17.6 check --select E9,F63,F7,F82 python plugins/hardware agents/qumo_agents agents/tests examples bench`: `All checks passed!`.
- **`git diff --check`:** clean.
- **Mojo 1.3.0 (421b1046), on a scratch merge of #197 and this commit:** `test_non_finite`, `test_gpu_non_finite`, `test_program`, `test_program_regressions_semantics`, `test_conditions`, `test_algorithms` and `test_gpu_adjoint` OK. On the merge of #197 and 47a3b3e, `test_pauli_prop`, `test_branching`, `test_exec`, `test_mps` and `test_sim` OK too.

## Not run, and why

- **macOS.** The pull-request jobs run on macos-15, and everything here ran on Linux x86-64 only, so CI will be the first macOS run. The code uses `isfinite` and comparisons in Mojo and `math.isfinite` in Python.
- **The GPU test on pull requests.** `make test` leaves out `tests/test_gpu*.mojo` (`Makefile:11`), and CI runs them on the CPU only in the `nightly` job's `make test-gpu-fallback` step, which runs on a push to `main` and on schedule, not on pull requests. So `tests/test_gpu_non_finite.mojo` first runs in CI after the merge. It was run here by hand, on the host emulator. No real GPU was available; on a device the same host-side line runs before any kernel.
- **The other 40 files of `make test`, and `tests/test_gpu_frame.mojo`.** None of them imports a changed simulator, estimator, gradient, VQE or Kraus module directly; they use `Circuit`, whose only change is the new method. Since 47a3b3e, only the files that use Programs, the OpenQASM parser or the device gradients were run again. The pull-request CI runs all the Mojo shards anyway.
- **`make test-py` and `make examples`.** `make test-py` needs `make py-hw` and the vendor SDKs, which are not set up here. No file under `examples/`, `cli/` or `plugins/` changes.

## Merging with the open PRs

Checked with `git merge-tree --write-tree` on 2026-12-23, against each head:

- **#197** (Mojo 1.3): no conflict. It also touches `gradients_device.mojo`, `variational.mojo`, `statevector_gpu.mojo` and `pauli_prop.mojo`, in other hunks. The Mojo 1.3 run above is on that merge.
- **#198, #207, #209, #210, #211:** no conflict. #207's QM-E552 test for `to_qasm2` builds its angle in Mojo and is not affected. #207 and #209 also change `qumo/ir/program.mojo`, in other functions than `cfg_of`. Chains #207, this, the surrogate fix, the 62-bit hints, #198, #210 and the ccz branch, and #209, #211, the 62-bit hints, this, merge cleanly. (#207 and #209 conflict with each other in `qumo/ir/qasm2.mojo` and `qumo/ir/qasm_emit.mojo`, which this PR does not touch.)
- **#208:** a conflict in `CHANGELOG.md`, which #208 also has against `main` alone. This entry is not in the conflicting block.
- **`fix/python-lone-surrogate`** (the lone-surrogate fix, not opened yet) and **`fix/python-hint-62-clbits`** (the 62-bit hints, 09048bc8, not opened yet): no conflict, in either order, and both orders give the same tree. Each of the three adds one bullet to "Unreleased" / "Fixed" in a different place; this one goes after the IonQ bullet. The `u()` rollback here and the surrogate branch's name checks in `_declare` work together: on the merged tree a lone surrogate, a NaN and a NUL in `u()` each leave no name declared.

## Out of scope (follow-ups)

- **`bind()`, the exporters, `transpile` and `draw`** for a circuit that gets a non-finite angle after the Python builder: `Circuit(1).rx(Parameter("t") * 1e300, 0).bind({"t": 1e300})` gives `rx(inf)`. Every circuit simulator that takes rotations refuses the bound circuit (but see `transpile` below). The exporters have their own codes (QIR QM-E591, #207's QM-E552), `to_qasm` writes `inf` on purpose, and a check in `validate()` or in `Circuit.add` would break those (see above).
- **`draw` prints NaN as `9223372036854775.808`**, an integer conversion of NaN. A separate bug.
- **`transpile` and a Clifford remainder.** `transpile` drops a rotation whose angle is not finite and keeps `gphase(nan)`. When what is left is Clifford, `sample` picks the stabilizer, which does not use the global phase, and returns counts: a 40-qubit GHZ circuit with `rx(Parameter("t") * 1e300, 5)`, measured, bound to `1e300` and transpiled to `basis=["rz", "sx", "x", "cx"]`, samples `('stabilizer:tableau', {'1'*40: 4, '0'*40: 4})` on `main` and with this PR. A follow-up could refuse such an angle on entry to `transpile`; it has five entry points in `python/qumo_py.mojo` (`py_transpile`, `py_transpile_calibrated`, `py_transpile_ai`, `py_transpile_ai_report`, `py_transpile_program`), and #197 changes `qumo/compiler/pass_manager.mojo`.
- **The building blocks and the Mojo-only algorithms that call them with their own inputs:** `evolve_into`, `build_plan`, `ExpectationEngine`'s per-step methods, the quantum-kernel embeddings (`embedding_states`, `kernel_matrix`, `kernel_value_and_grad`) and `mpf`. `docs/SIMULATION.md` already says that the building blocks run no entry checks. None of them is in `python/qumo_py.mojo` or the CLI, and they return NaN rather than counts.
- **QAOA's internal objective.** `qumo.qaoa_maxcut` optimises on it unchecked. A NaN edge weight is refused only when the optimised circuit is sampled (the table above).
- **The GPU gradient function itself.** `gpu_value_and_gradient` (the host emulator here) checks the angles in `GpuStateVector.evolve` but not the values: a NaN value of a parameter that no gate reads gives a result (`0.8775825618903726` for `ry(0.5)` and `Z0`). `value_and_gradient_on` now checks the values before its GPU route; #197 changes `gpu_value_and_gradient`, so it is left as it is.
- **Raw native builders and NaN Hamiltonian coefficients:** `qumo.native.hamiltonian_circuit(["X"], [nan], 1.0)` still builds `rz(nan)`, and so does `qumo.trotter` with a NaN coefficient. Every circuit simulator refuses the circuit.
- **NaN coefficients of an observable.** They are not angles: `qumo.vqe(Circuit(1).ry("t", 0), [("Z", nan)], maxiter=3)["energy"]` and `qumo.ground_energy([("Z", nan)])` give `nan` on `main` and with this PR.
- **Noise probabilities through the Mojo API and `extend_packed`'s raw buffers:** different inputs.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_011izveTVTu4nfUTysjcrD7M
