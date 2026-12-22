# Compares list_chunk with the SQL macro it replaces and with Ruby's each_slice
setup() {
	load helpers
	MACRO="$(cat "$REPO_ROOT/test/fixtures/macro.sql")"
}

@test "list_chunk matches the SQL macro" {
	run sql "$MACRO
		SELECT count(*), count(*) FILTER (list_chunk(l, s) IS DISTINCT FROM list_chunk_sql(l, s))
		FROM fixture, range(1, 26) sizes(s);"
	[ "$status" -eq 0 ]
	[ "$output" = "25000,0" ]
}

@test "list_chunk matches the SQL macro on strings" {
	run sql "$MACRO
		SELECT count(*), count(*) FILTER (list_chunk(l, s) IS DISTINCT FROM list_chunk_sql(l, s))
		FROM (SELECT l::VARCHAR[] AS l FROM fixture), range(1, 26) sizes(s);"
	[ "$status" -eq 0 ]
	[ "$output" = "25000,0" ]
}

@test "list_chunk matches Ruby's each_slice" {
	command -v ruby || skip "needs ruby"
	# both print nested lists of integers the same way
	ruby -e '(0..40).each { |n| (1..12).each { |s| p (1..n).each_slice(s).to_a } }' > "$BATS_TEST_TMPDIR/ruby"
	"$DUCKDB" -no-agent -list -noheader -c "SELECT list_chunk(range(1, n + 1), s) FROM range(41) a(n), range(1, 13) b(s) ORDER BY n, s;" \
		> "$BATS_TEST_TMPDIR/duckdb"
	[ "$(wc -l < "$BATS_TEST_TMPDIR/ruby")" -eq 492 ]
	diff "$BATS_TEST_TMPDIR/ruby" "$BATS_TEST_TMPDIR/duckdb"
}

@test "unlike the macro, list_chunk does not drop the list for a chunk size of 0" {
	run sql "$MACRO SELECT list_chunk_sql([1, 2, 3], 0);"
	[ "$status" -eq 0 ]
	[ "$output" = "[]" ]
	run sql "SELECT list_chunk([1, 2, 3], 0);"
	[ "$status" -ne 0 ]
	[[ "$output" == *"list_chunk: chunk size must be at least 1, got 0"* ]]
}

@test "unlike the macro, list_chunk of an empty list and a NULL chunk size is NULL" {
	run sql "$MACRO SELECT list_chunk_sql([]::INTEGER[], NULL), list_chunk([]::INTEGER[], NULL) IS NULL;"
	[ "$status" -eq 0 ]
	[ "$output" = "[],true" ]
}
