<!-- claude-projects-attribution: {"github_login":"DBFerPra"} -->
_Requested by **Diego** · [project thread](https://claude.ai/code/project/chan_01DgF35A4wg5SqzJagS5cJzq?thread=cmsg_01DgF35A4wg5SqzJagS5cJzqGtdNUSxtZAnEyK5QU6xHHE)_

`qumo.sample` returns counts of at most 62 classical bits on every simulator, but the Python hints of the two errors that report it (QM-E705, QM-E406) did not say so: the QM-E705 hint named two Mojo-only APIs, and the QM-E406 hint said to split the register, which does not help. The QM-E404 hint, which reports the 32-qubit limit of the state vector, promised that Clifford circuits of any width run with `qumo.sample()`. With this PR the three hints say what a Python caller can type, and `docs/PYTHON.md` states the limit.

One commit, 09048bc8, on `main` bacc7be. Six files: `python/qumo/errors.py`, `python/qumo/sim.py` (docstring only), `docs/PYTHON.md`, `CHANGELOG.md`, `python/tests/test_errors.py`, `python/tests/test_sim.py`. Python only: no Mojo file changes, so no rebuild is needed.

## Reproduction

On `main` (bacc7be, `qumo 0.7.4`), Python 3.12.3:

```
qumo.sample(qumo.Circuit(63).h(0).measure_all(), shots=4)
  QM-E705: sample_stabilizer() returns integer-keyed counts and supports <= 62 clbits (got 63).
  Hint: use TableauSimulator.run() records or FrameSimulator.sample_measurements().

qumo.sample(qumo.Circuit(1).h(0).measure(0, 70), shots=4)
  QM-E406: the sampler packs classical registers into 62 bits; circuit has 71 clbits.
  Hint: measure fewer bits or split the register.

qumo.sample(qumo.Circuit(40).rx("t", 0).measure(0), shots=8, params={"t": 0.0})
  QM-E404: state vector for 40 qubits needs 2^40 x 16 bytes; limit is 32 qubits.
  Hint: Clifford circuits of any width run with qumo.sample() (automatic dispatch picks the stabilizer simulator); otherwise reduce the number of qubits.
```

- Neither `qumo` nor `qumo.native` exports `TableauSimulator` or `FrameSimulator`.
- Splitting the register does not help: an OpenQASM 3 program with two 40-bit registers raises the same QM-E406 ("circuit has 80 clbits"). The limit counts the bits of all registers together.
- The third circuit is Clifford at `t = 0`, but with `params=` automatic dispatch skips the stabilizer (`qumo/gpu/dispatch.mojo:130`). The bound circuit, `circuit.bind({"t": 0.0})`, samples on `stabilizer:tableau`. A Clifford circuit with a `kraus1`/`kraus2` channel stays on the state vector too, and one with more than 62 classical bits raises QM-E705.

## What changed

- **`python/qumo/errors.py`.** A new table, `_PYTHON_HINTS_BY_HINT`, is keyed by the code and the exact native hint. It replaces the 62-bit hint of QM-E705 (`qumo/sim/stabilizer.mojo:778`) and of QM-E406 (the same text at seven sites) with one hint:
  `use at most 62 classical bits: measure only the qubits you need, into bits 0 to 61 with circuit.measure(q, c). circuit.measure_all() adds one bit per qubit; a circuit loaded from OpenQASM has every bit the program declares.`
  - It is keyed on the hint, not the code alone, because both codes have other messages with hints that are right for Python. The lookup decoder's 64 detectors, `mitigate_counts` and the QM-E406 of `qumo.ft` keep their hints, and the 64 logical observables keep having none.
  - QUMO writes the hint after the message, so input cannot select an entry.
- **QM-E404.** Its `_PYTHON_HINTS` entry now reads:
  `Clifford circuits of any width run with qumo.sample() (method='auto' picks the stabilizer simulator) when they have at most 62 classical bits, only Pauli noise and no symbolic parameters (sample circuit.bind(...), not params=); otherwise reduce the number of qubits.`
- **`docs/PYTHON.md`.** The `sample` dispatch bullet now says when a circuit counts as Clifford: `circuit.is_clifford()` is True and every noise channel is a Pauli channel, which is every channel but `kraus1` and `kraus2`. It also says that with `params=`, dispatch does not pick the stabilizer, so you sample `circuit.bind({...})` instead. A new bullet states the 62-bit limit and which bits count: `measure(q)` writes bit `q`, `measure_all()` adds one bit per qubit, OpenQASM declarations count, and `qumo.from_stim()` adds one bit per measurement. It ends with an example that works (`Circuit(100).h(99).measure(99, 0)`) and points QEC users to `QecMemory.sample()`.
- **The `qumo.sample` docstring** states the limit and lists QM-E705 and QM-E406 under Raises.
- **`CHANGELOG.md`.** One bullet under "Unreleased" / "Fixed".

## Behaviour changes

- Only the `hint` of these converted errors changes. The code and the message stay the same. `qumo.native.*` still raises the native text, as for every native error.
- The CLI, the MCP server and `docs/ERRORS.md` are unchanged: `build/qumo run` on a 63-bit file still prints the Mojo hint. Python, the CLI and MCP now give different hints for QM-E406 and QM-E705. Python already replaces the native hint of QM-E101, QM-E402, QM-E404, QM-E409, QM-E410 and QM-E411.
- **Stim and QEC circuits.** A circuit from `qumo.from_stim()` has one bit per measurement, and so does `QecMemory.circuit()` (145 bits at distance 5), so the hint's `measure(q, c)` step cannot bring them under 62 bits: measuring into a low bit removes none of the bits they already have. They still get the new hint, and `docs/PYTHON.md` tells them what to do: for a QEC memory experiment, `qumo.QecMemory.sample()` returns the detectors and observables bit-packed.
- No dispatch changes. A test pins today's `params=` behaviour (QM-E404 at 40 qubits, the bound circuit on the stabilizer), so a later change to dispatch flags the hint and the docs too.

## How it was checked

Linux x86-64 (Ubuntu 24.04.5), Python 3.12.3, NumPy 2.5.5, pytest 9.2.0, Mojo 1.2.0. The build is `main`'s `build/qumo_py.so` and `build/qumo` (`qumo 0.7.4`).

- **Python tests:** `PYTHONPATH=python $PY -m pytest -q python/tests` gave 161 passed, none skipped.
- **The new tests fail on `main`.** `test_errors.py` and `test_sim.py` of this commit, run against `main`'s `python/qumo`, gave 3 failed, 42 passed. The three that fail:
  - `test_hints_are_written_for_python` checks the three hints, and that four other QM-E705/QM-E406 messages keep theirs. It also makes one live `memory_experiment(decoder="lookup")` call, which must keep "use 'uf' or 'mwpm' for larger codes.".
  - `test_non_clifford_40_qubits_explains_the_limit` checks the new QM-E404 hint and pins the `params=` behaviour.
  - `test_more_than_62_classical_bits_hint_is_python` makes one call for each raise site that `qumo.sample` and `qumo.sample_split` reach: the stabilizer, `runner.mojo` `sample`, PTSBE, branching, and `sample_split`. It then checks that the advice samples: `Circuit(100).h(99).measure(99, 0)` gives `{"0", "1"}` on the stabilizer, and 62 bits sample.
- **The other three QM-E406 sites have no test.** They are `statevector_gpu.mojo`, `program_runner.mojo` and `density.mojo`, and the converted Python API does not reach them:
  - `gpu_sample_route` sends more than 62 bits to the CPU;
  - `sample_program` is only in `qumo.native`;
  - `sample_density` is not exported.
- **`.venv/bin/mojo run -I . tests/test_mcp.mojo`:** `test_mcp OK`.
- **CI's ruff step** (`uvx ruff@0.17.6 check --select E9,F63,F7,F82 python plugins/hardware agents/qumo_agents agents/tests examples bench`): `All checks passed!`.
- **`git diff --check`:** clean.

## Not run, and why

- **macOS.** Everything ran on Linux only. The `checks` job runs `make test-python` on macos-15, so CI is the first macOS run. The change is pure Python and uses no platform-specific code.
- **GPU builds.** There is no GPU here. Going by the code, more than 62 bits never reach a GPU sampler (`gpu_eligible`, `frame_eligible_gpu` and `gpu_sample_route` in `qumo/gpu/dispatch.mojo`).
- **`make test`, `make examples`, `make test-py`.** No Mojo file, example or plugin changes.

## Merging with the open PRs

Checked with `git merge-tree --write-tree` against each head on 2026-12-23. `main` is still bacc7be, and #211 is the newest PR.

- **#197, #207, #209, #211:** no conflict. No open PR touches `python/qumo/errors.py`, `python/qumo/sim.py` or `python/tests/test_sim.py`.
- **#208:** a conflict in `CHANGELOG.md`, but `main` alone conflicts with #208 there too. This PR's bullet sits outside the conflict block.
- **`DBFerPra:fix/python-lone-surrogate`** (f8161654, the lone-surrogate fix): no conflict. The NaN-angle fix on the same base (`DBFerPra:fix/non-finite-angles`, 0abfe0f9) also merges cleanly.
- **CHANGELOG position.** The bullet is second under "Fixed", after #206's, so it merges with branches that insert first. If one of those merges first, I will rebase and move this bullet to the top.

## Out of scope

- **Counts above 62 bits.** Every sampler packs the register into an `Int` (`SampleResult.memory`), and the extension converts it. Lifting the limit needs Mojo changes and changes to `python/qumo_py.mojo`, which #197, #207 and the surrogate fix all touch, so it waits until they merge.
- **The Mojo, CLI and MCP hints, and the Fix lines of `docs/ERRORS.md`.** The QM-E705 hint is right for a Mojo caller. "Split the register" in the QM-E406 hint and in `docs/ERRORS.md` could be reworded in Mojo. I can send that as a follow-up.
- **The same "any width" promise in three other places.** Each says that the stabilizer takes Clifford circuits of any width, without the 62-bit limit:
  - the `qumo.native.sample` docstring (`python/qumo_py.mojo:2026`), which `help()` shows to Python users. #197, #207 and the surrogate fix all touch that file, so it waits until they merge;
  - `qumo/llms.txt:27`, about Mojo's `sample_auto`. A one-line edit there merges cleanly with #197, which touches the same file (checked with `git merge-tree`). It is left out anyway, because it is Mojo guidance, where the right advice above 62 bits is the one the native QM-E705 hint already gives. It belongs with the Mojo follow-up above;
  - `docs/AGENT_REFERENCE.md:144`, the row "Clifford circuit, any width" of the agents' "Choose a simulator" table, which names Mojo's `sample_auto`. It also belongs with the Mojo follow-up.
- **Binding before dispatch with `params=`.** It would move a parametrised Clifford circuit of 16 to 32 qubits from the state vector to the tableau, which changes the counts for a given seed. At 20 and 24 qubits with seed 7, `params=` gives `statevector:static` and the bound circuit `stabilizer:tableau`, with different counts. This PR documents the behaviour instead.
- **`circuit.is_clifford()`** returns False for some gates at Clifford angles (`u(pi/2, 0, pi)`, `cp(pi)`, `crz(pi)`). That predates this PR, which only documents that dispatch uses this test.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_011izveTVTu4nfUTysjcrD7M
