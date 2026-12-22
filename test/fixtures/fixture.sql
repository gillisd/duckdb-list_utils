-- 1000 lists of 0 to 22 elements. Every 11th list and every 5th element is NULL.
CREATE TABLE fixture AS
SELECT
	id::INTEGER AS id,
	CASE WHEN id % 11 = 10 THEN NULL
	ELSE list_transform(range(id % 23), lambda x: CASE WHEN x % 5 = 4 THEN NULL ELSE (id * 100 + x)::INTEGER END)
	END AS l
FROM range(1000) t(id);
