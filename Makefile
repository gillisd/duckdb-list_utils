PROJ_DIR := $(dir $(abspath $(lastword $(MAKEFILE_LIST))))

# Configuration of extension
EXT_NAME=list_utils
EXT_CONFIG=${PROJ_DIR}extension_config.cmake

# Stamp the build with the duckdb submodule's release tag, so that DuckDB's release binaries load the extension.
# DuckDB's distribution pipeline sets DUCKDB_VERSION instead.
ifeq ($(DUCKDB_VERSION)$(OVERRIDE_GIT_DESCRIBE),)
OVERRIDE_GIT_DESCRIBE = $(or $(shell scripts/duckdb-release-tag.sh),$(error Could not find the duckdb submodule's release tag))
endif

# CMake's default generator compiles one file at a time unless told otherwise. Ninja (GEN=ninja) decides for itself.
ifneq ($(GEN),ninja)
export CMAKE_BUILD_PARALLEL_LEVEL ?= $(or $(shell scripts/build-jobs.sh),$(error Could not tell how many files to compile at once))
endif

# Include the Makefile from extension-ci-tools. A plain clone has no submodules: make then checks them out with the rule
# below and starts over. It is -include because macOS's make 3.81 first reports a plain include's missing file.
-include extension-ci-tools/makefiles/duckdb_extension.Makefile

extension-ci-tools/makefiles/duckdb_extension.Makefile:
	git submodule update --init --depth 1
