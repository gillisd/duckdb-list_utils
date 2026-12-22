# list_chunk Extension Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A native DuckDB extension, `list_utils`, whose `list_chunk(list, chunk_size)` splits a list into consecutive sublists without copying any element.

**Architecture:** The result is `T[][]`. Only its two arrays of list entries (offset + length) are written. Its innermost element vector is pointed at the input's element vector with `Vector::Reference`. Cost is therefore O(rows + chunks), whatever the element type. The project layout is copied from duckdb-gzip, minus zlib and vcpkg.

**Tech Stack:** C++17, DuckDB v2.0.1 C++ extension API (`duckdb_cpp_extension.hpp`), extension-ci-tools `v2.0-cyanoptera`, bats 1.14, sqllogictest, Ruby (test oracle only).

**Spec:** `/workspace/duckdb-list_utils/CLAUDE.md`, TASK 1

## Context

DuckDB has no built-in equivalent of Ruby's `each_slice`. The SQL macro in CLAUDE.md works, but it builds a series, runs a lambda and slices (copying elements) for each chunk. TASK 1 asks for a native version that is as fast as possible, tested like duckdb-gzip, with the macro and Ruby as oracles.

`TEMPLATE` below means `references/duckdb_gzip/.claude/worktrees/master/`. The finished gzip extension lives in that worktree; the `duckdb_gzip` checkout itself is empty.

## Global Constraints

- Always commit forward. No amend, no destructive rebase, no force-push.
- Consult `references/` before relying on an API. `references/duckdb_gzip/references/duckdb` is **ahead of v2.0.1**; check APIs in `TEMPLATE/duckdb` (v2.0.1).
- Extension name `list_utils`; function name `list_chunk`; namespace `duckdb::list_utils`.
- DuckDB submodule at tag `v2.0.1` (`8d78114e90a`); extension-ci-tools at branch `v2.0-cyanoptera`.
- Use only the C++ extension API, not internal `duckdb/...` headers. No Python. No warnings. Clean under DuckDB's `.clang-format` and `.clang-tidy`.
- Stage files by name. Never commit `references/`, `build/`, `.cache/` or `.claude/`.
- End commit messages with `Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>`.
- Work on branch `list-chunk`, not `master`.

## Behaviour

| Input | Result | Why |
|---|---|---|
| `([1,2,3,4,5], 2)` | `[[1, 2], [3, 4], [5]]` | both oracles |
| `([], 2)` | `[]` | both oracles |
| `(NULL, 2)`, `([1], NULL)` | `NULL` | macro, DuckDB convention |
| `([], NULL)` | `NULL` | **differs from macro** (`[]`); NULL in, NULL out |
| size < 1, also for `[]` | `Invalid Input Error: list_chunk: chunk size must be at least 1, got 0` | Ruby. **Differs from macro**, which silently returns `[]` and loses the data |
| size larger than the list, up to INT64_MAX | one chunk | Ruby; the macro overflows |
| `INTEGER[3]` array | treated as a list | macro, other list functions |
| `'abc'`, `MAP`, `VARIANT` | bind error | the macro chunks strings by accident; this is a list function |

## Review Focus

1. Chunk size from `range()` or a row number arrives as a `SEQUENCE` vector, on which `GetView()` throws. Expected: it just works.
2. More than 2048 chunks in one batch outgrows the inner entry vector's initial capacity. Expected: correct results.
3. Lists arriving through a filter or join are `DICTIONARY` vectors, and their offsets are not contiguous. Expected: each row gets its own elements.
4. Results alias the input, so using the input list and several `list_chunk` results together, or across many batches, must not corrupt any of them.
5. Prepared statements (`list_chunk(?, ?)`) have unresolved argument types at bind time. Expected: they resolve at EXECUTE.

Task 2 has a test for each.

## File Structure

