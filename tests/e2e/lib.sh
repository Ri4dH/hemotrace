# Shared helpers, sourced by run.sh. Expects $here and $HT.
work=$(mktemp -d "${TMPDIR:-/tmp}/ht-e2e.XXXXXX")
work=$(cd "$work" && pwd -P)
trap 'rm -rf "$work"' EXIT
passed=0
failed=0

check() { # check "<what>" <command...>
    what=$1
    shift
    if "$@" >/dev/null 2>&1; then
        passed=$((passed + 1))
    else
        failed=$((failed + 1))
        echo "  FAIL: $what"
    fi
}
says() { grep -qF -- "$2" "$1"; }
silent_on() { ! grep -qF -- "$2" "$1"; }

fixtures() { python3 -I "$here/fixtures.py" "$@"; }
commit_all() {
    git -C "$1" add -A
    git -C "$1" -c user.name=t -c user.email=t@t commit -qm "$2"
}
new_repo() {
    mkdir -p "$1"
    git -C "$1" init -q
}
# Everything hemotrace must leave as it found it.
state_of() {
    git -C "$1" rev-parse HEAD
    git -C "$1" symbolic-ref HEAD
    git -C "$1" ls-files --stage
    git -C "$1" status --porcelain
    git -C "$1" stash list
    git -C "$1" worktree list
    git -C "$1" branch -a
    (cd "$1" && find . -type f -not -path './.git/*' -exec shasum {} + | sort)
}
scratch_left() { find "${TMPDIR:-/tmp}" -maxdepth 1 -name 'hemotrace-*' -not -name 'hemotrace-test-*' | wc -l | tr -d ' '; }
before_scratch=$(scratch_left)


# Fixtures are edited within a second of being run, which can leave Python
# importing stale cached bytecode.
export PYTHONDONTWRITEBYTECODE=1
