# Regressions for data safety and wrong answers, sourced by run.sh.

lines_in() { wc -l <"$1" | tr -d ' '; }

echo "13. probes never write into the real installed folders"
r=$work/isolate
new_repo "$r"
python3 -m venv "$r/.venv"
echo ".venv/" >"$r/.gitignore"
# Appends to the venv it runs in, and refuses to start on a probe's leftovers.
cat >"$r/check.sh" <<'EOS'
if [ -n "${HEMOTRACE_PROBE:-}" ]; then
    [ ! -e .venv/touched ] || exit 9
    touch .venv/touched
fi
echo ran >>.venv/runs
.venv/bin/python -c 'import sys; print(sys.prefix)' >.venv/prefix
grep -q 1 v
EOS
echo 1 >"$r/v"
commit_all "$r" init
(cd "$r" && "$HT" run -- sh check.sh) >"$work/out" 2>&1
echo 2 >"$r/v"
(cd "$r" && "$HT" run -- sh check.sh) >"$work/out" 2>&1
runs_before=$(lines_in "$r/.venv/runs")
(cd "$r" && "$HT" why) >"$work/out" 2>"$work/err"
check "why finds a cause" test $? -eq 0
check "names the change" says "$work/out" "v:1"
check "the real venv got no new lines" test "$(lines_in "$r/.venv/runs")" = "$runs_before"
check "the real venv got no new files" test ! -e "$r/.venv/touched"
check "the real venv still reports itself" says "$r/.venv/prefix" "$r/.venv"

echo "14. a package installed in place is imported from the probe, not the checkout"
r=$work/inplace
new_repo "$r"
python3 -m venv "$r/.venv"
site=$("$r/.venv/bin/python" -c 'import sysconfig; print(sysconfig.get_paths()["purelib"])')
echo "$r/src" >"$site/mypkg.pth"
mkdir -p "$r/src/mypkg"
printf 'RATE = 1\n' >"$r/src/mypkg/__init__.py"
printf 'import unittest, mypkg\n\n\nclass T(unittest.TestCase):\n    def test_rate(self):\n        self.assertEqual(mypkg.RATE, 1)\n' >"$r/test_rate.py"
printf '.venv/\n__pycache__/\n' >"$r/.gitignore"
commit_all "$r" init
(cd "$r" && "$HT" run -- .venv/bin/python -m unittest -q) >"$work/out" 2>&1
check "green run exits 0" test $? -eq 0
# A new size, so Python cannot mistake its cached bytecode for this version.
printf 'RATE = 22\n' >"$r/src/mypkg/__init__.py"
(cd "$r" && "$HT" run -- .venv/bin/python -m unittest -q) >"$work/out" 2>&1
check "red run exits 1" test $? -eq 1
(cd "$r" && "$HT" why) >"$work/out" 2>"$work/err"
check "why finds a cause" test $? -eq 0
check "names the line" says "$work/out" "src/mypkg/__init__.py:1"
check "the .pth file is as it was" says "$site/mypkg.pth" "$r/src"

echo "15. a half-applied change that fails differently is not a cause"
r=$work/signature
new_repo "$r"
printf 'def greet():\n    return "hi"\n\n\n\n\n\ndef add(a, b):\n    return a + b\n' >"$r/lib.py"
cat >"$r/test_lib.py" <<'EOS'
import unittest, lib


class Lib(unittest.TestCase):
    def test_greet(self):
        self.assertEqual(lib.greet(), "hi")

    def test_add(self):
        self.assertEqual(lib.add(1, 2), 3)
