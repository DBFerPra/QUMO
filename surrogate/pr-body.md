<!-- claude-projects-attribution: {"github_login":"DBFerPra"} -->
_Requested by **Diego** · [project thread](https://claude.ai/code/project/chan_01DgF35A4wg5SqzJagS5cJzq?thread=cmsg_01DgF35A4wg5SqzJagS5cJzqGtdNUSxtZAnEyK5QU6xHHE)_

Every text argument of the Python extension goes through `_py_str` (`python/qumo_py.mojo`), which calls the Mojo standard library's `String(py=x)`. On a `str` that holds a lone surrogate (U+D800 to U+DFFF), CPython has no UTF-8 for it, `PyUnicode_AsUTF8AndSize` fails, and Mojo calls `abort()`: the interpreter dies with SIGILL (exit 132) instead of raising. Python makes a lone surrogate of each byte that `errors="surrogateescape"` cannot decode (`os.fsdecode`, `os.listdir`, `sys.argv`, `os.environ`), so a file name or a comment that is not UTF-8 is enough. With this PR such an argument raises QM-E913 with the code point and its index, and `import qumo` with such a byte in `PYTHONPATH` works.

This follows up the last item under "Out of scope" in #189, which found the abort through `qumo.from_stim` and left it to the extension's string conversion.

One commit, 6a2f181a, on `main` eee4a956 (Mojo 1.3.0 / MAX 26.8.0). Five files: `python/qumo_py.mojo`, `python/qumo/circuit.py`, `python/tests/test_errors.py`, `docs/guides/python.md`, `CHANGELOG.md`. No new error code (QM-E913 is "Invalid argument value", the code of the NUL rule), so `docs/reference/errors.md` does not change.

## Reproduction

`pyqumo` 0.7.3 from PyPI, Python 3.12.3, Linux x86-64. `S = "\udc80"`, what `errors="surrogateescape"` makes of the byte 0x80:

| Input | Exit code | Output |
|---|---|---|
| `qumo.from_stim("H 0  # " + S + "\nM 0\n")` | 132 (SIGILL) | ``ABORT: Mojo/stdlib/std/python/_cpython.mojo:3412:37: `Optional.value()` called on empty `Optional`. ...`` |
| `qumo.load("OPENQASM 3.0;\nqubit[1] q;\nh q[0]; // " + S + "\n")` | 132 | same |
| `qumo.Circuit(1).rx("t" + S, 0).native` | 132 | same |
| `PYTHONPATH=$'/nonexistent/caf\xe9' python -c "import qumo"` | 132 | same, while the module initialises |

On `main` eee4a956 (version 0.8.0, built with `make py`, Mojo 1.3.0, run on 2026-12-29) the same four inputs give the same abort, now at `_cpython.mojo:3337:37`. So does `qumo.load(path)` on a real file whose name is the bytes `caf\xe9.qasm`, as a `str` from `os.fsdecode` or as a `pathlib.Path`. With this PR the three calls and the file raise QM-E913, and the import works.

A probe of 40 cases, one interpreter per case, aborted in 32 of them on `main` fe8513c (Mojo 1.2.0, 2026-12-22). It was not re-run on eee4a956.

- **Package:** `load` (text, `str` path, `Path`), `from_stim`, `Circuit.rx(name, ...)` and `Circuit.parameter(name)` followed by `.native`, `kraus1` channel name, `depth_of`, `sample(device=)` and `sample(precision=)`, `expectation` with a string and with `(label, coeff)` pairs, `transpile` with a target and with a basis list, `qec.memory_experiment(code=)` and `(decoder=)`, `vqe(method=)`, `hardware_efficient_ansatz(entanglement=)`, `draw(style=)`.
- **`qumo.native`:** `parse_dem`, `from_stim` (also with a high surrogate, U+D800), `load_program`, `program_from_json`, `sample_program(method=)`, `inject_noise`, `mitigate_m3` (a counts key), `hamiltonian_circuit`, `load_qasm_file`, and `load_qasm` given a `collections.UserString`, a `str` subclass or an object whose `__str__` returns a surrogate (`String(py=)` converts `str(x)`).
- **A keyword argument name:** `qumo.native.sample_program(..., **{S: 1})` (still aborts with this PR, see "Out of scope").

The 8 that did not abort either check the text in Python first (`count_gate`, `bind`), never reach `String(py=)` (`type("\udc80", (), {})` is refused by CPython), or are valid non-ASCII text.

## What changed

- **`_refuse_lone_surrogate(x)`, called first in `_py_str`.** It takes `str(x)` once, as an exact `str` (`str.__str__` of it: an exact `str` comes back as it is, a subclass as an exact copy), checks it with `str`'s own methods (`str.isascii`, `str.encode`), and returns it; `_py_str` converts that same object, so the text checked is the text converted and `str()` runs once, as on `main`. ASCII text returns after `isascii()`, which is O(1) in CPython. Other text is encoded to UTF-8 once. If that fails, a regex finds the first surrogate, and the error names it:
  `QM-E913: a string argument holds a lone surrogate (U+DC80 at index 7), which has no UTF-8 form. Hint: remove it; os.fsdecode, os.listdir and sys.argv turn each byte that is not UTF-8 into one (errors='surrogateescape'), so decode such bytes with errors='replace', or rename a file whose name is not UTF-8.`
  The index counts code points in the `str`. The text has no UTF-8 form, so it has no byte offset either; the NUL message says "byte", this one says "index". The message echoes no input, and the hint is fixed ASCII with no `: ` or ` Hint: ` in it (the rules of `docs/reference/errors.md`). If the encode fails for another reason (a `MemoryError`), the regex finds no surrogate and the caught error is raised again unchanged. One call in `_py_str` covers its 64 call sites. The lines `var s = String(py=x)` and `var at = s.find("\x00").or_else(-1)` after it are unchanged.
- **Restoring the environment at import.** `_restore_host_environment` puts back `PYTHONEXECUTABLE`, `PYTHONPATH`, `PYTHONHOME` and `MOJO_PYTHON_LIBRARY` after the Mojo runtime has changed them. It converted each value with `_py_str` and wrote it with Mojo's `setenv`. It now calls `os.putenv(key, os.environ[key])`, which writes the bytes `os.environ` decoded, including those that are not UTF-8. The check alone is not enough here. With the check but the old `setenv` line (a build of the check alone, run with `PYTHONPATH=<checkout>/python:/nonexistent/caf\xe9`, on fe8513c with Mojo 1.2.0, before #206), the QM-E913 left the loop early, the `try/except: pass` around it kept the import alive, and a child process inherited the Mojo runtime's values:

  ```
  main             : exit -4, the ABORT above
  check alone      : exit 0, child sees PYTHONPATH b':<checkout>/python:/nonexistent/caf\xe9', MOJO_PYTHON_LIBRARY b'/usr/local/lib/libpython3.13.so.1.0'
  this PR          : exit 0, child sees PYTHONPATH b'<checkout>/python:/nonexistent/caf\xe9', MOJO_PYTHON_LIBRARY None
  ```

  The leading `:` puts the current directory on the child's `sys.path`, and the leaked `MOJO_PYTHON_LIBRARY` is a 3.13 libpython under a 3.12 interpreter. Preventing exactly that is why the restore exists. With a valid UTF-8 value (`/nonexistent/café`), the child gets the same bytes on `main` and with this PR (`caf\xc3\xa9`). `setenv` is no longer imported.
- **Parameter names are checked by the call that names them.** `Circuit` sends new parameter names to the extension only at the next flush, and `_flush` takes the pending gates off before it calls `extend_packed`. So a name the extension refused (a NUL on `main`) was reported later, and catching that error left a broken circuit. On `main` eee4a956, after `c = qumo.Circuit(1).h(0); c.rx("t\x00", 0)` and a caught QM-E913 from `c.native`, `h(0)` and the `rx` are gone, `parameter_names` still lists the bad name, and the next new parameter fails with `extend_packed() operation 0 uses parameter 1 but the circuit declares 1`. `Circuit._declare`, which every new name goes through (gate methods with a name or a `Parameter`, `parameter()`, `parameters()`), now refuses a NUL and a lone surrogate before it records the name, in the same place as the empty-name check:
  - `a parameter name holds a NUL character (at index 1)`, with the extension's NUL hint;
  - `a parameter name holds a lone surrogate (U+DC80 at index 1), which has no UTF-8 form`, with the hint above.

  Both are `QumoError` with QM-E913 and do not echo the name. The circuit is as it was before the call, which is what `docs/guides/python.md` promises for builder mistakes. The check costs only on a new name.
- **Docs.** `docs/guides/python.md`, "Errors", gets one bullet: a `str` argument with a NUL or a lone surrogate raises QM-E913 before it is used, with where lone surrogates come from. CHANGELOG, "Unreleased" / "Fixed", gets one entry.

## Behaviour changes

- **Was SIGILL, now an error.** Every text argument above raises QM-E913. Through `qumo.*` it is a `qumo.QumoError` (`e.code == "QM-E913"`, `e.message` and `e.hint` as above). Through `qumo.native.*` it is a bare `Exception` with the same text, which `qumo.errors.from_native` converts, as for every other native error.
- **Was SIGILL, now works.** `import qumo` with a byte that is not UTF-8 in one of the four variables. Child processes get the original bytes. Under a locale that is not UTF-8, `os.putenv` also writes the bytes `os.environ` decoded rather than `main`'s UTF-8 re-encoding of a non-ASCII value.
- **Was a deferred error, now raised by the call.** A new parameter name with a NUL is refused by `rx()`, `parameter()` and the other gate methods instead of the next `.native` / `qumo.sample()`. The code (QM-E913) and the hint are the same. The message changes from `a string argument holds a NUL character (at byte 1).` to `a parameter name holds a NUL character (at index 1)`.
- **Out of memory, in one narrow case.** If the check's own extra encode is what runs out of memory, the call raises `Exception('')` (the caught `MemoryError` raised again, as an `Exception` with its empty text), where `main` aborted in the conversion. This was checked on fe8513c with Mojo 1.2.0, by lowering `RLIMIT_AS` just above the current size plus one copy of 300 MB of `é` and passing it to `count_gate`. With more memory the check passes and the conversion itself runs out: that aborts on `main` and with this PR alike.
- **Unchanged.** Valid non-ASCII text (`café`, emoji, `θ` as a parameter name), and every case of the 40-case probe that did not abort on `main` (identical output, on fe8513c). A NUL in any other argument still gets the extension's own message.

## Cost

The check adds a few Python-level calls (`str()`, `str.__str__`, `str.isascii`) to every text argument, and one UTF-8 encode, with a temporary `bytes` the size of the text, to non-ASCII text.

These timings were measured on 2026-12-22 with Mojo 1.2.0: `main` fe8513c against this change on fe8513c (77665d3), on the same machine and run alternately. They were not re-run on eee4a956 or with Mojo 1.3.0. The rebase did not change the lines this commit adds or removes, only their context and the doc path.

| Call | `main` | This PR | Change |
|---|---|---|---|
| `count_gate("cx")`, best of 5 × 200,000 | 187 ns | 1424 ns | about +1.2 µs per text argument |
| `count_gate("c\u00e9")`, best of 5 × 200,000 | 310 ns | 2030 ns | about +1.7 µs |
| `count_gate` on 100 MB of ASCII, best of 3 | 22 ms | 22 ms | none (`isascii` is O(1)) |
| `count_gate` on 100 MB with `é`, best of 3 | 180 ms | 283 ms | +57% (the second encode) |
| `count_gate` on 100 MB with emoji, best of 3 | 299 ms | 546 ms | +83% |
| `load_qasm`, 10 MB with `é`, best of 3 | 254 ms | 262 ms | +3% |
| `load_qasm`, 10 MB ASCII, best of 3 | 477 ms | 478 ms | none |
| `mitigate_m3`, 65,536 keys, best of 3 | 6552 ms | 6354 ms | within noise |
| `Circuit.rx` with a new ASCII name, per call | 970 ns | 1061 ns | about +0.1 µs, once per new name |
| `Circuit.rx` with a new Greek name, per call | 890 ns | 1113 ns | about +0.2 µs, once per new name |

So the cost is about a microsecond per text argument, which matters only for a call that does almost nothing, plus one more encode of non-ASCII text, which is a few percent of a real `load_qasm`.

Cheaper checks that were rejected:

- Calling `x.isascii()` directly saves about 0.5 µs, but it no longer checks what `String(py=)` converts: a subclass whose `__str__` returns a surrogate would still abort.
- Reusing `PyUnicode_AsUTF8AndSize`'s cached UTF-8 would avoid the second encode, but the standard library exposes only the wrapper that aborts.

How it was measured: Mojo 1.2.0 (2016d0cd), Python 3.12.3, Intel Xeon @ 2.10GHz with 4 vCPUs, Ubuntu 24.04.5. The load average was 0.45 to 1.7 and nothing else was building. Each build was made with `make py` and chosen with `QUMO_PY_PATH`. Each big string is a fresh object for each repetition, so no cached UTF-8 is reused. The `rx` rows run each tree's own `python/` with its own build, and they are noisy; timed alone with `timeit`, the new name checks cost about 0.1 µs for `"t123"` and 0.2 µs for `"\u03b8123"`.

<details><summary><code>bench.py &lt;checkout&gt; &lt;case&gt;</code></summary>

```python
import sys, time
sys.path.insert(0, sys.argv[1] + "/python")
import qumo
nat = qumo.Circuit(2).h(0).cx(0, 1).native
case = sys.argv[2]
if case == "small":
    best = 1e9
    for _ in range(5):
        t = time.perf_counter()
        for _ in range(200_000):
            nat.count_gate("cx")
        best = min(best, (time.perf_counter() - t) / 200_000 * 1e9)
    print(f"{best:.0f} ns/call (best of 5)")
elif case == "small_nonascii":
    best = 1e9
    for _ in range(5):
        t = time.perf_counter()
        for _ in range(200_000):
            nat.count_gate("c\u00e9")
        best = min(best, (time.perf_counter() - t) / 200_000 * 1e9)
    print(f"{best:.0f} ns/call (best of 5)")
elif case.startswith("big_"):
    unit = {"big_ascii": "h q[0];\n", "big_latin1": "h q[0]; // caf\u00e9\n", "big_emoji": "h q[0]; // \U0001F389\n"}[case]
    s = unit * (100_000_000 // len(unit))
    best = 1e9
    for _ in range(3):
        s2 = s[:-1] + s[-1]   # fresh object each time: no cached UTF-8
        t = time.perf_counter(); nat.count_gate(s2); best = min(best, time.perf_counter() - t)
    print(f"{best*1e3:.0f} ms (best of 3)")
elif case.startswith("load_"):
    body = "h q[0]; // caf\u00e9\n" if case == "load_latin1" else "h q[0];\n"
    text = "OPENQASM 3.0;\nqubit[1] q;\n" + body * (10_000_000 // len(body))
    best = 1e9
    for _ in range(3):
        t2 = text[:-1] + text[-1]
        t = time.perf_counter(); c = qumo.native.load_qasm(t2); best = min(best, time.perf_counter() - t)
    print(f"{best*1e3:.0f} ms (best of 3), {c.num_ops()} ops")
elif case.startswith("m3"):
    n = 16
    counts = {format(i, "016b"): 1 for i in range(2**n)}
    best = 1e9
    for _ in range(3):
        t = time.perf_counter(); qumo.native.mitigate_m3(counts, [0.01]*n, [0.01]*n, 1); best = min(best, time.perf_counter() - t)
    print(f"{best*1e3:.1f} ms (best of 3), 65536 keys")
```

`bench_declare.py <python dir> ascii|greek`:

```python
import sys, time
sys.path.insert(0, sys.argv[1])
import qumo
names = [("t%d" if sys.argv[2] == "ascii" else "\u03b8%d") % i for i in range(100_000)]
c = qumo.Circuit(1)
t = time.perf_counter()
for n in names:
    c.rx(n, 0)
print(f"{(time.perf_counter() - t) / len(names) * 1e9:.0f} ns per rx with a new name")
```
</details>

## How it was checked

On this commit, 6a2f181a on eee4a956, with Mojo 1.3.0 (421b1046) / MAX 26.8.0, Linux x86-64 and Python 3.12.3, on 2026-12-29:

- **`make py` and `make cli`:** OK.
- **The new tests catch the bug.** Four tests in `python/tests/test_errors.py`:
  - `test_lone_surrogate_in_an_argument_is_an_error` runs 20 cases in one child interpreter, so an abort fails the test and not pytest. The cases are public entry points and `qumo.native` functions, among them a `UserString`, a `str` subclass, an object whose `__str__` returns a surrogate, a high surrogate, a counts key, a parameter name sent straight to `extend_packed`, and `qumo.load(path)` on a real file whose name is not UTF-8. That last case skips itself where the file system refuses such a name.
  - `test_parameter_name_is_checked_by_the_call_that_names_it` covers NUL and a surrogate through `rx`, `parameter`, `rz(2 * Parameter(...))` and `u`. It checks that the circuit is unchanged afterwards and still takes new parameters. It touches `.native` only after every call has raised, so a regression cannot abort pytest.
  - `test_import_with_a_pythonpath_that_is_not_utf8` checks that a grandchild process gets the original `PYTHONPATH` bytes.
  - `test_text_that_is_not_ascii_still_works` checks valid non-ASCII text, and a NUL after non-ASCII text.

  Command: `PYTHONPATH=python $PY -m pytest -q python/tests/test_errors.py -k "surrogate or pythonpath or not_ascii or parameter_name_is_checked"` (the selection also picks up the existing `test_stim_text_that_is_not_ascii_is_an_error`).
  - With `main`'s `python/qumo` and `main`'s 1.3 build (eee4a956, this commit's test file copied in): 3 failed, 2 passed. The three are the surrogate-argument test, the parameter-name test and the import test.
  - With this commit's `python/qumo` and `main`'s build: 2 failed, 3 passed. The parameter test passes, and the two child-process tests still fail, so each half of the fix is tested.
  - With this commit: 5 passed.
- **The Python suite**, `PYTHONPATH=python $PY -m pytest -q python/tests`: 164 passed, none skipped, 4 of them new.
- **`.venv/bin/mojo run -I . tests/test_mcp.mojo`** (it scans `python/*.mojo` for QM codes): OK.
- **Lint.** CI's ruff step, `uvx ruff@0.17.6 check --select E9,F63,F7,F82 python plugins/hardware agents/qumo_agents agents/tests examples bench`: `All checks passed!`.
- **`git diff --check`:** clean. **`make check-docs`:** PASS (1451 links in 137 files, 0 broken). **`make check-layering`:** OK.

Run on the earlier commits only, on fe8513c and bacc7be with Mojo 1.2.0 (2026-12-22 and 2026-12-23), and not re-run on eee4a956:

- **The 40-case probe, one interpreter per case.** `main`: 32 SIGILL, 8 exit 0. This PR: 39 exit 0, and every surrogate case gives QM-E913; the one SIGILL left is the keyword argument name. The 8 cases that exit 0 on `main` give identical output with this PR.
- **A second, 51-case probe written during review**, adding subclasses and objects whose `__str__` changes between calls or raises. With this PR every case exits 0 except two that are out of scope (below): an object whose `__str__` raises an exception whose text holds a surrogate, and a keyword argument name with a surrogate. An object whose `__str__` returns ASCII the first time and a surrogate the second loads, as on `main`, because `str()` runs once and the same object is checked and converted.
- **Callers of `qumo_py` in the plugins and examples:** `PYTHONPATH=build:plugins/hardware $PY -m pytest -q -rfE plugins/hardware/tests examples/heterogeneous examples/test_run_examples.py` gave 311 passed, 117 failed, 73 errors, 107 skipped on fe8513c. The 190 failed or erroring tests were the same set as with `main`'s build. They come from that environment: `qumo_hw_py.so` was not built (`QM-E950`), and scipy and the vendor SDKs were not installed.

## Not run, and why

- **macOS.** CI's `checks` job runs `make test-python` on macos-15 as well as ubuntu-latest, and everything here ran on Linux x86-64 only, so CI will be the first macOS run of these tests.
  - `test_import_with_a_pythonpath_that_is_not_utf8` depends on how the Mojo runtime on macOS treats a `PYTHONPATH` that is not UTF-8. If that test fails there, it needs a `sys.platform` guard.
  - The case for a file name that is not UTF-8 skips itself on APFS, which refuses such names.
- **`make test` and `make examples`.** No file under `qumo/`, `cli/` or `examples/` changes, and `make test` neither builds nor loads `qumo_py`. The one Mojo test that reads `python/qumo_py.mojo`, `tests/test_mcp.mojo`, was run. The pull-request CI runs the Mojo shards anyway, on ubuntu-latest.
- **`make test-py`.** It needs `make py-hw` and `make setup-py`, which need the vendor SDKs. Neither is set up here; the plugin and examples comparison above, on fe8513c, stands in for it.
- **On eee4a956:** the two probes, the plugin and examples comparison, and the timings. They were run on fe8513c and bacc7be with Mojo 1.2.0 (above).

## Rebase and merges

- **Rebased onto `main` eee4a956** (2026-12-28, version 0.8.0), which has #197 (Mojo 1.3.0 / MAX 26.8.0), #206 (libpython for the Mojo runtime), #207 to #211 and the docs move of #225. The only conflict was in `CHANGELOG.md`; both bullets are kept. This entry is the second bullet under "Unreleased" / "Fixed", after the one for the native agent harness, because the open #242 adds a bullet in first place. `python/qumo_py.mojo` applied without conflict: `_py_str` is the check, then `String(py=x)`, then #197's `s.find("\x00").or_else(-1)`. The docs bullet now goes to `docs/guides/python.md` (was `docs/PYTHON.md`).
- **#206** writes `MOJO_PYTHON_LIBRARY` into `os.environ` before the load, and the restore puts that value back with `os.putenv`. `test_import_with_a_pythonpath_that_is_not_utf8` passes on this commit.
- **Merges**, checked with `git merge-tree --write-tree` on 2026-12-29: no conflict with the open #236 and #242, nor with the sibling branches `fix/non-finite-angles` (b6cbf020), `fix/python-hint-62-clbits` (3af88f10) and `feat/qir-ccz-three-calls` (3bc2e9c7). Each pair of the four branches merges cleanly.

## Out of scope (follow-ups)

- **Keyword argument names.** A surrogate in a keyword argument name, `qumo.native.f(**{"\udc80": 1})`, still aborts. The Mojo standard library converts the names before QUMO's code runs. The `qumo` wrappers use fixed keyword names, so `qumo.*` cannot reach this.
- **Exception text.** A Python exception whose text holds a surrogate still aborts: a `__str__` that raises `ValueError("bad \udc80")` while the extension converts the object. The standard library converts the exception text the same way. Built-in exceptions use `repr` for the input and are safe.

  Both cases above belong to Modular: `String(py=)` and the conversions of keyword names and of exception text abort on a `str` that `PyUnicode_AsUTF8AndSize` refuses, where they could raise.
- **`plugins/hardware/native/qumo_hw_py.mojo`** also uses `String(py=`. It is the separate vendor extension, and the NUL rule has the same exception there.
- **`depth_of([...])`** turns QM-E913 from a list item into QM-E911 ("takes a gate name or a list ... got list"), because its `except:` catches everything, the same as for a NUL. The fix is to re-raise `QM-` errors there, as `_pauli` does.
- **Python-built errors quote a surrogate unescaped.** `count_gate`, `bind`, `sample(method=)` and `load()`'s file-not-found error put the surrogate in the message as it is, because `escape_text` does not cover category Cs. `print(e)` to a strict UTF-8 stdout then raises `UnicodeEncodeError`; tracebacks are fine.
- **Opening a file whose name is not UTF-8** would need bytes paths in Mojo's file API. The hint says to rename the file.
- **`Circuit.u(theta, phi, lam)`** declares a new valid name in `theta` before a bad `phi` or `lam` is refused, so the name stays in `parameter_names` without a gate. This already happens on `main` with an empty name. `fix/non-finite-angles` makes `u()` take back the names it declared when a later angle is refused: on the merge of the two branches, `u("a", bad, 0.0, 0)` leaves no name declared for a lone surrogate, a NUL or a NaN in `bad` (Python side, checked on 2026-12-29).
- **`Circuit._flush`** still takes the pending gates off before `extend_packed`, and its parameter-only branch still raises a bare `Exception`. With the names checked in `_declare`, a refused name can reach it only through a `str` subclass whose `__str__` differs from its content.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_011izveTVTu4nfUTysjcrD7M
