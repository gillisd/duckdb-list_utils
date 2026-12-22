-- Times the native list_chunk against the SQL macro, on one thread. Run it from the repository root:
--   build/release/duckdb -no-agent < benchmark/list_chunk.sql
-- The queries read the last chunk, as DuckDB can tell the number of chunks without making them. The scan alone, which
-- both include, is timed first.
.read test/fixtures/macro.sql
.mode list
.headers off
SET threads = 1;
CREATE TABLE short_lists AS SELECT range(i, i + 10) AS l FROM range(5000000) t(i);
CREATE TABLE long_lists AS SELECT range(i, i + 10000) AS l FROM range(100) t(i);
CREATE TABLE string_lists AS SELECT list_transform(range(20), lambda x: 'a string too long to inline ' || (i + x)) AS l FROM range(200000) t(i);
.timer on
.print 5M lists of 10 BIGINTs, chunk size 3: scan, native, macro
SELECT max(l[-1]) FROM short_lists;
SELECT sum(len(list_chunk(l, 3)[-1])) FROM short_lists;
SELECT sum(len(list_chunk_sql(l, 3)[-1])) FROM short_lists;
.print 100 lists of 10k BIGINTs, chunk size 100: scan, native, macro
SELECT max(l[-1]) FROM long_lists;
SELECT sum(len(list_chunk(l, 100)[-1])) FROM long_lists;
SELECT sum(len(list_chunk_sql(l, 100)[-1])) FROM long_lists;
.print 200k lists of 20 strings, chunk size 4: scan, native, macro
SELECT max(l[-1]) FROM string_lists;
SELECT sum(len(list_chunk(l, 4)[-1])) FROM string_lists;
SELECT sum(len(list_chunk_sql(l, 4)[-1])) FROM string_lists;