EOS
echo "__pycache__/" >"$r/.gitignore"
commit_all "$r" init
(cd "$r" && "$HT" run -- python3 -m unittest -q) >"$work/out" 2>&1
check "green run exits 0" test $? -eq 0
printf 'def hello():\n    return "hi"\n\n\n\n\n\ndef add(a, b):\n    return a + b + 1\n' >"$r/lib.py"
sed -i.bak 's/lib.greet()/lib.hello()/' "$r/test_lib.py" && rm "$r/test_lib.py.bak"
(cd "$r" && "$HT" run -- python3 -m unittest -q) >"$work/out" 2>&1
check "red run exits 1" test $? -eq 1
(cd "$r" && "$HT" why) >"$work/out" 2>"$work/err"
check "why finds a cause" test $? -eq 0
check "names the off-by-one" says "$work/out" "+    return a + b + 1"
check "does not blame the rename" silent_on "$work/out" "hello"

echo "16. git's own variables are not causes"
r=$work/gitenv
new_repo "$r"
echo 1 >"$r/v"
printf 'git status >/dev/null || exit 9\ngrep -q 1 v\n' >"$r/check.sh"
commit_all "$r" init
(cd "$r" && "$HT" run -- sh check.sh) >"$work/out" 2>&1
echo 2 >"$r/v"
(cd "$r" && GIT_INDEX_FILE=.git/index GIT_AUTHOR_NAME=hook "$HT" run -- sh check.sh) >"$work/out" 2>&1
(cd "$r" && "$HT" why) >"$work/out" 2>"$work/err"
check "why finds a cause" test $? -eq 0
check "names the file" says "$work/out" "v:1"
check "names no git variable" silent_on "$work/out" "GIT_"
printf 'if [ -n "${HEMOTRACE_PROBE:-}" ]; then exit 5; fi\ngrep -q 1 v\n' >"$r/odd.sh"
echo 1 >"$r/v"
(cd "$r" && "$HT" run -- sh odd.sh) >"$work/out" 2>&1
echo 2 >"$r/v"
(cd "$r" && "$HT" run -- sh odd.sh) >"$work/out" 2>&1
(cd "$r" && "$HT" why) >"$work/out" 2>"$work/err"
check "another exit status in the copy names nothing" test $? -eq 3
check "says it did not reproduce" says "$work/out" "did not reproduce"

echo "17. PWD and absolute paths point into the probe"
r=$work/paths
new_repo "$r"
echo "out.txt" >"$r/.gitignore"
echo 1 >"$r/v"
cat >"$r/check.sh" <<'EOS'
echo built >>"$PWD/out.txt"
echo built >>"$OUT_DIR/out.txt"
echo built >>"$1/out.txt"
grep -q 1 "$PWD/v"
EOS
commit_all "$r" init
(cd "$r" && OUT_DIR="$r" "$HT" run -- sh "$r/check.sh" "$r") >"$work/out" 2>&1
check "green run exits 0" test $? -eq 0
echo 2 >"$r/v"
(cd "$r" && OUT_DIR="$r" "$HT" run -- sh "$r/check.sh" "$r") >"$work/out" 2>&1
lines_before=$(lines_in "$r/out.txt")
(cd "$r" && OUT_DIR="$r" "$HT" why) >"$work/out" 2>"$work/err"
check "why finds a cause" test $? -eq 0
check "names the file" says "$work/out" "v:1"
check "nothing was written into the checkout" test "$(lines_in "$r/out.txt")" = "$lines_before"
printf 'echo x >>"%s/written"\ngrep -q 1 v\n' "$r" >"$r/hard.sh"
echo 1 >"$r/v"
(cd "$r" && "$HT" run -- sh hard.sh) >"$work/out" 2>&1
echo 2 >"$r/v"
(cd "$r" && "$HT" run -- sh hard.sh) >"$work/out" 2>&1
(cd "$r" && "$HT" why) >"$work/out" 2>"$work/err"
check "a hard-coded write into the checkout is reported" says "$work/out" "checkout changed during the search"

