#pragma once

#include "duckdb_cpp.hpp"

namespace duckdb {

namespace list_utils {

//! list_chunk(list, chunk_size): splits a list into consecutive lists of `chunk_size` elements
struct ListChunk {
	static void Register(cxx::Extension &extension, cxx::Context &context);
};

} // namespace list_utils

} // namespace duckdb
