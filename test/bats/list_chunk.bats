setup() { load helpers; }

@test "list_chunk of a list of T returns a list of lists of T" {
	run sql "SELECT DISTINCT typeof(list_chunk(l, 3)) FROM fixture;"
	[ "$status" -eq 0 ]
	[ "$output" = "INTEGER[][]" ]
}

@test "flattening the chunks gives the list back" {
	run sql "SELECT count(*), count(l) FROM fixture WHERE flatten(list_chunk(l, 3)) IS NOT DISTINCT FROM l;"
	[ "$status" -eq 0 ]
	[ "$output" = "1000,910" ]
}

@test "list_chunk rejects a chunk size below 1" {
	run sql "SELECT list_chunk(l, 0) FROM fixture;"
	[ "$status" -ne 0 ]
	[[ "$output" == *"Invalid Input Error: list_chunk: chunk size must be at least 1, got 0"* ]]
}
