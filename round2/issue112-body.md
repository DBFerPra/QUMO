**What do you want to do?**

Export a QUMO `Circuit` as QIR ([QIR Alliance spec 1.0][spec]), to run it on qir-runner or the QDK simulator, or read it with pyqir or LLVM. docs/FRAMEWORK_UPDATES.md lists QIR export as deferred. An implementation is ready; a pull request against `sota` will follow.

- **In scope:** the QIR 1.0 Base Profile as LLVM text (`.ll`), from Mojo, the CLI and MCP, for a `Circuit` with bound parameters, no condition and nothing on a qubit after its measurement. All 34 unitary opcodes; resets before first use and barriers are dropped; noise channels and the global phase become comments.
- **Out of scope:** the Adaptive Profile (mid-circuit measurement, reset after use, conditions), `Program` control flow, QIR import, bitcode, QIR 2.0, the Python binding.

**Who is it for?**

Researchers and hobby developers who use qir-runner, the QDK simulator, pyqir or LLVM; agent developers through MCP. Azure Quantum's Base Profile targets are possible consumers, but none has been tried.

**What do you do today instead?**

- Export OpenQASM 3 and compile it with `qdk.openqasm.compile` ([qdk 1.34][qdk]). It rejects every non-zero whole-number angle that QUMO writes as an integer (`rx(1)`, `cry(1)`, `U(1, 0, 3)`, `gphase(1)`, and the same in the `--to qasm2` output): "cannot cast expression of type const int to type angle" (#115).
- Go through Qiskit and [qiskit-qir 0.5.0][qiskitqir] (last release 2024-03-05; needs pyqir < 0.11; records the results in reverse clbit order) or [qbraid-qir][qbraidqir].

**Proposed interface (optional)**

*Surfaces.*

| Surface | This issue | Later, without breaking callers |
|---|---|---|
| Mojo: `qumo/ir/qir.mojo`, imports only `qumo.ir` | `to_qir(c) -> String`; `export_qir(c) -> QirExport` (`.text`, `.num_qubits`, `.num_results`); `qir_gate_set()`; `qir_lower_gate(g, mut out) -> phase`; `qir_double(v)` | `to_qir(c, opts: QirOptions)` (`profile`, `qir_version`, `gate_set`) |
| CLI | `qumo convert c.qasm --to qir [-o c.ll] [--json]` | `--qir-profile`, `--qir-version` |
| MCP | `qumo_convert` with `to: "qir"`: `qir`, `profile`, `qir_version`, `num_qubits`, `num_results` (the required counts); the content text is the module | `qir_profile`, `qir_version` arguments |
| Python | follow-up: `Circuit.to_qir()` | |

*Module format.*

- QIR 1.0 with typed pointers and static ids: pyqir 0.12.9 and 0.10.6, llvm-as 18, qir-runner 0.9.7 and QDK 1.34 read it; QIR 2 tools read v1, not the reverse ([README][readme]).
- Four blocks ([BP][bp212]): `entry`, `body` (gates, comments), `measurements` (`mz` only, [BP][bp257]), `output` (`array_record_output` with label `c`, then one `result_record_output` per clbit, labels `c0`, `c1`, ..., [BP][bp314]); attributes and module flags of [BP][bp404] and [BP][bp462].
- Gate set `x y z h s sdg t tdg rx ry rz cx cz swap ccx` (qir-runner, the QDK and `pyqir.qis` have them all; `cx` because the QDK rejects `cnot`). Other gates are rewritten exactly, with their phase: multi-qubit ones by `expand_rule`, plus four one-qubit rules; from 0 calls (`id`) to 13 (`ccz`).
- A function is declared iff called, in a fixed order (initialize, one-qubit gates, `cx cz swap`, `ccx`, `rx ry rz`, `mz`, records).

`qumo convert --to qir` of `h q[0]; cx q[0], q[1]; rz(pi/4) q[1]; c[0] = measure q[0]; c[1] = measure q[1];`, byte for byte (pyqir `verify()`, llvm-as, qir-runner and QDK `run_qir` accept it):

```llvm
%Qubit = type opaque
%Result = type opaque
@0 = internal constant [2 x i8] c"c\00"
@1 = internal constant [3 x i8] c"c0\00"
@2 = internal constant [3 x i8] c"c1\00"

define i64 @ENTRYPOINT__main() #0 {
entry:
  call void @__quantum__rt__initialize(i8* null)
  br label %body
body:
  call void @__quantum__qis__h__body(%Qubit* null)
  call void @__quantum__qis__cx__body(%Qubit* null, %Qubit* inttoptr (i64 1 to %Qubit*))
  call void @__quantum__qis__rz__body(double 0.7853981633974483, %Qubit* inttoptr (i64 1 to %Qubit*))
  br label %measurements
measurements:
  call void @__quantum__qis__mz__body(%Qubit* null, %Result* writeonly null)
  call void @__quantum__qis__mz__body(%Qubit* inttoptr (i64 1 to %Qubit*), %Result* writeonly inttoptr (i64 1 to %Result*))
  br label %output
output:
  call void @__quantum__rt__array_record_output(i64 2, i8* getelementptr inbounds ([2 x i8], [2 x i8]* @0, i64 0, i64 0))
  call void @__quantum__rt__result_record_output(%Result* null, i8* getelementptr inbounds ([3 x i8], [3 x i8]* @1, i64 0, i64 0))
  call void @__quantum__rt__result_record_output(%Result* inttoptr (i64 1 to %Result*), i8* getelementptr inbounds ([3 x i8], [3 x i8]* @2, i64 0, i64 0))
  ret i64 0
}

declare void @__quantum__rt__initialize(i8*)
declare void @__quantum__qis__h__body(%Qubit*)
declare void @__quantum__qis__cx__body(%Qubit*, %Qubit*)
declare void @__quantum__qis__rz__body(double, %Qubit*)
declare void @__quantum__qis__mz__body(%Qubit*, %Result* writeonly) #1
declare void @__quantum__rt__array_record_output(i64, i8*)
declare void @__quantum__rt__result_record_output(%Result*, i8*)

attributes #0 = { "entry_point" "output_labeling_schema"="qumo_v1" "qir_profiles"="base_profile" "required_num_qubits"="2" "required_num_results"="2" }
attributes #1 = { "irreversible" }

!llvm.module.flags = !{!0, !1, !2, !3}
!0 = !{i32 1, !"qir_major_version", i32 1}
!1 = !{i32 7, !"qir_minor_version", i32 0}
!2 = !{i32 1, !"dynamic_qubit_management", i1 false}
!3 = !{i32 1, !"dynamic_result_management", i1 false}
```

*Contract* (the docstring of `qumo/ir/qir.mojo`):

| Topic | Rule |
|---|---|
| Results | the k-th `measure` writes result k; clbit b records the *last* measurement into it. A QUMO bitstring is the output array read right to left (`"001"` is `[One, Zero, Zero]`) |
| Per qubit | resets before first use, gates, at most one `measure`, then only barriers, annotations, noise. Every operand counts, `id` too. Gates on other qubits may follow |
| Comments | global phase plus lowering phases: one comment at the end of `body`, if not 0; one per noise channel, in program order |
| Angles | `String(v)`, with `.0` where LLVM needs it; LLVM's hex form where Mojo 1.2's `String(Float64)` drops a digit (some values in 1e16..1e21: 4.9973449272394984e16 is `0x43663152CB82A09D`). Every literal is the double bit for bit |
| Determinism | only `ops`, `num_qubits`, `num_clbits` and `global_phase` matter, never names; printable ASCII |

*Errors.* They are checked before any text is written; the first failure wins, in this order: `Circuit.validate()` (QM-E001..E003), unbound parameters (QM-E102), register sizes (QM-E592), non-finite global phase (QM-E591), instructions in program order (QM-E590, QM-E591, or QM-E592 at the line past the limit), unwritten clbits (QM-E591), the phase comment past the limit (QM-E592). Messages name the instruction `#i`, its op and the qubit or clbit, and end with a hint. New range `QM-E59x` (owner `qumo.ir.qir`, like QM-E47x in QM-E4xx):

| Code | Condition |
|---|---|
| QM-E590 | an operation on a qubit after its measurement (a second `measure` included), a reset after first use, any classical condition (also in `qir_lower_gate`) |
| QM-E591 | a clbit never written, a measurement outside the register, a NaN or infinite angle or global phase, an opcode with no QIR form |
| QM-E592 | more than 2^20 qubits, more than 2^20 - 2 clbits, or more than 2^20 lines of calls and comments (gates after lowering, measurements, records, noise and phase comments) |
| QM-E593 | internal error: the exporter broke its own line count or size bound |

QM-E585 (a `Program` with runtime control flow) and QM-E913 (unknown `to`) now name QIR. `Circuit.validate()`'s QM-E001..E003 messages gain the catalogue's hint.

*Size.* MCP input is untrusted. Comment lines count toward the 2^20, since a 596-byte file with 6 broadcast noise pragmas otherwise gives a 717 MB module. A module is below 2^20 * 220 bytes + 4 KiB (about 231 MB); the largest the tests build has 182,994,517 bytes; an MCP response holds it twice. The text is allocated once, from a bound summed from the writer's own string pieces (a longer text is QM-E593). Time and memory are linear.

*Acceptance criteria.* In CI (`tests/test_qir_export.mojo`, test_mcp, test_cli_frontdoor, test_program_surfaces):

- [ ] Only `qumo.ir.*` imports; `make check-neutrality`.
- [ ] Every opcode's lowering keeps the state, phase included (1e-12); the 15 QIS gates equal their Q# definitions.
- [ ] A Base Profile scanner written from the spec accepts every module (also with 120 clbits); the parsed calls, simulated, give the original state.
- [ ] `x q0; x q1; c2 = measure q0; c0 = measure q1; c1 = measure q2` records results `[1, 2, 0]`; the example above byte for byte.
- [ ] Angle literals exact for 110,010 bit patterns (10,000 of them in 2^53..2^70, where hex is needed).
- [ ] Each error raises its code and hint, at every operand position, first failure first; hostile names change no byte.
- [ ] Limits exact at the boundary for gates, lowered `ccz`, measurements, noise and the phase comment; `Int.MAX` clbits is QM-E592, not a crash.
- [ ] MCP and CLI equal `to_qir`; a `while` program is QM-E585; docs/ERRORS.md regenerated.

Outside CI (`bench/crosscheck/qir.py`, pinned pyqir 0.12.9, qirrunner 0.9.7, qdk 1.34.0; `bench/qir_perf.py`):

- [ ] pyqir `verify()`s every module and reads back angles bit for bit; llvm-as too.
- [ ] qir-runner's state per opcode equals QUMO's up to global phase (1e-12).
- [ ] qir-runner and QDK `run_qir` counts agree with `qumo run` (chi-square, p > 0.01/18); a control with two records swapped is rejected.
- [ ] Scaling: the per-gate time of `--to qir` at the larger size within 2x of that at the smaller size (native mix: 10^6 against 10^5 gates; lowered mix: 10^5 against 10^4, since 10^6 lowered gates would pass the 2^20-line limit).
- [ ] Against `--to qasm3`, per gate: within 2x on the native mix (one call per gate). On the lowered mix (3 to 13 calls per gate, 6.15 on average) the ratio is reported, not bounded (see #113).

**Notes**

Decisions taken (the maintainer may override):

| Question | Decision | Because |
|---|---|---|
| Error codes | new range QM-E59x | 590-599 are free |
| 2^20-line limit | in the library, like QM-E506 | every caller gets it, not only MCP |
| Unwritten clbit | QM-E591 | undefined in the Base Profile; QDK `run_qir` silently reads it as `Zero` (the QDK's OpenQASM compiler rejects such a bit) |
| Natives `rxx ryy rzz sx cy`; QIR 2.0 | later options | `pyqir.qis` lacks them; every consumer tried reads v1 |

Open questions:

1. An MCP response at the limit is about 370 MB (bound: about 470 MB; about 830 MiB server peak), documented. Acceptable until a per-request output cap exists, or cap first?
2. Not tried: Azure Quantum and hardware (no account). The QDK's own Base Profile output calls `__quantum__qis__m__body` and `__quantum__rt__tuple_record_output`, which a target may expect. Can someone with a workspace submit the example to a Base Profile target?

Follow-ups (most are collected in #114):

- QIR: the Adaptive Profile (`read_result`, `br`, [AP §3][ap97]; `Program` loops need `backwards_branching`, [AP §7][ap256]); `QirOptions`; Python `Circuit.to_qir()`; the qBraid plugin sending this output to `qir-sv`.
- Cost: the CLI peaks at about 2.5 times the module; an MCP response holds it twice (and has no output cap); `ccz` as `h; ccx; h` in `expand_rule` (13 calls become 3).
- Shared with other targets: parameter names reach error hints verbatim (QM-E102); no structured warning for dropped noise and phase; the parser's QM-E506 budget (8,000,000 items plus the source length) lets 596 bytes become 6,291,456 instructions, about 2 GiB; `to_qasm` and circuit JSON lose the same doubles that need hex here.

QIR is an open QIR Alliance specification, not a vendor format; `qumo/` imports nothing from `plugins/hardware`.

_Edited 2026-12-07: the last performance criterion read as a bound on `--to qir` against `--to qasm3`; it now states the scaling bound that was meant, and bounds the ratio to `--to qasm3` for native gates only. The first bullet under "What do you do today instead?" now covers every non-zero whole-number angle and links #115. The follow-ups link #114, and the parser sentence is corrected. See the comments._

[spec]: https://github.com/qir-alliance/qir-spec/tree/1.0/specification
[readme]: https://github.com/qir-alliance/qir-spec/blob/b1dd5bef0c4e0a6b987c86e67291ca9848b2ae7c/specification/README.md#L62-L81
[bp212]: https://github.com/qir-alliance/qir-spec/blob/1.0/specification/profiles/Base_Profile.md#L212-L255
[bp257]: https://github.com/qir-alliance/qir-spec/blob/1.0/specification/profiles/Base_Profile.md#L257-L276
[bp314]: https://github.com/qir-alliance/qir-spec/blob/1.0/specification/profiles/Base_Profile.md#L314-L336
[bp404]: https://github.com/qir-alliance/qir-spec/blob/1.0/specification/profiles/Base_Profile.md#L404-L460
[bp462]: https://github.com/qir-alliance/qir-spec/blob/1.0/specification/profiles/Base_Profile.md#L462-L515
[ap97]: https://github.com/qir-alliance/qir-spec/blob/1.0/specification/profiles/Adaptive_Profile.md#L97-L166
[ap256]: https://github.com/qir-alliance/qir-spec/blob/1.0/specification/profiles/Adaptive_Profile.md#L256-L320
[qdk]: https://pypi.org/project/qdk/1.34.0/
[qiskitqir]: https://pypi.org/project/qiskit-qir/0.5.0/
[qbraidqir]: https://pypi.org/project/qbraid-qir/
