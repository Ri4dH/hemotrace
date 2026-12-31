#!/bin/sh
# End-to-end tests against throwaway repositories. Run from anywhere:
#   sh tests/e2e/run.sh            (needs ./hemotrace built, git, python3)
set -u

here=$(cd "$(dirname "$0")" && pwd)
HT=${HT:-$(cd "$here/../.." && pwd)/hemotrace}
[ -x "$HT" ] || { echo "build first: blood build -o hemotrace" >&2; exit 1; }

# shellcheck source=lib.sh
. "$here/lib.sh"

echo "1. one bad hunk among twenty"
r=$work/hunk
new_repo "$r"
fixtures shop "$r"
commit_all "$r" init
(cd "$r" && "$HT" run -- python3 -m unittest -q) >"$work/out" 2>&1
check "green run exits 0" test $? -eq 0
fixtures edit-shop "$r"
echo "draft" >"$r/notes.txt"
git -C "$r" add part0.py
echo "shelved" >>"$r/part1.py" && git -C "$r" -c user.name=t -c user.email=t@t stash push -q part1.py
fixtures edit-shop "$r"
(cd "$r" && "$HT" run -- python3 -m unittest -q) >"$work/out" 2>&1
check "red run keeps the exit status" test $? -eq 1
check "red run lists what moved" says "$work/out" "changed since it passed"
state_of "$r" >"$work/before"
(cd "$r" && "$HT" why) >"$work/out" 2>"$work/err"
check "why finds a cause" test $? -eq 0
check "names the file and line" says "$work/out" "part3.py:10"
check "shows the bad line" says "$work/out" "+    return x * 2"
check "names nothing else" silent_on "$work/out" "part0.py"
check "confirms both directions" says "$work/out" "left out, it passes"
state_of "$r" >"$work/after"
check "HEAD, index, stash and files are untouched" cmp "$work/before" "$work/after"
(cd "$r" && "$HT" why --json) >"$work/out" 2>/dev/null
check "json answer parses" python3 -I -c '
import json, sys
report = json.load(open(sys.argv[1]))
assert report["verdict"] == "found" and report["causes"][0][0]["name"] == "part3.py"' "$work/out"
(cd "$r" && "$HT" log) >"$work/out" 2>&1
check "log lists the runs" says "$work/out" "fail(1)  python3 -m unittest -q"

echo "2. one bad variable among several, and a secret"
r=$work/env
new_repo "$r"
cat >"$r/test_env.py" <<'EOF'
import os, unittest


class Env(unittest.TestCase):
    def test_mode(self):
        self.assertNotEqual(os.environ.get("APP_MODE"), "strict")
EOF
commit_all "$r" init
(cd "$r" && APP_MODE=lax COLOR=a REGION=eu API_TOKEN=green-s3cret "$HT" run -- python3 -m unittest -q) >"$work/out" 2>&1
check "green run exits 0" test $? -eq 0
(cd "$r" && APP_MODE=strict COLOR=b REGION=us EXTRA=1 API_TOKEN=red-s3cret "$HT" run -- python3 -m unittest -q) >"$work/out" 2>&1
check "red run exits 1" test $? -eq 1
# `why` runs from a shell that has none of those variables.
(cd "$r" && "$HT" why) >"$work/out" 2>"$work/err"
check "why finds a cause" test $? -eq 0
check "names the variable" says "$work/out" 'APP_MODE: "lax" -> "strict"'
check "names no other variable" silent_on "$work/out" "REGION"
check "stored no secret value" sh -c "! grep -rqF s3cret '$r/.git/hemotrace'"
check "records are owner only" test "$(find "$r/.git/hemotrace" -type f -perm -044 | wc -l | tr -d ' ')" = 0

echo "3. one upgraded package, offline"
r=$work/pkg
new_repo "$r"
fixtures wheels "$work/wheels"
python3 -m venv "$r/.venv"
export PIP_NO_INDEX=1 PIP_FIND_LINKS="$work/wheels" PIP_DISABLE_PIP_VERSION_CHECK=1
"$r/.venv/bin/python" -m pip install -q money==1.0 extra==1.0
cat >"$r/test_money.py" <<'EOF'
import unittest, extra, money


class Money(unittest.TestCase):
    def test_total(self):
        self.assertEqual(money.total([1, 2], start=5), 3)
EOF
echo ".venv/" >"$r/.gitignore"
commit_all "$r" init
(cd "$r" && "$HT" run -- .venv/bin/python -m unittest -q) >"$work/out" 2>&1
check "green run exits 0" test $? -eq 0
"$r/.venv/bin/python" -m pip install -q money==2.0 extra==2.0
(cd "$r" && "$HT" run -- .venv/bin/python -m unittest -q) >"$work/out" 2>&1
check "red run exits 1" test $? -eq 1
venv_before=$(find "$r/.venv" -type f -not -name '*.pyc' -exec shasum {} + | sort | shasum)
(cd "$r" && "$HT" why) >"$work/out" 2>"$work/err"
check "why finds a cause" test $? -eq 0
check "names the package" says "$work/out" "money 1.0 -> 2.0"
check "leaves the other upgrade out" silent_on "$work/out" "extra 1.0"
venv_after=$(find "$r/.venv" -type f -not -name '*.pyc' -exec shasum {} + | sort | shasum)
check "the venv is untouched" test "$venv_before" = "$venv_after"