| File | Responsibility |
|---|---|
| `src/list_utils_extension.cpp` | Entrypoint only |
| `src/list_chunk.cpp`, `src/include/list_chunk.hpp` | `list_chunk`: types, execution, registration. Future functions get their own pair |
| `CMakeLists.txt`, `Makefile`, `extension_config.cmake`, `.gitmodules` | Build |
| `scripts/build-jobs.sh`, `scripts/duckdb-release-tag.sh`, `scripts/ci/install-tools.sh` | Build and CI helpers |
| `test/sql/list_chunk.test` | sqllogictests, run on every CI platform |
| `test/bats/helpers.bash`, `test/bats/{extension,build,loadable,list_chunk,oracle}.bats` | Black-box tests |
| `test/fixtures/fixture.sql`, `test/fixtures/macro.sql` | Fixture lists; the CLAUDE.md macro as `list_chunk_sql` |
| `benchmark/list_chunk.sql` | Native against macro timing |
| `.github/workflows/{MainDistributionPipeline,BlackBoxTests}.yml` | CI |

---

### Task 1: An empty extension that builds, loads and tests

**Files:**
- Create: the build files, scripts, `src/list_utils_extension.cpp`, `src/include/list_chunk.hpp`, `src/list_chunk.cpp`, `test/bats/{helpers.bash,extension.bats,build.bats}`, `docs/superpowers/plans/2026-12-22-list-chunk.md`
- Modify: `.gitignore`

**Interfaces:**
- Produces: `struct ListChunk { static void Register(cxx::Extension &extension, cxx::Context &context); };` in `duckdb::list_utils`. bats helper `sql "<query>"`; variables `$DUCKDB`, `$EXTENSION`, `$DUCKDB_RELEASE`, `$REPO_ROOT`.

- [ ] **Step 1: Branch, and save this plan in the repo**

`git switch -c list-chunk`, then copy this file to `docs/superpowers/plans/2026-12-22-list-chunk.md` and commit it.

- [ ] **Step 2: Add the submodules** (check first that `df -h /workspace` shows at least 4 GB free; it had 8.4 GB)

```bash
git submodule add --depth 1 https://github.com/duckdb/duckdb duckdb
git -C duckdb fetch --depth 1 origin tag v2.0.1 && git -C duckdb checkout v2.0.1
git submodule add --depth 1 -b v2.0-cyanoptera https://github.com/duckdb/extension-ci-tools extension-ci-tools
```

Expected: `git -C duckdb describe --tags --exact-match` prints `v2.0.1`.

- [ ] **Step 3: Copy the scaffolding from TEMPLATE**

- Unchanged: `.clang-format`, `.clang-tidy`, `.clangd`, `LICENSE`, `scripts/build-jobs.sh`, `scripts/duckdb-release-tag.sh`.
- `.gitignore`: TEMPLATE's, without the two vcpkg lines.
- `extension_config.cmake`: `gzip` becomes `list_utils`.
- `Makefile`: `EXT_NAME=list_utils`; drop the vcpkg block and the `vcpkg/vcpkg` rule.
- `CMakeLists.txt`: `TARGET_NAME list_utils`; sources `src/list_utils_extension.cpp src/list_chunk.cpp`; drop `find_package(ZLIB)` and `ZLIB::ZLIB`. The Wasm variable becomes `DUCKDB_EXTENSION_LIST_UTILS_LINKED_LIBS "$<TARGET_FILE:duckdb_cpp_api_loadable>"`. Keep the `tools/cpp` fallback block.
- No `vcpkg.json`: there are no third-party dependencies.

- [ ] **Step 4: Write the bats tests**

`helpers.bash`: TEMPLATE's, without the memory-limit helpers, and with `EXTENSION=.../extension/list_utils/list_utils.duckdb_extension`. `build.bats`: TEMPLATE's, without the `setup-vcpkg.sh` test and the vcpkg assertions. `extension.bats`:

```bash
@test "list_utils extension is loaded in the shell" {
	run sql "SELECT loaded FROM duckdb_extensions() WHERE extension_name = 'list_utils';"
	[ "$status" -eq 0 ]
	[ "$output" = "true" ]
}
```

