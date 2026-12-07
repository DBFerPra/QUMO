<!-- claude-projects-attribution: {"github_login":"DBFerPra"} -->
_Requested by **Diego** · [project thread](https://claude.ai/code/project/chan_01DgF35A4wg5SqzJagS5cJzq?thread=cmsg_01DgF35A4wg5SqzJagS5cJzqF9R9HqTmvnCC1afjYsQ5Tb)_

Closes #115

`to_qasm` and `to_qasm2` now write a whole-number angle with a decimal point: `rx(1.0)`, `cp(2.0)`, `rz(-3.0)`, `U(1.0, 0, 3.0)`, `gphase(1.0)`, and in OpenQASM 2 `u3(1.0,0,3.0)` and `cu1(2.0)`. The casting table of the OpenQASM 3 specification allows float to angle but not int to angle, and qdk 1.34 rejected the old output (`rx(1)`) with `CannotCast`. It compiles the new output.

## What changed

One commit, `8a8e5bf`, on `sota` 7756ea7.

- `qumo/ir/qasm_emit.mojo`: new `format_angle_literal(v)`. It returns the text of `format_angle(v)`, with `.0` added when that text is a bare integer other than `0`. It is used only where an angle literal is written:
  - the literal arguments of the gate line, for every gate with parameters (`rx ry rz p U cp crx cry crz rxx ryy rzz`). The program writer uses the same line for every block, so gates inside loops and unrolled `for` loops are covered too;
  - `gphase`, in both the circuit writer and the program writer.

  `qumo/ir/qasm.mojo` re-exports it.
- `qumo/ir/qasm2.mojo`: `qasm2_real` calls it, so the OpenQASM 2 gate arguments (`u3`, `u1`, `cu1`, `rx`, ...) get the same form. `qasm2_real` also writes the two comments of the OpenQASM 2 output, so they read `// global phase 1.0` and `// noise channel not exported: x_error(1.0)`.
- Tests: new `tests/test_qasm_angle_literals.mojo`. In `tests/test_qasm2_export.mojo`, `qasm2_real(2.0)` is now expected to be `"2.0"` (was `"2"`). That is the only existing expectation that changes. No golden entry changes, because no golden source has a whole-number angle other than 0; the new test pins the exact text instead.
- `CHANGELOG.md`: one line under Unreleased, Fixed.

These keep their text, on purpose:

- `0` (`rx(0)`, `U(pi, 0, pi)`). The QDK accepts it, and the specification's own gate examples write it. Writing `0.0` would change every `U(θ, 0, λ)`. If you prefer one rule for all whole numbers, it is a one-line change, plus the tests and golden entries it moves.
- `pi` forms, other decimals, exponents (`1e+16`, `2000000.0`) and `inf`.
- Coefficients and offsets of symbolic parameters (`rx(2*theta + 1)`). Parameters are `input float[64]`, so the expression is a float, and the QDK accepts it (checked).
- Numbers in `#pragma qumo` noise lines (`x_error(1)`, `pauli_channel_1(1, 0, 0)`, `correlated_error(1)`). A probability is not an angle, and the QDK refuses every pragma line whatever the number ("pragma statement: are not supported").
- `format_angle` and `format_param`, and so circuit JSON (its `expr` uses `format_param`).
- An `int` variable as a gate argument (`int[32] n; ... rx(n)`) is written as the source has it. The QDK rejects it, in the source as well. It is not a literal, so this PR does not touch it.

## How it was checked

On the tree of `8a8e5bf`, Linux x86-64, Mojo 1.2.0. (The runs were made with the commit on `sota` 7f97a90, which has the same tree as 7756ea7.)

| Command | Result |
|---|---|
| `.venv/bin/mojo run -I . tests/test_qasm_angle_literals.mojo` | before the fix (the test alone on `sota`): fails at `rx(1) q[0];`, where it expects `rx(1.0) q[0];`. 6 of its 8 test functions fail; the 2 that pin the unchanged forms pass. After the fix: `test_qasm_angle_literals OK` |
| the same test against 6 mutants of the fix (`gphase` in either writer left as it was, noise probabilities through the helper, `0` written `0.0`, `qasm2_real` left as it was, a numeric test that writes `inf.0`) | fails on each |
| `.venv/bin/mojo run -I . tests/<f>.mojo` for the 21 test files that use `to_qasm`, `to_qasm2`, `qumo_convert` or the angle formatters, plus test_json | 22/22 OK, among them test_qasm2_export, test_qasm, test_golden (manifest unchanged), test_program_qasm, test_program_surfaces, test_cli_frontdoor and test_mcp (docs/ERRORS.md and docs/PASSES.md unchanged) |
| `make check-neutrality` | `check-neutrality: OK` |
| `python3 examples/run_examples.py --only <f>` for the fast-tier examples that print or compare OpenQASM (`foundations/ir_only`, `control_flow/repeat_until_success`, `heterogeneous/orchestrate_cpu_gpu_qpu`), then `--check-index` | 3 PASS, `index OK` |
| `make test` | exit 0 in 52 min: 86 test files PASS, 0 FAIL (the 3 GPU files are not part of it), `check-neutrality` and `check-independence` OK, the 20 RL tests PASS |

The test covers:

- the forms in the issue: `rx(1)`, `cp(2)`, `rz(-3)`, `cry(1)`;
- `gphase(1)`, `U(1, 0, 3)` and `u3(1, 0, 0)`;
- every gate with parameters at 7 whole values, ±1e6 included, in OpenQASM 3 and 2. A scan of the output finds no bare non-zero integer argument, the values read back bit for bit, and `to_qasm(parse_qasm(x))` and `to_qasm2(parse_qasm(x))` are fixed points;
- the OpenQASM 2 text;
- `0`, `pi` forms, decimals, exponents and `inf`, unchanged;
- symbolic parameters, noise pragmas and the JSON `expr`, unchanged;
- the program writer: `gphase`, a gate inside `while` and an unrolled `for`, with the fixed point.

### QDK (outside CI)

qdk 1.34.0, `qdk.openqasm.compile`, on the output of `qumo convert f.qasm --to qasm3` and `--to qasm2`, built from `sota` and from this branch. File A has `gphase(1.0); rx(1.0) q[0]; rz(-2.0) q[1]; cp(2.0) q[0], q[1]; cry(1.0) q[0], q[1]; u(1.0, 0.0, 3.0) q[1]; rx(0.0) q[0];`. File B has every gate with parameters at whole angles (`gphase rx ry rz p U u3 cp crx cry crz rxx ryy rzz`), plus `0`, `pi/2`, `-3*pi/4`, `2*pi`, `0.5` and `2000000.0`.

| Output | `sota` | this branch |
|---|---|---|
| A, `--to qasm3` | rejected, 7 x CannotCast | compiles |
| A, `--to qasm2` | rejected, 6 x CannotCast | compiles |
| B, `--to qasm3` | rejected, 15 x CannotCast | compiles |
| B, `--to qasm2` | rejected, 14 x CannotCast | compiles |
| `input float[64] theta; rx(2*theta + 1) ...; rz(theta - 1) ...; rx(1.0) ...`, `--to qasm3` (read with `import_openqasm` as an operation, because `compile()` refuses unbound inputs) | rejected, 1 x CannotCast (`rx(1)`) | accepted |
| a program (`float v; rx(2*v + 1)`, `rx(1.0)`, a `while` with `rz(-2.0)` inside), `--to qasm3` | rejected, 2 x CannotCast | accepted by `import_openqasm`. `compile()` then refuses the `while` on a measurement (UseOfDynamicArray), a limit of its default target profile, not of the angles |

CannotCast is `Qdk.Qasm.Lowerer.CannotCast`, "cannot cast expression of type const int to type angle". File A after the fix:

```
gphase(1.0);
rx(1.0) q[0];
rz(-2.0) q[1];
cp(2.0) q[0], q[1];
cry(1.0) q[0], q[1];
U(1.0, 0, 3.0) q[1];
rx(0) q[0];
```

In OpenQASM 2: `rx(1.0) q[0]; rz(-2.0) q[1]; cu1(2.0) q[0],q[1]; cry(1.0) q[0],q[1]; u3(1.0,0,3.0) q[1]; rx(0) q[0];`

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_011izveQz2JL1z2sotBn4t3o