echo "4. a code change and an upgrade that fail only together"
"$r/.venv/bin/python" -m pip install -q money==1.0 extra==1.0
cat >"$r/shop.py" <<'EOF'
import money


def bill(items):
    return money.total(items)
EOF
cat >"$r/test_money.py" <<'EOF'
import unittest, shop


class Money(unittest.TestCase):
    def test_total(self):
        self.assertEqual(shop.bill([1, 2]), 3)
EOF
commit_all "$r" together
(cd "$r" && "$HT" run -- .venv/bin/python -m unittest -q) >"$work/out" 2>&1
check "green run exits 0" test $? -eq 0
"$r/.venv/bin/python" -m pip install -q money==2.0 extra==2.0
sed -i.bak 's/money.total(items)$/money.total(items, start=1)/' "$r/shop.py" && rm "$r/shop.py.bak"
(cd "$r" && "$HT" run -- .venv/bin/python -m unittest -q) >"$work/out" 2>&1
check "red run exits 1" test $? -eq 1
(cd "$r" && "$HT" why) >"$work/out" 2>"$work/err"
check "why finds a cause" test $? -eq 0
check "says they fail only together" says "$work/out" "these fail only together"
check "names the line" says "$work/out" "shop.py:5"
check "names the package" says "$work/out" "money 1.0 -> 2.0"
check "leaves the other upgrade out" silent_on "$work/out" "extra 1.0"
unset PIP_NO_INDEX PIP_FIND_LINKS

echo "5. a flaky test names no culprit"
r=$work/flaky
new_repo "$r"
cat >"$r/flaky.sh" <<EOF
# passes and fails in turn
if [ -e "$work/coin" ]; then rm "$work/coin"; exit 1; fi
touch "$work/coin"
EOF
commit_all "$r" init
(cd "$r" && "$HT" run -- sh flaky.sh) >"$work/out" 2>&1
echo "# harmless" >>"$r/flaky.sh"
(cd "$r" && "$HT" run -- sh flaky.sh) >"$work/out" 2>&1
check "second run is red" test $? -eq 1
(cd "$r" && "$HT" why) >"$work/out" 2>"$work/err"
check "why exits 3" test $? -eq 3
check "calls it flaky" says "$work/out" "flaky"
check "names no file" silent_on "$work/out" "  code "

echo "6. an external cause names no culprit"
r=$work/external
new_repo "$r"
echo ok >"$work/outside"
printf 'grep -q ok "%s"\n' "$work/outside" >"$r/check.sh"
commit_all "$r" init
(cd "$r" && "$HT" run -- sh check.sh) >"$work/out" 2>&1
check "green run exits 0" test $? -eq 0
echo fail >"$work/outside"
echo "# harmless" >>"$r/check.sh"
(cd "$r" && "$HT" run -- sh check.sh) >"$work/out" 2>&1
(cd "$r" && "$HT" why) >"$work/out" 2>"$work/err"
check "why exits 3" test $? -eq 3
check "says the cause was not recorded" says "$work/out" "was not recorded"

echo "7. a change that hangs when half applied is cut off"
r=$work/hang
new_repo "$r"
cat >"$r/check.sh" <<'EOS'
[ "$(cat a.txt)" = "$(cat b.txt)" ] || sleep 100
[ "$(cat a.txt)" = 1 ]
EOS
echo 1 >"$r/a.txt"
echo 1 >"$r/b.txt"
commit_all "$r" init
(cd "$r" && "$HT" run -- sh check.sh) >"$work/out" 2>&1
echo 2 >"$r/a.txt"
echo 2 >"$r/b.txt"
(cd "$r" && "$HT" run -- sh check.sh) >"$work/out" 2>&1
started=$(date +%s)
(cd "$r" && "$HT" why) >"$work/out" 2>"$work/err"
code=$?
took=$(($(date +%s) - started))
check "why still finds an answer" test "$code" -eq 0
check "probes are cut off at the 30s limit" test "$took" -lt 150
check "does not claim they fail only together" says "$work/out" "could not be separated"
check "says combinations were not judged" says "$work/out" "could not be judged"
check "no hung command is left running" sh -c '! pgrep -f "^sleep 100$"'

