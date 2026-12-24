#pragma once

// The one place the core's version is written. metadata.json, core/metadata.json
// and flake.nix must say the same; tests/packages.test.mjs checks they do.
#define PARALLEL_SHELF_VERSION "0.3.18"
#define PARALLEL_SHELF_USER_AGENT \
    "ParallelShelf/" PARALLEL_SHELF_VERSION " (+https://github.com/uNexpectedR/Parallel-Shelf)"