Run: `bats test/bats/extension.bats`. Expected: FAIL (no `build/release/duckdb` yet).

- [ ] **Step 5: Write the entrypoint and an empty `ListChunk::Register`**

Follow `TEMPLATE/src/gzip_extension.cpp`, including its NOLINT line.

- [ ] **Step 6: Build and test**

Run: `make && bats test/bats/extension.bats`. Expected: no warnings from `src/`; PASS. The first build compiles all of DuckDB, so run it in the background.

- [ ] **Step 7: Commit, then run `bats --filter-tags '!slow' test/bats/build.bats`**

It tests a clone of the current commit, so the commit comes first. Expected: PASS.

---

### Task 2: `list_chunk`

**Files:**
- Modify: `src/list_chunk.cpp`
- Create: `test/sql/list_chunk.test`, `test/bats/list_chunk.bats`, `test/bats/loadable.bats`, `test/fixtures/fixture.sql`

**Interfaces:**
- Consumes: `ListChunk::Register`, `sql`.
- Produces: SQL `list_chunk(list ANY[], chunk_size BIGINT) -> T[][]`. Table `fixture(id INTEGER, l INTEGER[])`.

- [ ] **Step 1: Write `test/sql/list_chunk.test`** (header and `require list_utils` as in `TEMPLATE/test/sql/gzip.test`)

Each row is one `query` with this exact result:

| Query | Result |
|---|---|
| `list_chunk([1,2,3,4,5], 2)` | `[[1, 2], [3, 4], [5]]` |
| `list_chunk([1,2,3,4], 2)` | `[[1, 2], [3, 4]]` |
| `list_chunk([1,2,3], 9223372036854775807)` | `[[1, 2, 3]]` |
| `list_chunk([NULL,1,NULL], 2)` | `[[NULL, 1], [NULL]]` |
| `list_chunk([]::INTEGER[], 2)`, `list_chunk([], 2)` | `[]`, `[]` |
| `list_chunk(NULL, 2)`, `list_chunk([1], NULL)`, `list_chunk([]::INTEGER[], NULL)` | `NULL` each |
| `typeof(list_chunk([1], 1))`, `typeof(list_chunk(['a'], 1))` | `INTEGER[][]`, `VARCHAR[][]` |
| `list_chunk([1,2,3]::INTEGER[3], 2)` | `[[1, 2], [3]]` |
| `list_chunk(['a','a string too long to inline','c'], 2)` | `[[a, a string too long to inline], [c]]` |
| `list_chunk([[1],[2,3],NULL], 2)` | `[[[1], [2, 3]], [NULL]]` |
| `list_chunk([{'a':1},{'a':2}], 1)[2][1].a` | `2` |
| `TRY(list_chunk([1], 0))` | `NULL` |

Errors, as `statement error` with `<REGEX>`:

- `list_chunk([1], 0)`, `list_chunk([1], -1)` and `list_chunk([]::INTEGER[], 0)`: `Invalid Input Error: list_chunk: chunk size must be at least 1, got <n>`
- `list_chunk('abc', 2)`: `Binder Error`
- `list_chunk(MAP {'a': 1}, 2)` and `list_chunk([1]::VARIANT, 2)`: any error; pin the message the build actually gives, and it must name `list_chunk`

A bad size on a NULL row is not an error: `SELECT list_chunk(l, s) FROM (VALUES (NULL::INTEGER[], 0), ([1], 1)) t(l, s)` gives `NULL`, `[[1]]`.

Review Focus tests:

