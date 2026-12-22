-- The SQL implementation from CLAUDE.md, an oracle for the native one
CREATE OR REPLACE TEMP MACRO list_chunk_sql(my_list, chunk_size) AS (
    CASE
        WHEN my_list IS NULL THEN NULL
        WHEN length(my_list) = 0 THEN []
        ELSE list_transform(
            generate_series(1, length(my_list), chunk_size),
            lambda i: my_list[i : i + chunk_size - 1]
        )
    END
);
