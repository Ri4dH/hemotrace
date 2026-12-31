#!/bin/sh
# A line of code and a package upgrade that only break together, hidden among
# unrelated edits. Runs offline in a throwaway folder. Needs ./hemotrace built,
# git and python3.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
HT=${HT:-$root/hemotrace}
[ -x "$HT" ] || { echo "build first: blood build -o hemotrace" >&2; exit 1; }

work=$(mktemp -d "${TMPDIR:-/tmp}/ht-demo.XXXXXX")
trap 'rm -rf "$work"' EXIT
python3 -I "$root/tests/e2e/fixtures.py" wheels "$work/wheels"
export PIP_NO_INDEX=1 PIP_FIND_LINKS="$work/wheels" PIP_DISABLE_PIP_VERSION_CHECK=1

say() { printf '\n\033[1m$ %s\033[0m\n' "$*"; }

mkdir "$work/shop" && cd "$work/shop"
git init -q
python3 -m venv .venv
.venv/bin/python -m pip install -q money==1.0 extra==1.0
echo ".venv/" >.gitignore
cat >shop.py <<'EOF'
import money


def bill(items):
    return money.total(items)


def greeting(name):
    return "hi " + name


def pad(text):
    return text.ljust(10)
EOF
cat >test_shop.py <<'EOF'
import unittest, shop


class Shop(unittest.TestCase):
    def test_bill(self):
        self.assertEqual(shop.bill([1, 2]), 3)
EOF
git add -A
git -c user.name=demo -c user.email=demo@localhost commit -qm "it works"

say "hemotrace run -- .venv/bin/python -m unittest -q"
"$HT" run -- .venv/bin/python -m unittest -q

say "(an afternoon of changes, and a dependency update)"
sed -i.bak \
    -e 's/money.total(items)$/money.total(items, start=1)/' \
    -e 's/"hi " + name/f"hi {name}"/' \
    -e 's/ljust(10)/ljust(12)/' shop.py
rm shop.py.bak
echo "todo: tidy up" >notes.txt
.venv/bin/python -m pip install -q money==2.0 extra==2.0

say "hemotrace run -- .venv/bin/python -m unittest -q"
"$HT" run -- .venv/bin/python -m unittest -q || true

say "hemotrace why"
"$HT" why