```
# 1: the chunk size is a SEQUENCE vector
query I
SELECT list_chunk([1, 2, 3], i + 1) FROM range(3) t(i) ORDER BY i
----
[[1], [2], [3]]
[[1, 2], [3]]
[[1, 2, 3]]

query I
SELECT count(*) FROM range(1, 5001) t(i) WHERE len(list_chunk([1, 2, 3], i)) = greatest(1, ceil(3 / i))
----
5000

# 2: more chunks than one vector holds
query II
SELECT len(c), c[10000] FROM (SELECT list_chunk(range(10000), 1) AS c)
----
10000	[9999]

# 3: dictionary vectors, from a filter and from a join's probe side
query I
SELECT count(*) FROM (SELECT i, [i, i + 1, i + 2] AS l FROM range(30000) t(i)) WHERE i % 7 = 0 AND list_chunk(l, 2) = [[i, i + 1], [i + 2]]
----
4286

query I
SELECT count(*) FROM (SELECT i, [i, i + 1, i + 2] AS l FROM range(30000) t(i)) c JOIN range(1000) k(j) ON c.i = j * 30
WHERE list_chunk(l, 2) = [[i, i + 1], [i + 2]]
----
1000

# 4: the input and two results that alias it, over many batches and threads
statement ok
SET threads = 4

statement ok
CREATE TABLE lists AS SELECT i, [i, i + 1, i + 2] AS l FROM range(1000000) t(i)

query I
SELECT count(*) FROM (SELECT i, l, list_chunk(l, 2) AS a, list_chunk(l, 1) AS b FROM lists)
WHERE l = [i, i + 1, i + 2] AND a = [[i, i + 1], [i + 2]] AND b = [[i], [i + 1], [i + 2]]
----
1000000

# 5: argument types that are only known at EXECUTE
statement ok
PREPARE chunk AS SELECT list_chunk(?, ?)

query I
EXECUTE chunk([1, 2, 3], 2)
----
[[1, 2], [3]]
```

Also: `list_chunk(n, 2)` over three rows of an untyped NULL column gives three NULLs, using `WITH t AS MATERIALIZED (SELECT NULL AS n FROM range(3))`. And `duckdb_functions()` lists `list_chunk` with a description, an example and a category.

- [ ] **Step 2: Write the fixture and the bats tests**

`fixture.sql` creates `fixture` with 1000 rows. List lengths are `id % 23`, so some are empty. Every 11th list is NULL, and every 5th element is NULL. Values are derived from `id`, so it is deterministic.

- `list_chunk.bats`: result type; flattening restores the list (`flatten(list_chunk(l, 3)) IS NOT DISTINCT FROM l` for all 1000 rows); the exact message and a non-zero exit status for size 0.
- `loadable.bats`: TEMPLATE's, checking `list_chunk([1,2,3], 2)` is `[[1, 2], [3]]` in the official binary.

- [ ] **Step 3: Run and see them fail**

Run: `make && ./build/release/test/unittest --test-dir . "test/sql/*"`. Expected: FAIL, `Scalar Function with name list_chunk does not exist`.

- [ ] **Step 4: Implement type resolution and registration**

`void ResolveTypes(cxx::ScalarFunction::ResolveTypesInput &input)` switches on `input.GetArgType(0).GetTypeId()`:

- `LIST`: return `LIST(argument type)`.
- `ARRAY`: return `LIST(LIST(GetArrayChildType()))`. DuckDB itself casts an ARRAY passed to a `LIST(ANY)` parameter.
- `SQLNULL`, `UNKNOWN`: return the argument type unchanged.
- Anything else: throw `cxx::InvalidInputException("list_chunk: expected a list, got " + type.ToText())`. This matters because DuckDB passes a VARIANT to `LIST(ANY)` as it is.

Helper: `cxx::LogicalType ListOf(cxx::Factory &factory, const cxx::LogicalType &child)`, built with `factory.CreateType(LogicalTypeId::LIST, params)`. Two traps: `emplace_back` the `TypeParam`, because `Value` is move-only; and don't use `Factory::CreateType()`'s builder, whose `Build()` static-asserts for `Factory`.

`Register`: parameters `list` = `ListOf(ANY)` and `chunk_size` = `BIGINT`; return type `ANY`; default NULL handling; leave it fallible, since it throws. Docs: a description, the example `list_chunk([1, 2, 3, 4, 5], 2)`, category `list`.

- [ ] **Step 5: Implement `void Execute(cxx::ScalarFunction::ExecInput &input)`**

