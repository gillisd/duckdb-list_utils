# duckdb-list_utils

This project aims to supply some missing list utility functions to duckdb via a native extension

Some rules:
1. Always commit forward, and never rewrite history. This means never amend or destructive rebase. 
2. Always reference the material in references. There is an example project of a duckdb gzip extension that you can use as a template in this project's references dir. Additionally, that project has its own references dir, which contains the full duckdb source code as well as duckdb-avro extension.


## TASK 1
The first function you are to implement is called `list_chunk`. It function similarly to ruby's Enumerable#each_slice. Here is a (slow) implementation using pure sql and series in duckdb:


```
CREATE OR REPLACE TEMP MACRO list_chunk(my_list, chunk_size) AS (
    CASE
        WHEN my_list IS NULL THEN NULL
        WHEN length(my_list) = 0 THEN []
        ELSE list_transform(
            generate_series(1, length(my_list), chunk_size),
            lambda i: my_list[i : i + chunk_size - 1]
        )
    END
);
```

You are to implement this as a native duckdb extension, so that it's lighting fast. Reference the duckdb source extensively to look at how other list functions are implemented for guidance.

You can use the slow sql function and ruby's enumerable as testing oracles. Testing should follow same structure as duckdb-gzip in references/.


