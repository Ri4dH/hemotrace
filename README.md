# hemotrace

**Your tests passed an hour ago. Now they fail. hemotrace tells you why.**

It remembers each passing run. When the command goes red, it re-runs it with
parts of what changed until it can name the culprit: a line of code, an
environment variable, a Python package version, or a combination of them.

```console
$ hemotrace run -- .venv/bin/python -m unittest -q     # passes, remembered
  ... an afternoon of edits and a dependency update ...
$ hemotrace run -- .venv/bin/python -m unittest -q     # fails
hemotrace: red. changed since it passed 0s ago
  files: notes.txt, shop.py
  packages: extra, money
find the cause with: hemotrace why

$ hemotrace why
hemotrace: found the cause (20 runs, 6 changes searched)

these fail only together:
  code     shop.py:5
             -    return money.total(items)
             +    return money.total(items, start=1)
  package  money 1.0 -> 2.0

With only this applied to the last passing state, the command fails.
With everything else applied and it left out, it passes.
```

That output is from `sh examples/demo.sh`, with the progress lines removed.

## Install

Needs [Blood](https://github.com/anomalyco/blood) 0.0.27 and git. Built and
tested on macOS (Apple silicon); Linux is untested.

```sh
blood build -o hemotrace
cp hemotrace ~/.local/bin/        # or anywhere on your PATH
```

## Use

```
hemotrace run -- <command>     run it and remember whether it passed
hemotrace why [-- <command>]   name the change that made it fail
    --match <text>             only count failures whose output has <text>
    --json                     print the answer as JSON
hemotrace log [--json]         past runs
```

`run` passes input, output and exit status straight through. It works with any
test runner or script inside a git repository. `why` exits 0 when it names a
cause, 3 when it cannot, and 1 on an error.

## How it decides

1. The failing state must still fail, twice, in a clean copy, with the same exit
   status you saw.
2. The last passing state must still pass.
3. [Delta debugging](https://www.st.cs.uni-saarland.de/papers/tse2002/) narrows
   the differences down.
4. The answer is re-run: the cause alone fails, and everything else passes.

A trial counts as "the same failure" only if its exit status matches and it shows
no failing test or error type that the real failure did not. If any step
disagrees, hemotrace says so and names nothing.

Probes run in a temporary copy. `.venv`, `venv`, `node_modules`, `vendor` and an
activated virtualenv outside the project are copied too, and paths that point at
your project are rewritten to point at the copy. Ctrl+C stops the probe and
removes the copy.

## What it records

Records live in `.git/hemotrace/`, readable only by you, and in refs under
`refs/hemotrace/`. Your index, HEAD, branches and stash are not touched.

- **Files:** tracked files and untracked files that git does not ignore. Common
  untracked secret files (`.env*`, `.npmrc`, `.netrc`, `credentials.json`,
  `secrets.*`, `*.tfvars`, keys and certificates) are left out.
- **Environment:** variable names and values. Values that look secret, by name
  (`TOKEN`, `KEY`, `PASS`, ...) or by shape, are not stored. `GIT_*` variables are
  ignored.
- **Python packages:** names and versions.
- **The command line**, with anything that looks secret replaced by `***`. For such
  a command, give it again: `hemotrace why -- <command>`.

To delete everything it recorded in a repository:

```sh
rm -rf .git/hemotrace
git for-each-ref --format='delete %(refname)' refs/hemotrace | git update-ref --stdin
```

## Limits

- **Your command runs many times.** Anything it does outside the folder (databases,
  network calls) happens each time.
- **It is not a sandbox.** A path to your project written inside a file, a global or
  user-wide install, or a virtualenv activated only through `PATH` still reaches
  the real thing. hemotrace reports it if files in your checkout changed during a
  search.
- **Large installed folders take time to copy**, and are copied again after any
  probe that writes into them.
- **Secret detection is a guess.** A secret in an oddly named variable, or an
  unusual argument such as `-pSECRET`, is stored.
- **Failures that look alike are treated as one.** A script that only exits 1 gives
  nothing but the status to compare; use `--match`. Runners that stop at the first
  failure (`pytest -x`) can hide a second cause.
- **Untracked files are saved as git objects.** `git push` does not send them;
  `git push --mirror` would.
- **Only Python packages are compared.** A package added since the last pass cannot
  be left out, and the report says so.
- **A change in an ignored `.env` or secrets file is mentioned, not searched.**
  Other ignored files are not recorded or copied.
- Packages installed from a local path or URL are not swapped.
- Only the last passing and last failing run of each command are compared.
- Submodule and Git LFS setups are untested.
- A slow test suite makes a slow search. Point it at the failing test.
- Blood is a pre-alpha language.

## Related tools

Each of these does part of this, and may suit you better:
[diffsect](https://github.com/danielkadosh10/diffsect) and
[hunkdiet](https://www.npmjs.com/package/hunkdiet) (code hunks),
[lastgreen](https://github.com/MarioACo/lastgreen) (Node dependencies and env),
[depbisect](https://pypi.org/project/depbisect/) (Python dependencies),
[whatbroke](https://pypi.org/project/whatbroke/) (environment),
[wasgreen](https://github.com/Maliplt/wasgreen) and
[whychanged](https://github.com/TigerWorksOSS/whychanged) (what changed).

## Develop

```sh
blood check && blood lint && blood test
blood build -o hemotrace && sh tests/e2e/run.sh
```