```cpp
auto result = input.GetResult();
const auto row_count = input.GetRowCount();
auto validity = result.GetValidityMutable();
if (result.GetLogicalType().GetTypeId() != cxx::LogicalTypeId::LIST) {
	// an untyped NULL argument
	validity.SetAllInvalid(row_count);
	return;
}
const auto lists = input.GetArg(0);
const auto sizes = input.GetArg(1);
if (sizes.GetVectorType() == cxx::VectorType::OTHER) {
	sizes.Flatten(); // a sequence, e.g. from range(), has no view
}
const auto list_view = lists.GetView();
const auto size_view = sizes.GetView();

// First pass: where each row's chunks go
auto rows = result.GetDataMutable<cxx::list_entry_t>();
cxx::idx_t chunk_count = 0;
for (cxx::idx_t row = 0; row < row_count; row++) {
	if (!list_view.IsValid(row) || !size_view.IsValid(row)) {
		validity.SetInvalid(row);
		rows[row] = {chunk_count, 0};
		continue;
	}
	const auto chunk_size = size_view.Data<int64_t>()[size_view.SelAt(row)];
	// throw InvalidInputException when chunk_size < 1
	const auto length = list_view.Data<cxx::list_entry_t>()[list_view.SelAt(row)].length;
	const auto size = static_cast<uint64_t>(chunk_size);
	// not (length + size - 1) / size, which can overflow
	const auto chunks = length / size + (length % size != 0 ? 1 : 0);
	rows[row] = {chunk_count, chunks};
	chunk_count += chunks;
}

// Second pass: each chunk is a range of the input's own elements
auto chunks = result.GetChild(0);
chunks.SetSize(chunk_count); // before GetDataMutable: it may reallocate
auto entries = chunks.GetDataMutable<cxx::list_entry_t>();
// for each row with chunks: entries[rows[row].offset + i] =
//     {list.offset + i * size, i is the last chunk ? length - i * size : size}
chunks.GetChild(0).Reference(lists.GetChild(0));
```

`lists.GetChild(0)` must come after `lists.GetView()`: taking the view of a DICTIONARY vector can flatten the vector it selects from.

- [ ] **Step 6: Build, test, lint**

```bash
make && ./build/release/test/unittest --test-dir . "test/sql/*" && bats --filter-tags '!slow' test/bats/
clang-format --dry-run --Werror src/*.cpp src/include/*.hpp
clang-tidy -p build/release --quiet --header-filter='src/include/list_.*' src/*.cpp
```

Expected: all pass, no lint output.

- [ ] **Step 7: Run the sqllogictests with DuckDB's assertions on**

Run: `make relassert && ./build/relassert/test/unittest --test-dir . "test/sql/*"`. Expected: PASS. This checks the aliased vectors with DuckDB's internal vector verification, which release builds skip. Delete `build/relassert` afterwards; disk space is tight.

- [ ] **Step 8: Commit**

---

### Task 3: Oracle tests

**Files:**
- Create: `test/fixtures/macro.sql`, `test/bats/oracle.bats`

**Interfaces:**
- Consumes: `list_chunk`, `fixture`, `sql`.
- Produces: macro `list_chunk_sql(my_list, chunk_size)`, the body from CLAUDE.md verbatim.

- [ ] **Step 1: Write the macro oracle test**

Cross `fixture` with chunk sizes `range(1, 26)`, and assert that `count(*)` is `25000` and `count(*) FILTER (list_chunk(l, s) IS DISTINCT FROM list_chunk_sql(l, s))` is `0`. Repeat with `l::VARCHAR[]`.

- [ ] **Step 2: Write the Ruby oracle test**

Ruby's `inspect` and DuckDB print nested integer lists identically, so compare text directly:

