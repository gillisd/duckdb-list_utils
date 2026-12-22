setup() { load helpers; }

@test "list_utils extension is loaded in the shell" {
	run sql "SELECT loaded FROM duckdb_extensions() WHERE extension_name = 'list_utils';"
	[ "$status" -eq 0 ]
	[ "$output" = "true" ]
}