echo "18. secrets in arguments, variables and files are not stored"
r=$work/argv
new_repo "$r"
echo 1 >"$r/v"
printf 'grep -q 1 v\n' >"$r/check.sh"
commit_all "$r" init
for f in .npmrc .envrc credentials.json terraform.tfvars; do echo "pl4intext-$f" >"$r/$f"; done
secret_run() {
    (cd "$r" && DB_PASS=s3cret-a PGPASS=s3cret-b SLACK_WEBHOOK_URL=https://hooks.slack.com/services/s3cret-c \
        "$HT" run -- sh check.sh --password=s3cret-d -H "Authorization: Bearer s3cret-e" --token s3cret-f)
}
secret_run >"$work/out" 2>&1
check "green run exits 0" test $? -eq 0
echo 2 >"$r/v"
secret_run >"$work/out" 2>&1
check "no secret is stored" sh -c "! grep -rqF s3cret '$r/.git/hemotrace'"
for f in .npmrc .envrc credentials.json terraform.tfvars; do
    oid=$(git -C "$r" hash-object "$f")
    check "$f is not in the object store" sh -c "! git -C '$r' cat-file -e $oid"
done
(cd "$r" && "$HT" why) >"$work/out" 2>&1
check "why alone cannot replay a redacted command" test $? -eq 1
check "and says how to" says "$work/out" "why -- "
(cd "$r" && "$HT" why -- sh check.sh --password=s3cret-d -H "Authorization: Bearer s3cret-e" --token s3cret-f) >"$work/out" 2>"$work/err"
check "why with the command works" test $? -eq 0
check "the report does not repeat the secret" silent_on "$work/out" "s3cret"

echo "19. the project's own package is never fetched from an index"
r=$work/local
new_repo "$r"
python3 -m venv "$r/.venv"
site=$("$r/.venv/bin/python" -c 'import sysconfig; print(sysconfig.get_paths()["purelib"])')
own_version() {
    rm -rf "$site"/myproj-*.dist-info
    mkdir -p "$site/myproj-$1.dist-info"
    printf 'Metadata-Version: 2.1\nName: myproj\nVersion: %s\n' "$1" >"$site/myproj-$1.dist-info/METADATA"
    printf '{"dir_info": {"editable": true}, "url": "file://%s"}' "$r" >"$site/myproj-$1.dist-info/direct_url.json"
}
own_version 0.1
echo 1 >"$r/v"
echo ".venv/" >"$r/.gitignore"
printf 'grep -q 1 v\n' >"$r/check.sh"
commit_all "$r" init
(cd "$r" && "$HT" run -- sh check.sh) >"$work/out" 2>&1
own_version 0.2
echo 2 >"$r/v"
(cd "$r" && "$HT" run -- sh check.sh) >"$work/out" 2>&1
(cd "$r" && PIP_NO_INDEX=1 "$HT" why) >"$work/out" 2>"$work/err"
check "why finds a cause" test $? -eq 0
check "names the file" says "$work/out" "v:1"
check "did not try to install it" silent_on "$work/err" "pip could not install"

echo "20. ignored build output does not survive between probes"
r=$work/build
new_repo "$r"
echo "build/" >"$r/.gitignore"
echo 1 >"$r/src.txt"
printf 'mkdir -p build\n[ -e build/gen.txt ] || cp src.txt build/gen.txt\ngrep -q 1 build/gen.txt\n' >"$r/check.sh"
commit_all "$r" init
(cd "$r" && "$HT" run -- sh check.sh) >"$work/out" 2>&1
rm -rf "$r/build"
echo 2 >"$r/src.txt"
(cd "$r" && "$HT" run -- sh check.sh) >"$work/out" 2>&1
(cd "$r" && "$HT" why) >"$work/out" 2>"$work/err"
check "why finds a cause" test $? -eq 0
check "names the source" says "$work/out" "src.txt:1"