```bash
@test "list_chunk matches Ruby's each_slice" {
	command -v ruby || skip "needs ruby"
	ruby -e '(0..40).each { |n| (1..12).each { |s| p (1..n).each_slice(s).to_a } }' > "$BATS_TEST_TMPDIR/ruby"
	"$DUCKDB" -no-agent -list -noheader -c "SELECT list_chunk(range(1, n + 1), s) FROM range(41) a(n), range(1, 13) b(s) ORDER BY n, s" > "$BATS_TEST_TMPDIR/duckdb"
	[ "$(wc -l < "$BATS_TEST_TMPDIR/ruby")" -eq 492 ]
	diff "$BATS_TEST_TMPDIR/ruby" "$BATS_TEST_TMPDIR/duckdb"
}
```

- [ ] **Step 3: Pin the intended differences from the macro**

One test each: size 0 (macro `[]`, native error) and `([]::INTEGER[], NULL)` (macro `[]`, native `NULL`).

- [ ] **Step 4: Prove the oracles can fail**

Temporarily change the last chunk's length to `size`, rebuild, and see both oracle tests fail. Undo it and rebuild. Run `bats test/bats/oracle.bats`. Expected: PASS.

- [ ] **Step 5: Commit**

---

### Task 4: Benchmark and README

**Files:**
- Create: `benchmark/list_chunk.sql`, `README.md`

- [ ] **Step 1: Write the benchmark**

With `.timer on`, time native and macro with `sum(len(...))` over the same tables: 1M rows of 10 `BIGINT`s with size 3; 1,000 rows of 100,000 `BIGINT`s with size 100; 100k rows of 20 long strings with size 4. Load `test/fixtures/macro.sql` with `.read`.

- [ ] **Step 2: Run it**

Run: `build/release/duckdb -no-agent < benchmark/list_chunk.sql`. Expected: native at least 10x faster in every case. If any case misses that, profile before going on.

- [ ] **Step 3: Write the README**

Follow TEMPLATE's structure: what it does, example with real output, the NULL and size < 1 rules, measured benchmark numbers with the machine named, Building, Testing, License. Don't claim `INSTALL ... FROM community`; it isn't published. Run every example and paste the actual output.

- [ ] **Step 4: Commit**

---

### Task 5: CI

**Files:**
- Create: `.github/workflows/MainDistributionPipeline.yml`, `.github/workflows/BlackBoxTests.yml`, `scripts/ci/install-tools.sh`

- [ ] **Step 1: Port both workflows and the script from TEMPLATE**

- Distribution pipeline: drop the vcpkg checkout, step, output and input. Keep `reduced_ci_mode: disabled` and `opt_in_archs`.
- Black-box tests: drop `vcpkg.json` from the cache keys. In the `readme` job, install only what this README lists, clone into `duckdb-list_utils`, and check `list_chunk([1,2,3], 2)`.
- `install-tools.sh`: rename the `duckdb-gzip-tools` directory.

- [ ] **Step 2: Check for leftovers**

Run: `git grep -n -i 'gzip\|zlib\|vcpkg' -- ':!docs' ':!CLAUDE.md' ':!duckdb' ':!extension-ci-tools'`. Expected: no output.

- [ ] **Step 3: Commit, then finish the branch**

Use superpowers:finishing-a-development-branch. Pushing publishes to GitHub, so push only once that is approved there. Then watch both workflows with `gh run watch` and fix failures with new commits.

---

## Verification

From a fresh clone of the finished branch, so nothing depends on this checkout:

```bash
git clone /workspace/duckdb-list_utils "$SCRATCH/clone" && cd "$SCRATCH/clone" && make
./build/release/test/unittest --test-dir . "test/sql/*"
bats --filter-tags '!slow' test/bats/
duckdb -unsigned -c "LOAD 'build/release/extension/list_utils/list_utils.duckdb_extension'; SELECT list_chunk([1,2,3,4,5], 2)"
```

Expected: everything passes, and the official DuckDB v2.0.1 binary prints `[[1, 2], [3, 4], [5]]`. `$SCRATCH` is the session scratchpad. Check free space there first (a build takes about 1.5 GB), and delete the clone afterwards.

Not in scope: the community-extensions submission (`description.yml`, `CommunityBuild.yml`, `release.bats`), which can follow once CI is green.
