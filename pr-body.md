<!-- claude-projects-attribution: {"github_login":"DBFerPra"} -->
_Requested by **Diego** · [project thread](https://claude.ai/code/project/chan_01DgF35A4wg5SqzJagS5cJzq?thread=cmsg_01DgF35A4wg5SqzJagS5cJzqF9R9HqTmvnCC1afjYsQ5Tb)_

Closes #ISSUE

QIR export: a `Circuit` as a QIR 1.0 Base Profile module in LLVM text, from Mojo (`to_qir`, `export_qir`), the CLI (`qumo convert --to qir`) and MCP (`qumo_convert` with `to: "qir"`). The contract, error codes and limits are those of the issue and of the docstring of `qumo/ir/qir.mojo`.

## What changed

| Commit | Change |
|---|---|
| `08792dc` ir: QIR 1.0 Base Profile export (qumo.ir.qir) | New `qumo/ir/qir.mojo` (imports only `qumo.ir`): `to_qir`, `export_qir` (returns `QirExport`: the text and the required qubit and result counts), `qir_gate_set`, `qir_lower_gate`, `qir_double`. New range QM-E59x with QM-E590 to QM-E593 in `qumo/ai/diagnostics.mojo`; the QM-E102 text names QIR; docs/ERRORS.md regenerated. `Circuit.validate()`: the QM-E001 to QM-E003 messages end with the catalogue's hint. New `tests/test_qir_export.mojo`. |
| `738ccbc` CLI and MCP: convert to QIR | `qumo_convert` with `to: "qir"` (fields `qir`, `profile`, `qir_version`, `num_qubits`, `num_results`; the content text is the module; schema enum; QM-E585 for a program with runtime control flow; QM-E913 lists `'qir'`). `qumo convert --to qir [-o c.ll] [--json]` writes the tool's content text without parsing its JSON again. Capabilities text. New cases in tests/test_mcp.mojo, tests/test_cli_frontdoor.mojo and tests/test_program_surfaces.mojo. |
| `930618c` bench: QIR cross-check, CLI cost | `bench/crosscheck/qir.py` and `bench/crosscheck/requirements-qir.txt` (external tools, outside CI); `bench/qir_perf.py` (`--to qir` against `--to qasm3`). |
| `7c37bf0` docs, example, CHANGELOG | docs/AI_NATIVE.md (format, refusals, size bounds, tool and CLI tables), docs/ARCHITECTURE.md, docs/FRAMEWORK_UPDATES.md (row "done"), llms.txt; example `examples/foundations/qir_export.mojo` (exports, parses the calls back, simulates them) with examples/README.md and examples/CATALOG.md; CHANGELOG under Added (the export) and Changed (the validate() hints). |

Commits 3 and 4 do not touch `qumo/`, `cli/` or `tests/`; each commit builds and passes `tests/test_qir_export.mojo` on its own.

Two changes outside the new module:

- `Circuit.validate()` hints: in a structured error (MCP, `--json`) the `hint` of QM-E001 to QM-E003 was filled in from the catalogue; it is now read from the message, so it is the same text without its final period.
- The example has `Reproduces:` and `Source:` lines because `examples/run_examples.py --check-index` requires them; CONTRIBUTING.md ("Adding an example") says an example of QUMO's own has none. That doc line is a separate fix.

## How it was checked

On 7c37bf0 except `make test` (see its row). `build/qumo` from `make cli`, sha256 `f299e6e3e1cae519...`.

| Command | Result |
|---|---|
| `make cli` | OK |
| `.venv/bin/mojo run -I . tests/test_qir_export.mojo` | `test_qir_export OK` (10 s). Lowering of 34 opcodes x 2 layouts: worst 4.4e-16, phase included. Read-back of every opcode and 20 random circuits: 2.4e-15. 15 QIS gates against their Q# definitions: 2.2e-16. 110,010 angle literals exact (372 in hex). The issue's example byte for byte. Each line kind at its longest at the 2^20 limit (largest module 182,994,517 bytes). |
| `.venv/bin/mojo run -I . tests/test_mcp.mojo` | `test_mcp OK`; docs/ERRORS.md and docs/PASSES.md in sync (ERRORS.md regenerated with `QUMO_UPDATE_DOCS=1`) |
| `.venv/bin/mojo run -I . tests/<f>.mojo` for test_cli_frontdoor, test_qasm2_export, test_error_hints, test_ir, test_conditions, test_circuit_json_bounds, test_wrap_layout | all OK |
| `ulimit -s unlimited; .venv/bin/mojo run -I . tests/test_program_surfaces.mojo` | `test_program_surfaces OK` (3 min); at the default stack, see `make test` below |
| `make check-neutrality` | `check-neutrality: OK` |
| `python3 examples/run_examples.py --only examples/foundations/qir_export.mojo` | PASS, 6/6 checks |
| `python3 examples/run_examples.py --check-index` | `index OK` |
| `python3 examples/run_examples.py --tier fast -j 3` (`make examples` with `-j 3`, on a copy of 7c37bf0) | 123 passed, 0 failed, 7 skipped: the Python examples whose dependencies are not installed here (`build/qumo_py.so`, stim, torch) |
| `make test` | 103 of 104 test files PASS, `check-neutrality` and `check-independence` OK; **`tests/test_program_surfaces.mojo` FAILS** ("execution crashed"), so `make test` exits non-zero (37 min). Run on the same tree without the last test of tests/test_qir_export.mojo (23 lines, no other file differs); that file passes on 7c37bf0. |

The `test_program_surfaces` crash is not from this branch. At the default 8 MiB stack the file crashes the same way on a clean `origin/sota` (5d4d78e), in `test_an_expression_too_deep_to_write_is_refused`; with `ulimit -s unlimited` it passes on both. `main` has the fix (255d443, "Write expression text without recursion (fixes #94)"); `sota` does not have it yet.

The issue's example module was also run by hand: `qumo convert --to qir` gives it byte for byte, and pyqir `verify()`, llvm-as, qir-runner and QDK `run_qir` accept it.

### External cross-check (outside CI)

```bash
uv venv build/qir-venv
uv pip install --python build/qir-venv -r bench/crosscheck/requirements-qir.txt
build/qir-venv/bin/python bench/crosscheck/qir.py --qumo build/qumo
```

Run with a venv that holds exactly the pinned versions (CPython 3.12.3): pyqir 0.12.9, qirrunner 0.9.7, qdk 1.34.0, scipy 1.18.1, numpy 2.5.5; llvm-as from Ubuntu LLVM 18.1.3. Default seed 20261205. Output ends with `qir cross-check OK` (22 s):

- parse: pyqir parses and verifies 5 modules and reads back 1600 angles bit for bit (2 in hex form); llvm-as accepts them.
- state: 68 cases (34 opcodes x 2 layouts), qir-runner's state against `qumo_statevector`: worst 3.72e-16 up to global phase.
- counts: 8 circuits (asymmetric, permuted, interleaved, overwritten bit, 4 random), 20,000 shots, qir-runner and QDK `run_qir` against `qumo run`; a 104-clbit register against its exact distribution (qir-runner and the QDK's clifford simulator). Min p 0.0717 over 18 comparisons, threshold 0.01/18. The control with records `c0` and `c1` swapped is rejected (p = 0 on both).

pyqir 0.10.6 also verified the issue's example, an asymmetric circuit and a 10^5-gate module (by hand, not in the script). Not tried: Azure Quantum and hardware targets.

### Performance

```bash
python3 bench/qir_perf.py --qumo build/qumo
```

- What ran: seeded random OpenQASM 3 circuits on 16 qubits (seed 20261205), all qubits measured at the end. "native": gates of the QIR gate set, one call each. "lowered": `ccz cp u ch crx iswap cswap`, which the exporter rewrites into 3 to 13 calls. Each size runs `qumo convert IN --to qir -o /dev/null` and `--to qasm3 -o /dev/null`, alternating, 5 times each; reported: the median wall time and the largest peak RSS.
- QUMO: 7c37bf0, no local changes (measured as 6051b29, the same tree before the commit author was set). Mojo 1.2.0 (2016d0cd), Python 3.13.18.
- Machine: Intel Xeon Processor @ 2.10GHz, 4 logical CPUs, 15.7 GiB RAM, Linux 6.18.44 x86_64. Load average 0.32 before and 0.59 after; nothing else running (a long job had just finished, so the 15-minute average was 3.6).
- Equal work: each command runs once more into a file, and the script checks the output. For QIR: gate calls, `mz` calls, records and required counts (614,603 calls for the 100,000 lowered gates). For OpenQASM 3: one gate line per gate and 16 measurements. That the modules are correct is the cross-check above.

| Mix | Gates | `--to qir` median | `--to qasm3` median | qir - qasm3 | Peak RSS qir / qasm3 |
|---|---|---|---|---|---|
| native | 10^5 | 0.170 s | 0.158 s | +0.114 us/gate | 90 / 90 MiB |
| native | 10^6 | 1.712 s | 1.559 s | +0.153 us/gate | 710 / 710 MiB |
| lowered | 10^4 | 0.054 s | 0.033 s | +2.02 us/gate | 224 / 224 MiB |
| lowered | 10^5 | 0.498 s | 0.243 s | +2.55 us/gate | 242 / 224 MiB |

The time per gate of `--to qir` does not grow with size (largest over smallest size: 1.01 native, 0.93 lowered). `--to qir` is slower than `--to qasm3`: by 10% at 10^6 native gates, and 1.6 to 2.0 times on lowered gates, each of which becomes several calls where OpenQASM 3 writes one line. Peak RSS comes from parsing. An earlier run of the same binary (load 0.25) gave +0.147 us/gate at 10^6 native and +2.22 us/gate at 10^5 lowered.

<details><summary>Raw output</summary>

```
command: /usr/local/bin/python3 bench/qir_perf.py --qumo /tmp/arch-final/qumo
binary /tmp/arch-final/qumo, sha256 f299e6e3e1cae519..., modified 2026-12-05T06:08:28
build: this checkout, commit 6051b29 (the binary is newer than every .mojo file under qumo/ and cli/)
versions: qumo 0.4.0 (Mojo 1.2, MCP 2025-06-18); Mojo 1.2.0 (2016d0cd) (.venv); Python 3.13.18
machine: Intel(R) Xeon(R) Processor @ 2.10GHz, 4 logical CPUs, 15.7 GiB RAM, Linux 6.18.44-fc-v1252
load average before: 0.32 3.15 3.59
5 runs of each command, alternating qir and qasm3; reported: every run, the median wall time and the largest peak RSS of the runs

     mix     gates     to  median s                              runs s  peak RSS MiB  us/gate
  native    100000    qir     0.170       0.170 0.184 0.164 0.172 0.162            90    1.696
  native    100000  qasm3     0.158       0.149 0.158 0.157 0.165 0.161            90    1.582
  native    100000      qir - qasm3    +0.011 s, +0.114 us/gate
  native   1000000    qir     1.712       1.712 1.728 1.696 1.585 1.717           710    1.712
  native   1000000  qasm3     1.559       1.671 1.532 1.559 1.598 1.468           710    1.559
  native   1000000      qir - qasm3    +0.153 s, +0.153 us/gate
 lowered     10000    qir     0.054       0.057 0.061 0.053 0.053 0.054           224    5.354
 lowered     10000  qasm3     0.033       0.033 0.033 0.032 0.037 0.034           224    3.330
 lowered     10000      qir - qasm3    +0.020 s, +2.024 us/gate
 lowered    100000    qir     0.498       0.568 0.480 0.472 0.498 0.507           242    4.977
 lowered    100000  qasm3     0.243       0.231 0.281 0.243 0.241 0.264           224    2.432
 lowered    100000      qir - qasm3    +0.255 s, +2.545 us/gate

equal work (each command run once more into a file):
  native 100000 --to qir: gate calls, mz calls, records, required counts (100000, 16, 16, True), as expected
  native 100000 --to qasm3: gate lines, measurements (100000, 16), as expected
  native 1000000 --to qir: gate calls, mz calls, records, required counts (1000000, 16, 16, True), as expected
  native 1000000 --to qasm3: gate lines, measurements (1000000, 16), as expected
  lowered 10000 --to qir: gate calls, mz calls, records, required counts (61500, 16, 16, True), as expected
  lowered 10000 --to qasm3: gate lines, measurements (10000, 16), as expected
  lowered 100000 --to qir: gate calls, mz calls, records, required counts (614603, 16, 16, True), as expected
  lowered 100000 --to qasm3: gate lines, measurements (100000, 16), as expected
load average after: 0.59 2.95 3.50
native: per-gate time of --to qir at 1000000 gates / at 100000 gates: 1.01
lowered: per-gate time of --to qir at 100000 gates / at 10000 gates: 0.93
```

</details>

## Not in this PR

Out of scope, as in the issue: the Adaptive Profile (mid-circuit measurement, reset after use, conditions), `Program` control flow, QIR 2.0, bitcode, QIR import, `QirOptions`, the Python binding, Azure Quantum or hardware runs.

Follow-ups, each for its own issue; none of them makes a module wrong.

1. **CLI memory for `--to qir`.** `qumo_convert` always builds the JSON-escaped copy of the module; the CLI writes the plain text and drops that copy unless `--json`. At the limit (524,287 measurement and record pairs, a 182,994,517-byte module), `qumo convert pairs.qasm --to qir -o /dev/null` peaks at 462 MiB and takes 1.5-1.8 s, against 190 MiB and 0.9-1.1 s for `--to qasm3`. Fix: without `--json`, call `export_qir` directly.
2. **MCP response size.** The module is in the response twice (`qir` and the content text). A 237-byte request gives a 372,280,836-byte response (without its closing newline; docs/AI_NATIVE.md counts it: 372,280,837) in 3-4 s; the server peaks at about 830 MiB for one request and 1.0 to 1.2 GiB over repeated requests in one session (it does not grow with their number). The same source gives a 33 MB response with `to: "qasm3"`. Bound: below about 470 MB, documented in docs/AI_NATIVE.md and the tool description. Fix: a per-request output cap in `ToolContext`, checked against the size `export_qir` computes before writing; and/or the module once per response.
3. **Parameter names reach error hints verbatim.** QM-E102 copies an unbound parameter's name into the message, and `diagnostic_from_error` splits at " Hint: ": params `["a. Hint: any text"]` give a structured `hint` that starts "any text]". `to: "qasm2"` does the same on `sota`; the module itself never contains names. Fix: quote and escape names in `Circuit.param_names_str()`, or refuse non-identifier names in the circuit-JSON loader.
4. **No structured warning for what is dropped.** `to: "qir"` (and `to: "qasm2"`) return `"warnings": []` although noise channels and the global phase are only comments in the output. Fix: one QM-W0xx code with the number of dropped channels and whether a non-zero phase was dropped.
5. **The OpenQASM parser expands broadcast noise pragmas without a cap.** Six broadcast `pauli_channel_1` pragmas over `qubit[1048576] q;` (a 596-byte file) become 6,291,456 instructions. `--to qir` refuses them with QM-E592 in 2.5 s, after the parser has used 1,986 MiB; `--to qasm3` takes about 16 s, peaks at 2,803 MiB and writes 616,187,540 bytes. Same on `sota`, for every target. Fix: a limit on instructions while parsing, checked before a broadcast is expanded.

Also from the issue: `ccz` as `h; ccx; h` in `expand_rule` (13 calls become 3; changes compiler output); `to_qasm` and circuit JSON lose the exact value of some doubles in 1e16..1e21 (`rz(4.9973449272394984e16)` is written `4.997344927239498e+16`); the qBraid plugin could send this output to `qbraid:qbraid:sim:qir-sv`.

## Base branch

`sota`, as for feature work (`main` takes releases and hot fixes). The four commits sit on `origin/sota` 5d4d78e. `sota` does not yet have 255d443 from `main`, hence the `test_program_surfaces` crash above.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_011izveQz2JL1z2sotBn4t3o
