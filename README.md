# The DuckDB list_utils Extension

List functions that DuckDB lacks, implemented natively.

## list_chunk

`list_chunk(list, chunk_size)` splits a list into consecutive lists of `chunk_size` elements, like Ruby's `each_slice`. The last one holds whatever is left.

```sql
SELECT list_chunk([1, 2, 3, 4, 5], 2) AS chunks;
```
```
┌───────────────────────┐
│        chunks         │
│       int32[][]       │
├───────────────────────┤
│ [[1, 2], [3, 4], [5]] │
└───────────────────────┘
```

Put rows into batches of four:

```sql
SELECT unnest(list_chunk(list(id ORDER BY id), 4)) AS batch FROM range(1, 11) t(id);
```
```
┌──────────────┐
│    batch     │
│   int64[]    │
├──────────────┤
│ [1, 2, 3, 4] │
│ [5, 6, 7, 8] │
│ [9, 10]      │
└──────────────┘
```

It takes lists and fixed-size arrays of any type. An empty list has no chunks (`[]`), and the result is `NULL` if either argument is. A chunk size below 1 is an error:

```sql
SELECT list_chunk([1, 2, 3], 0);
```
```
Invalid Input Error: list_chunk: chunk size must be at least 1, got 0
```

### Performance

The chunks share the elements of the input list, so none are copied. [`benchmark/list_chunk.sql`](benchmark/list_chunk.sql) compares it with [the same function as a SQL macro](test/fixtures/macro.sql). Median of five runs with DuckDB v2.0.1 on one thread of an 8-core aarch64 Linux machine, including the time to scan the table:

| Table | Chunk size | `list_chunk` | SQL macro |
|-------|-----------:|-------------:|----------:|
| 5M lists of 10 `BIGINT`s | 3 | 0.074 s | 0.736 s |
| 100 lists of 10,000 `BIGINT`s | 100 | 0.001 s | 0.358 s |
| 200k lists of 20 strings | 4 | 0.010 s | 0.132 s |

## Building

Install the build tools:

```shell
sudo apt install build-essential cmake git    # Debian, Ubuntu
brew install cmake                            # macOS, after xcode-select --install
```

Then clone and `make`:

```shell
git clone https://github.com/gillisd/duckdb-list_utils
cd duckdb-list_utils
make
```

That builds a DuckDB shell with the extension in it:

```shell
$ build/release/duckdb -c "SELECT list_chunk([1, 2, 3], 2) AS chunks"
┌───────────────┐
│    chunks     │
│   int32[][]   │
├───────────────┤
│ [[1, 2], [3]] │
└───────────────┘
```

and the extension on its own, for any `duckdb` of the same version:

```shell
$ duckdb -unsigned -c "LOAD 'build/release/extension/list_utils/list_utils.duckdb_extension'; SELECT list_chunk([1, 2, 3], 2) AS chunks"
```

## Testing

The black-box tests need [bats-core](https://github.com/bats-core/bats-core) 1.14.0 or later, and the official `duckdb` CLI of the same version on `PATH` (or named by `DUCKDB_RELEASE`), which `loadable.bats` loads your build into. `oracle.bats` also compares the results with Ruby's if `ruby` is installed. Leave out the filter to also test `make` in a plain clone, which downloads the submodules.

```shell
bats --filter-tags '!slow' test/bats/                      # black-box tests (bats-core)
./build/release/test/unittest --test-dir . "test/sql/*"    # sqllogictests
```

## License

MIT, see [LICENSE](LICENSE).
