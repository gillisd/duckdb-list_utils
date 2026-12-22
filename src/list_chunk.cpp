#include "list_chunk.hpp"

#include <algorithm>
#include <cstdint>
#include <string>
#include <vector>

namespace duckdb {

namespace list_utils {

namespace {

cxx::LogicalType ListOf(cxx::Factory &factory, const cxx::LogicalType &child) {
	std::vector<cxx::TypeParam> params;
	params.emplace_back(factory.CreateValue(child));
	return factory.CreateType(cxx::LogicalTypeId::LIST, params);
}

void ResolveTypes(cxx::ScalarFunction::ResolveTypesInput &input) {
	auto &factory = input.GetContext().GetFactory();
	const auto type = input.GetArgType(0);
	switch (type.GetTypeId()) {
	case cxx::LogicalTypeId::LIST:
		input.SetReturnType(ListOf(factory, type));
		break;
	case cxx::LogicalTypeId::ARRAY:
		input.SetReturnType(ListOf(factory, ListOf(factory, type.GetArrayChildType())));
		break;
	case cxx::LogicalTypeId::SQLNULL:
	case cxx::LogicalTypeId::UNKNOWN:
		// an untyped NULL, or a prepared statement's parameter, which is bound again once its type is known
		input.SetReturnType(type);
		break;
	default:
		throw cxx::InvalidInputException("list_chunk: expected a list, got " + type.ToText());
	}
}

//! Reads where each row's elements are in the child vector, for a LIST or an ARRAY vector
class ListReader {
public:
	explicit ListReader(const cxx::Vector &vector) : view(vector.GetView()), child(vector.GetChild(0)) {
		const auto type = vector.GetLogicalType();
		if (type.GetTypeId() == cxx::LogicalTypeId::ARRAY) {
			array_size = type.GetArraySize();
		}
	}

	auto IsValid(cxx::idx_t row) const -> bool {
		return view.IsValid(row);
	}

	auto GetEntry(cxx::idx_t row) const -> cxx::list_entry_t {
		const auto index = view.SelAt(row);
		if (array_size != 0) {
			// an ARRAY has no entries: its rows' elements follow each other
			return {index * array_size, array_size};
		}
		return view.Data<cxx::list_entry_t>()[index];
	}

	//! The elements that the entries are ranges of
	auto GetChild() const -> const cxx::Vector & {
		return child;
	}

private:
	cxx::VectorView view;
	//! Declared after view: taking the view can flatten the vector a dictionary selects from, which replaces its child
	cxx::Vector child;
	//! 0 for a LIST; an ARRAY has at least one element
	cxx::idx_t array_size = 0;
};

//! The number of chunks a list is split into; rounds up without overflowing
uint64_t ChunkCount(uint64_t length, uint64_t chunk_size) {
	return length / chunk_size + (length % chunk_size != 0 ? 1 : 0);
}

//! Writes only list entries: the chunks are ranges of the input's own elements, which the result shares
void Execute(cxx::ScalarFunction::ExecInput &input) {
	const auto row_count = input.GetRowCount();
	auto result = input.GetResult();
	auto validity = result.GetValidityMutable();
	if (result.GetLogicalType().GetTypeId() != cxx::LogicalTypeId::LIST) {
		// the argument is an untyped NULL
		validity.SetAllInvalid(row_count);
		return;
	}

	const auto chunk_sizes = input.GetArg(1);
	if (chunk_sizes.GetVectorType() == cxx::VectorType::OTHER) {
		// a sequence, such as range() produces, has no view; a LIST or ARRAY vector always has one
		chunk_sizes.Flatten();
	}
	const ListReader lists(input.GetArg(0));
	const auto size_view = chunk_sizes.GetView();
	const auto sizes = size_view.Data<int64_t>();

	// first place every row's chunks, to know how many there are
	auto result_entries = result.GetDataMutable<cxx::list_entry_t>();
	cxx::idx_t chunk_count = 0;
	for (cxx::idx_t row = 0; row < row_count; row++) {
		if (!lists.IsValid(row) || !size_view.IsValid(row)) {
			validity.SetInvalid(row);
			result_entries[row] = {chunk_count, 0};
			continue;
		}
		const auto chunk_size = sizes[size_view.SelAt(row)];
		if (chunk_size < 1) {
			throw cxx::InvalidInputException("list_chunk: chunk size must be at least 1, got " +
			                                 std::to_string(chunk_size));
		}
		const auto length = lists.GetEntry(row).length;
		result_entries[row] = {chunk_count, ChunkCount(length, static_cast<uint64_t>(chunk_size))};
		chunk_count += result_entries[row].length;
	}

	auto chunks = result.GetChild(0);
	chunks.SetSize(chunk_count);
	auto chunk_entries = chunks.GetDataMutable<cxx::list_entry_t>();
	for (cxx::idx_t row = 0; row < row_count; row++) {
		const auto row_chunks = result_entries[row];
		if (row_chunks.length == 0) {
			continue;
		}
		const auto chunk_size = static_cast<uint64_t>(sizes[size_view.SelAt(row)]);
		auto [offset, remaining] = lists.GetEntry(row);
		for (cxx::idx_t chunk = row_chunks.offset; chunk < row_chunks.offset + row_chunks.length; chunk++) {
			const auto length = std::min(chunk_size, remaining);
			chunk_entries[chunk] = {offset, length};
			offset += length;
			remaining -= length;
		}
	}

	chunks.GetChild(0).Reference(lists.GetChild());
}

} // namespace

void ListChunk::Register(cxx::Extension &extension, cxx::Context &context) {
	auto &factory = context.GetFactory();
	const auto any = factory.CreateType(cxx::LogicalTypeId::ANY);

	auto list_chunk = cxx::ScalarFunction::Create(factory);
	list_chunk.SetName("list_chunk").SetResolveTypesCallback(ResolveTypes).SetExecCallback(Execute);
	list_chunk.GetSignature()
	    .AddParameter("list", any)
	    .AddParameter("chunk_size", factory.CreateType(cxx::LogicalTypeId::BIGINT))
	    .SetReturnType(any);
	list_chunk.GetDocs()
	    .SetDescription("Splits `list` into consecutive lists of `chunk_size` elements; the last one holds the rest.")
	    .AddExample("", "list_chunk([1, 2, 3, 4, 5], 2)")
	    .AddCategory("list");
	extension.Register(list_chunk);
}

} // namespace list_utils

} // namespace duckdb