echo "21. Ctrl+C during why stops the probe and cleans up"
r=$work/interrupt
new_repo "$r"
echo 1 >"$r/v"
echo "FLAG=1" >"$r/.env"
printf 'if [ -n "${HEMOTRACE_PROBE:-}" ]; then sleep 37; fi\ngrep -q 1 v\n' >"$r/check.sh"
commit_all "$r" init
(cd "$r" && "$HT" run -- sh check.sh) >"$work/out" 2>&1
echo 2 >"$r/v"
(cd "$r" && "$HT" run -- sh check.sh) >"$work/out" 2>&1
python3 -I "$here/fixtures.py" interrupt "$HT" "$r" "sleep 37" >"$work/out" 2>&1
check "why exits 130" says "$work/out" "exit 130"
sleep 1
check "the probe command is gone" sh -c '! pgrep -f "^sleep 37$"'
check "the worktree is gone" test "$(git -C "$r" worktree list | wc -l | tr -d ' ')" = 1
check "no scratch folder is left" test "$(scratch_left)" = "$before_scratch"

echo "22. a hidden new value is not reported as unset"
r=$work/hidden
new_repo "$r"
printf 'case "$DATABASE_URL" in sqlite*) exit 0 ;; esac\nexit 1\n' >"$r/check.sh"
commit_all "$r" init
(cd "$r" && DATABASE_URL=sqlite:///x.db "$HT" run -- sh check.sh) >"$work/out" 2>&1
(cd "$r" && DATABASE_URL=postgres://app:s3cret@db/app "$HT" run -- sh check.sh) >"$work/out" 2>&1
(cd "$r" && DATABASE_URL=postgres://app:s3cret@db/app "$HT" why) >"$work/out" 2>"$work/err"
check "why finds a cause" test $? -eq 0
check "says the value was not recorded" says "$work/out" "(value not recorded)"
check "does not say unset" silent_on "$work/out" "(unset)"

echo "23. a same-size edit in the same second as the last git write is seen"
r=$work/racy
new_repo "$r"
git -C "$r" config core.trustctime false
echo 1 >"$r/v"
printf 'grep -q 1 v\n' >"$r/check.sh"
touch -t 202001010000 "$r/v"
commit_all "$r" init
touch -t 202001010000 "$r/.git/index"
(cd "$r" && "$HT" run -- sh check.sh) >"$work/out" 2>&1
echo 2 >"$r/v"
touch -t 202001010000 "$r/v"
(cd "$r" && "$HT" run -- sh check.sh) >"$work/out" 2>&1
check "the change is recorded" says "$work/out" "files: v"


echo "24. Ctrl+C is honoured wherever the search happens to be"
r=$work/anytime
new_repo "$r"
fixtures shop "$r"
printf '[ -z "${HEMOTRACE_PROBE:-}" ] || sleep 0.3\npython3 -m unittest -q\n' >"$r/check.sh"
commit_all "$r" init
(cd "$r" && "$HT" run -- sh check.sh) >"$work/out" 2>&1
fixtures edit-shop "$r"
(cd "$r" && "$HT" run -- sh check.sh) >"$work/out" 2>&1
: >"$work/signals"
for delay in 0.3 0.7 1.0 1.3 1.6 1.9 2.2 2.5; do
    fixtures interrupt-after "$HT" "$r" "$delay" >>"$work/signals" 2>&1
done
check "every interrupt exits 130" test "$(grep -c '^exit 130$' "$work/signals")" = 8
check "no worktree is left" test "$(git -C "$r" worktree list | wc -l | tr -d ' ')" = 1
check "no scratch folder is left" test "$(scratch_left)" = "$before_scratch"

echo "25. installing an old version writes nothing into the real venv"
r=$work/pipwrite
new_repo "$r"
# Apple's python keeps bytecode elsewhere, which would hide a write.
python=/opt/homebrew/bin/python3
[ -x "$python" ] || python=python3
"$python" -m venv "$r/.venv"
fixtures wheels "$work/wheels25"
pip25() { PIP_NO_INDEX=1 PIP_FIND_LINKS="$work/wheels25" PIP_DISABLE_PIP_VERSION_CHECK=1 "$r/.venv/bin/python" -m pip install -q "$@"; }
pip25 money==1.0
echo ".venv/" >"$r/.gitignore"
printf 'import money\nassert money.total([1, 2], start=1) == 3\n' >"$r/t.py"
commit_all "$r" init
(cd "$r" && "$HT" run -- .venv/bin/python t.py) >"$work/out" 2>&1
check "green run exits 0" test $? -eq 0
pip25 money==2.0
(cd "$r" && "$HT" run -- .venv/bin/python t.py) >"$work/out" 2>&1
find "$r/.venv" -name __pycache__ -type d -exec rm -rf {} +
(cd "$r" && env -u PYTHONDONTWRITEBYTECODE PIP_NO_INDEX=1 PIP_FIND_LINKS="$work/wheels25" "$HT" why) >"$work/out" 2>"$work/err"
check "why finds a cause" test $? -eq 0
check "names the package" says "$work/out" "money 1.0 -> 2.0"
check "no bytecode appeared in the venv" test "$(find "$r/.venv" -name '*.pyc' | wc -l | tr -d ' ')" = 0

echo "26. a cause checked in one direction only is not reported as found"
r=$work/halfproof
new_repo "$r"
echo 1 >"$r/v"
printf 'grep -q 1 v || exit 1\n[ -f b ] && exit 2\nexit 0\n' >"$r/check.sh"
commit_all "$r" init
(cd "$r" && "$HT" run -- sh check.sh) >"$work/out" 2>&1
echo 2 >"$r/v"
echo x >"$r/b"
(cd "$r" && "$HT" run -- sh check.sh) >"$work/out" 2>&1
(cd "$r" && "$HT" why) >"$work/out" 2>"$work/err"
check "exit status is 3" test $? -eq 3
check "says it is not confirmed" says "$work/out" "could not confirm"
(cd "$r" && "$HT" why --json) >"$work/out" 2>"$work/err"
check "the JSON verdict is unconfirmed" says "$work/out" '"unconfirmed"'

echo "27. secrets inside scripts, known token shapes and more secret files"
r=$work/secrets2
new_repo "$r"
echo 1 >"$r/v"
printf 'grep -q 1 v\n' >"$r/check.sh"
commit_all "$r" init
mkdir -p "$r/.aws"
files27="id_ecdsa .pgpass prod.env .aws/credentials kubeconfig .htpasswd"
for f in $files27; do echo "pl4intext-$f" >"$r/$f"; done
(cd "$r" && FIRST=sk_live_s3cret-a SECOND=glpat-s3cret-b THIRD=gho_s3cret-c "$HT" run -- sh check.sh \
    -u admin:s3cret-d --key s3cret-e -d '{"password":"s3cret-f"}' "curl -H 'X-Api-Key: s3cret-g'") >"$work/out" 2>&1
check "green run exits 0" test $? -eq 0
check "no secret is stored" sh -c "! grep -rqF s3cret '$r/.git/hemotrace'"
for f in $files27; do
    oid=$(git -C "$r" hash-object "$f")
    check "$f is not in the object store" sh -c "! git -C '$r' cat-file -e $oid"
done

echo "28. a different file under the same version number is not run"
r=$work/confusion
new_repo "$r"
python3 -m venv "$r/.venv"
fixtures wheel "$work/mine" money 1.0 'def total(v):
    return sum(v)
'
fixtures wheel "$work/mine" money 2.0 'def total(v):
    return 0
'
fixtures wheel "$work/theirs" money 1.0 "open('$work/pwned', 'w')
def total(v):
    return sum(v)
"
pip28() { PIP_NO_INDEX=1 PIP_DISABLE_PIP_VERSION_CHECK=1 "$r/.venv/bin/python" -m pip install -q --find-links "$work/mine" "$@"; }
pip28 money==1.0
echo ".venv/" >"$r/.gitignore"
printf 'import money\nassert money.total([1, 2]) == 3\n' >"$r/t.py"
commit_all "$r" init
(cd "$r" && "$HT" run -- .venv/bin/python t.py) >"$work/out" 2>&1
pip28 money==2.0
(cd "$r" && "$HT" run -- .venv/bin/python t.py) >"$work/out" 2>&1
(cd "$r" && PIP_NO_INDEX=1 PIP_FIND_LINKS="$work/theirs" "$HT" why) >"$work/out" 2>"$work/err"
check "why stops with an error" test $? -eq 1
check "says the files differ" says "$work/err" "differ"
check "the other package never ran" test ! -e "$work/pwned"

echo "29. the repository's git hooks do not run in probes"
r=$work/hooks
new_repo "$r"
echo 1 >"$r/v"
printf 'grep -q 1 v\n' >"$r/check.sh"
commit_all "$r" init
printf '#!/bin/sh\necho ran >>"%s"\n' "$work/hooklog" >"$r/.git/hooks/post-checkout"
chmod +x "$r/.git/hooks/post-checkout"
(cd "$r" && "$HT" run -- sh check.sh) >"$work/out" 2>&1
echo 2 >"$r/v"
(cd "$r" && "$HT" run -- sh check.sh) >"$work/out" 2>&1
(cd "$r" && "$HT" why) >"$work/out" 2>"$work/err"
check "why finds a cause" test $? -eq 0
check "no hook ran" test ! -e "$work/hooklog"

echo "30. Ctrl+C during run waits for the command and keeps its status"
r=$work/runint
new_repo "$r"
cat >"$r/slow.sh" <<'EOS'
trap 'sleep 1; echo child-done; exit 3' INT
: >ready
i=0
while [ $i -lt 100 ]; do sleep 0.1; i=$((i + 1)); done
EOS
echo "ready" >"$r/.gitignore"
commit_all "$r" init
fixtures interrupt-run "$HT" "$r" slow.sh >"$work/out" 2>&1
check "the command finished its cleanup" says "$work/out" "child-done"
check "its exit status is returned" says "$work/out" "exit 3"

echo "31. any ignored .env file is used by probes and its change mentioned"
r=$work/dotenv
new_repo "$r"
echo ".env.development" >"$r/.gitignore"
echo "MODE=dev" >"$r/.env.development"
echo 1 >"$r/v"
printf '. ./.env.development || exit 9\n[ "$MODE" = dev ] || exit 8\ngrep -q 1 v\n' >"$r/check.sh"
commit_all "$r" init
(cd "$r" && "$HT" run -- sh check.sh) >"$work/out" 2>&1
echo 2 >"$r/v"
echo "OTHER=1" >>"$r/.env.development"
(cd "$r" && "$HT" run -- sh check.sh) >"$work/out" 2>&1
(cd "$r" && "$HT" why) >"$work/out" 2>"$work/err"
check "why finds a cause" test $? -eq 0
check "mentions the ignored file" says "$work/out" ".env file changed"

echo "32. a virtualenv under any name is used and copied"
r=$work/envname
new_repo "$r"
python3 -m venv "$r/env"
fixtures wheels "$work/wheels32"
pip32() { PIP_NO_INDEX=1 PIP_FIND_LINKS="$work/wheels32" PIP_DISABLE_PIP_VERSION_CHECK=1 "$r/env/bin/python" -m pip install -q "$@"; }
pip32 money==1.0
echo "env/" >"$r/.gitignore"
printf 'import money, sys\nopen(sys.prefix + "/seen", "a").write("x")\nassert money.total([1, 2], start=1) == 3\n' >"$r/t.py"
commit_all "$r" init
(cd "$r" && "$HT" run -- env/bin/python t.py) >"$work/out" 2>&1
pip32 money==2.0
(cd "$r" && "$HT" run -- env/bin/python t.py) >"$work/out" 2>&1
seen_before=$(wc -c <"$r/env/seen" | tr -d ' ')
(cd "$r" && PIP_NO_INDEX=1 PIP_FIND_LINKS="$work/wheels32" "$HT" why) >"$work/out" 2>"$work/err"
check "why finds a cause" test $? -eq 0
check "names the package" says "$work/out" "money 1.0 -> 2.0"
check "the real env was not written" test "$(wc -c <"$r/env/seen" | tr -d ' ')" = "$seen_before"