echo "8. recording problems never stop the command"
mkdir -p "$work/plain"
(cd "$work/plain" && "$HT" run -- sh -c 'echo ran; exit 7') >"$work/out" 2>&1
check "outside git the command still runs" test $? -eq 7
check "and says it was not recorded" says "$work/out" "not recording"
check "its output passes through" says "$work/out" "ran"
(cd "$r" && echo piped | "$HT" run -- cat) >"$work/out" 2>&1
check "stdin passes through" says "$work/out" "piped"
(cd "$r" && "$HT" run -- no-such-program-xyz) >"$work/out" 2>&1
check "a missing program exits 127" test $? -eq 127
(cd "$r" && "$HT" why -- never run) >"$work/out" 2>&1
check "an unknown command is an error" test $? -eq 1

echo "9. subfolder, odd names, added, deleted and binary files, no commits yet"
r=$work/files
new_repo "$r"
mkdir -p "$r/app"
printf 'RATE=2\n' >"$r/app/rate conf.sh"
printf 'one\r\ntwo\r\nthree\r\n' >"$r/app/crlf.txt"
printf '\000\001\002' >"$r/app/blob.bin"
cat >"$r/app/check.sh" <<'EOS'
. "./rate conf.sh"
[ "$RATE" = 2 ]
EOS
(cd "$r/app" && "$HT" run -- sh check.sh) >"$work/out" 2>&1
check "green run works before the first commit" test $? -eq 0
rm "$r/app/rate conf.sh"
printf 'one\r\nTWO\r\nthree\r\n' >"$r/app/crlf.txt"
printf '\000\003' >"$r/app/blob.bin"
echo new >"$r/app/added file.txt"
(cd "$r/app" && "$HT" run -- sh check.sh) >"$work/out" 2>&1
check "red run is recorded" says "$work/out" "changed since it passed"
(cd "$r/app" && "$HT" why) >"$work/out" 2>"$work/err"
check "why finds a cause" test $? -eq 0
check "names the deleted file" says "$work/out" "app/rate conf.sh deleted"
check "names nothing else" silent_on "$work/out" "blob.bin"
check "still no commits" sh -c "! git -C '$r' rev-parse -q --verify HEAD"

echo "10. untracked secret files stay out of git and the records"
r=$work/secrets
new_repo "$r"
printf 'exit 0\n' >"$r/check.sh"
commit_all "$r" init
echo "FLAG=on  # pl4intext-marker" >"$r/.env"
echo "pl4intext-key" >"$r/server.pem"
printf 'grep -q "FLAG=on" .env\n' >"$r/check.sh"
(cd "$r" && "$HT" run -- sh check.sh) >"$work/out" 2>&1
check "probes can read the .env file" test $? -eq 0
echo "FLAG=off  # pl4intext-marker" >"$r/.env"
(cd "$r" && "$HT" run -- sh check.sh) >"$work/out" 2>&1
check "the run mentions the .env change" says "$work/out" ".env file"
(cd "$r" && "$HT" why) >"$work/out" 2>"$work/err"
check "names no culprit for it" test $? -eq 3
check "says the .env changed" says "$work/out" ".env file changed"
for f in .env server.pem; do
    oid=$(git -C "$r" hash-object "$f")
    check "$f is not in the object store" sh -c "! git -C '$r' cat-file -e $oid"
done
check "records hold nothing from them" sh -c "! grep -rqF pl4intext '$r/.git/hemotrace'"

echo "11. a command that calls hemotrace does not overwrite records"
r=$work/nested
new_repo "$r"
echo 1 >"$r/v"
printf '"%s" run -- grep -q 1 v\n' "$HT" >"$r/test.sh"
commit_all "$r" init
(cd "$r" && "$HT" run -- sh test.sh) >"$work/out" 2>&1
echo 2 >"$r/v"
(cd "$r" && "$HT" run -- sh test.sh) >"$work/out" 2>&1
(cd "$r" && "$HT" log) >"$work/log-before" 2>&1
(cd "$r" && "$HT" why -- sh test.sh) >"$work/out" 2>"$work/err"
check "why finds the change" says "$work/out" "v:1"
(cd "$r" && "$HT" log) >"$work/log-after" 2>&1
check "probing records nothing" cmp "$work/log-before" "$work/log-after"

echo "12. leftovers of an interrupted search are cleared"
stale=${TMPDIR:-/tmp}/hemotrace-999999-1
git -C "$r" worktree add -q --detach "$stale/tree" HEAD
(cd "$r" && "$HT" why -- sh test.sh) >"$work/out" 2>"$work/err"
check "the stale worktree is gone" test ! -e "$stale"
check "only the real worktree is listed" test "$(git -C "$r" worktree list | wc -l | tr -d ' ')" = 1

# shellcheck source=safety.sh
. "$here/safety.sh"

check "no scratch folders remain" test "$(scratch_left)" = "$before_scratch"

echo
echo "passed $passed, failed $failed"
[ "$failed" -eq 0 ]
