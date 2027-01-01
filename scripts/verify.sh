#!/usr/bin/env bash
# Fail-closed check: tests, package build and smoke test, demo build, artifacts, committed lib/.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

fail() { echo "VERIFY FAILED: $*" >&2; exit 1; }

command -v node >/dev/null || fail "node is missing (24 or newer)"
[ "$(node -p 'Number(process.versions.node.split(".")[0]) >= 24')" = true ] || fail "Node 24 or newer is required, found $(node -v)"
[ -x node_modules/.bin/vite ] || fail "dependencies are missing; run: pnpm install --frozen-lockfile"

logs=node_modules/.cache/verify
mkdir -p "$logs"
started=$(node -p 'Date.now()')

# The three steps write to separate places (nothing, lib/, dist/), so they run side by side.
NODE_OPTIONS="${NODE_OPTIONS:-} --test-reporter=tap" node --run test >"$logs/test.log" 2>&1 & test_pid=$!
node --run test:package >"$logs/package.log" 2>&1 & package_pid=$!
node --run build >"$logs/build.log" 2>&1 & build_pid=$!

failed=()
finish() {
  if wait "$2"; then echo "ok: $1"; else
    failed+=("$1")
    echo "--- $1 failed, full log: $logs/$1.log" >&2
    tail -n 60 "$logs/$1.log" >&2
  fi
}
finish test "$test_pid"
finish package "$package_pid"
finish build "$build_pid"
[ "${#failed[@]}" -eq 0 ] || fail "${failed[*]}"

count() {
  local value
  value=$(sed -n "s/^# $1 \([0-9][0-9]*\)\$/\1/p" "$logs/test.log")
  [[ "$value" =~ ^[0-9]+$ ]] || fail "no unique '$1' count in the test output"
  echo "$value"
}
passed=$(count pass)
failures=$(count fail)
cancelled=$(count cancelled)
skipped=$(count skipped)
todo=$(count todo)
[ "$passed" -gt 0 ] || fail "no tests ran"
[ "$((failures + cancelled + skipped + todo))" -eq 0 ] ||
  fail "tests: $failures failed, $cancelled cancelled, $skipped skipped, $todo todo"
grep -q 'reduced motion verified$' "$logs/package.log" || fail "the package smoke test did not finish"

# Every shipped or deployed file must be non-empty and written by this run.
artifacts=$(node - "$started" <<'JS'
const { readdirSync, readFileSync, statSync } = require('node:fs');
const started = Number(process.argv[2]);
const { exports: entries } = JSON.parse(readFileSync('package.json', 'utf8'));
const list = dir => readdirSync(dir, { recursive: true }).map(name => `${dir}/${name}`).filter(path => statSync(path).isFile());
const built = [...list('lib'), ...list('dist')];
const required = [...new Set(Object.values(entries).flatMap(entry => Object.values(entry)))]
  .filter(path => path.startsWith('./lib/')).map(path => path.slice(2));
const problems = [...required, 'dist/index.html'].filter(path => !built.includes(path)).map(path => `${path} is missing`);
for (const ext of ['js', 'css']) {
  if (!built.some(path => path.startsWith('dist/assets/') && path.endsWith(`.${ext}`))) problems.push(`dist/assets has no .${ext}`);
}
for (const path of built) {
  const { size, mtimeMs } = statSync(path);
  if (size === 0) problems.push(`${path} is empty`);
  // Some filesystems store whole seconds.
  if (mtimeMs < started - 1000) problems.push(`${path} is stale`);
}
if (problems.length) { console.error(problems.join('\n')); process.exit(1); }
console.log(built.length);
JS
) || fail "build artifacts are incomplete"

# GitHub installs use the committed lib/ without building it.
lib_changes=$(git status --porcelain -- lib)
[ -z "$lib_changes" ] || fail "lib/ differs from the last commit; commit the rebuilt files:
$lib_changes"

echo "VERIFY OK: $passed tests passed, 0 failed; $artifacts build files; lib/ matches the commit"
