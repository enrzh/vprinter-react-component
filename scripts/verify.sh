#!/usr/bin/env bash
# Fail-closed check: tests, package build and smoke test, demo build, artifacts, committed lib/.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

fail() { echo "VERIFY FAILED: $*" >&2; exit 1; }

command -v node >/dev/null || fail "node is missing (24 or newer)"
[ "$(node -p 'Number(process.versions.node.split(".")[0]) >= 24')" = true ] || fail "Node 24 or newer is required, found $(node -v)"
[ -x node_modules/.bin/vite ] || fail "dependencies are missing; run: pnpm install --frozen-lockfile"

# The build overwrites lib/, so changes already there must be caught before it runs.
lib_changes=$(git status --porcelain -- lib) || fail "git status failed"
[ -z "$lib_changes" ] || fail "lib/ has uncommitted changes before the build; commit or revert them:
$lib_changes"

logs=node_modules/.cache/verify
mkdir -p "$logs"
started=$(node -p 'Date.now()')

# Node reports a file without tests as one passed test. Only its per-file summaries count real tests.
cat >"$logs/file-counts.mjs" <<'JS'
export default async function* (events) {
  for await (const { type, data } of events) {
    if (type === 'test:summary' && data.file) yield `${JSON.stringify({ file: data.file, passed: data.counts.passed })}\n`;
  }
}
JS
: >"$logs/file-counts.jsonl"
reporters="--test-reporter=tap --test-reporter-destination=stdout"
reporters+=" --test-reporter=./$logs/file-counts.mjs --test-reporter-destination=$logs/file-counts.jsonl"

# The three steps write to separate places (nothing, lib/, dist/), so they run side by side.
NODE_OPTIONS="${NODE_OPTIONS:-} $reporters" node --run test >"$logs/test.log" 2>&1 & test_pid=$!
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
failures=$(count fail)
cancelled=$(count cancelled)
skipped=$(count skipped)
todo=$(count todo)
[ "$((failures + cancelled + skipped + todo))" -eq 0 ] ||
  fail "tests: $failures failed, $cancelled cancelled, $skipped skipped, $todo todo"
passed=$(node - "$logs/file-counts.jsonl" <<'JS'
const { readdirSync, readFileSync, realpathSync } = require('node:fs');
const lines = readFileSync(process.argv[2], 'utf8').split('\n').filter(Boolean).map(line => JSON.parse(line));
const counts = new Map(lines.map(({ file, passed }) => [realpathSync(file), passed]));
const files = readdirSync('src', { recursive: true }).filter(name => name.endsWith('.test.js')).map(name => `src/${name}`);
const problems = files.filter(file => !(counts.get(realpathSync(file)) > 0)).map(file => `${file}: no test ran`);
if (files.length === 0) problems.push('src has no test files');
if (problems.length) { console.error(problems.join('\n')); process.exit(1); }
console.log([...counts.values()].reduce((sum, passed) => sum + passed, 0));
JS
) || fail "every test file must run at least one real test"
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
lib_changes=$(git status --porcelain -- lib) || fail "git status failed"
[ -z "$lib_changes" ] || fail "the build changed lib/; commit the rebuilt files:
$lib_changes"

echo "VERIFY OK: $passed tests passed, 0 failed; $artifacts build files; lib/ matches the commit"
