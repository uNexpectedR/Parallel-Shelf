#!/usr/bin/env bash
# Runs the C++ and QML screen tests. Needs Qt 6.5+ (Qt 6.8+ recommended) with
# QtQuick, QtTest, and QtCore QML modules (QtCore Settings/StandardPaths need
# Qt 6.5+). Blocked Basecamp 0.4.1 modules (Qt.labs.platform, Qt.labs.settings,
# QtMultimedia) are not required.
# Qt.labs.folderlistmodel is used on Mac to list files in the view; tests
# fall back to Picker.qml if that module is missing.
# tests/TestFileBytes is a QFile QML plugin for qmltestrunner only (needs
# Qt6 Core/Gui/Qml headers). It is not packed in the lgx.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"

if [ -n "${QT_ROOT_DIR:-}" ]; then
  export PATH="$QT_ROOT_DIR/bin:$QT_ROOT_DIR/libexec:${PATH:-}"
  export PKG_CONFIG_PATH="$QT_ROOT_DIR/lib/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
  export LD_LIBRARY_PATH="$QT_ROOT_DIR/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
fi
export PATH="${PATH:-}:/usr/lib/qt6/libexec:/usr/lib/qt6/bin"

runner="$(command -v qmltestrunner6 || command -v qmltestrunner || echo /usr/lib/qt6/bin/qmltestrunner)"
qmake_bin="$(command -v qmake6 || command -v qmake)"

qt6_cflags_libs() {
  if pkg-config --exists "$@" 2>/dev/null; then
    pkg-config --cflags --libs "$@"
    return
  fi
  if [ -n "${QT_ROOT_DIR:-}" ]; then
    local flags="-I$QT_ROOT_DIR/include -L$QT_ROOT_DIR/lib -Wl,-rpath,$QT_ROOT_DIR/lib"
    local mod
    for mod in "$@"; do
      flags="$flags -I$QT_ROOT_DIR/include/$mod -l$mod"
    done
    printf '%s\n' "$flags"
    return
  fi
  pkg-config --cflags --libs "$@"
}

qt_core_flags="$(qt6_cflags_libs Qt6Core)"
qt_core_gui_flags="$(qt6_cflags_libs Qt6Core Qt6Gui)"
qt_core_network_flags="$(qt6_cflags_libs Qt6Core Qt6Network)"

plugin_dir="$repo/tests/TestFileBytes"
(cd "$plugin_dir" && "$qmake_bin" FileBytes.pro && make -j"$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)")

work=/tmp/parallel-shelf-tests
rm -rf "$work"
# On macOS Qt keeps the test organization's data under ~/Library even with
# HOME pointed at $work below, so files from an earlier run leak into this
# one. Clear only those two test folders (named after the test organization).
if [ "$(uname)" = "Darwin" ]; then
  rm -rf "$HOME/Library/Caches/parallel-shelf-tests" \
         "$HOME/Library/Application Support/parallel-shelf-tests"
fi
mkdir -p "$work/config" "$work/Downloads" "$work/Desktop" "$work/Documents" \
  "$work/picker-dir/ZetaFolder" "$work/picker-dir/AlphaFolder" \
  "$work/picker-recent/Downloads/Nested" "$work/picker-recent/Desktop" "$work/picker-recent/Documents" \
  "$work/Users/unexpectedr/Downloads"

# The real proof book: Farewell to Westphalia, FOSS edition (Creative Commons,
# published by Logos). 2276462 bytes, 381 pages, a NUL at byte 819. Cached
# between runs; the checksum pins the exact file the tests were written for.
book_url="https://logos.co/book/farewell-to-westphalia-foss-edition.pdf"
book_sha256="718c742072f31f5f2cf26f834c6feea52aa2deee86117aaff6b81f08944310c2"
book_cache="${PARALLEL_SHELF_TEST_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/parallel-shelf-tests}"
book="$book_cache/farewell-to-westphalia-foss-edition.pdf"
sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d" " -f1
  else shasum -a 256 "$1" | cut -d" " -f1; fi
}
if [ ! -f "$book" ] || [ "$(sha256_of "$book")" != "$book_sha256" ]; then
  mkdir -p "$book_cache"
  curl -fsSL --retry 3 -o "$book.part" "$book_url"
  if [ "$(sha256_of "$book.part")" != "$book_sha256" ]; then
    echo "run-ui: $book_url does not match the pinned checksum" >&2
    rm -f "$book.part"
    exit 1
  fi
  mv "$book.part" "$book"
fi
cp "$book" "$work/farewell-to-westphalia-foss-edition.pdf"
cp "$work/farewell-to-westphalia-foss-edition.pdf" \
   "$work/Users/unexpectedr/Downloads/farewell-to-westphalia-foss-edition.pdf"

# Real public-domain EPUB fixture: Pride and Prejudice (Project Gutenberg #1342, noimages).
# A copy is kept in tests/fixtures: Gutenberg often refuses or answers
# differently to requests from CI machines, which made this step fail at
# random. The download is only a fallback.
epub_url="https://www.gutenberg.org/ebooks/1342.epub.noimages"
epub_sha256="cb0d439ee71c4a14f18249759ad5bf1f753b201a298ccb0b10b53536bf5818b6"
epub_fixture="$here/fixtures/pride-and-prejudice-pg1342-noimages.epub"
epub_book="$book_cache/pride-and-prejudice-pg1342-noimages.epub"
if [ -f "$epub_fixture" ] && [ "$(sha256_of "$epub_fixture")" = "$epub_sha256" ]; then
  epub_book="$epub_fixture"
elif [ ! -f "$epub_book" ] || [ "$(sha256_of "$epub_book")" != "$epub_sha256" ]; then
  mkdir -p "$book_cache"
  curl -fsSL --retry 3 -o "$epub_book.part" "$epub_url"
  if [ "$(sha256_of "$epub_book.part")" != "$epub_sha256" ]; then
    echo "run-ui: $epub_url does not match the pinned checksum" \
         "(got $(wc -c < "$epub_book.part") bytes: $(head -c 60 "$epub_book.part" | tr -c '[:print:]' '.'))" >&2
    rm -f "$epub_book.part"
    exit 1
  fi
  mv "$epub_book.part" "$epub_book"
fi
cp "$epub_book" "$work/pride-and-prejudice-pg1342-noimages.epub"
cp "$work/pride-and-prejudice-pg1342-noimages.epub" \
   "$work/Users/unexpectedr/Downloads/pride-and-prejudice-pg1342-noimages.epub"

sound_flags=
[ "$(uname)" = Darwin ] && sound_flags="-framework AudioToolbox"
# shellcheck disable=SC2086
g++ -std=c++17 -fPIC -o "$work/path_guard" \
  -I"$repo/core/src" \
  "$here/path_guard.cpp" \
  $qt_core_flags -lz $sound_flags
"$work/path_guard"

# shellcheck disable=SC2086
g++ -std=c++17 -fPIC -o "$work/node_files" \
  -I"$repo/core/src" \
  "$here/node_files.cpp" \
  $qt_core_flags
"$work/node_files"

# shellcheck disable=SC2086
g++ -std=c++17 -fPIC -o "$work/sound_player" \
  -I"$repo/core/src" \
  "$here/sound_player.cpp" \
  $qt_core_flags $sound_flags
"$work/sound_player"

# shellcheck disable=SC2086
g++ -std=c++17 -fPIC -o "$work/recorded_voice" \
  -I"$repo/core/src" \
  "$here/recorded_voice.cpp" \
  $qt_core_flags -lz -lopus $sound_flags
"$work/recorded_voice" "$repo/core/voice/bagira-english-voice.zip"

# shellcheck disable=SC2086
g++ -std=c++17 -fPIC -o "$work/extras" \
  -I"$repo/core/src" \
  "$here/extras.cpp" \
  $qt_core_network_flags -lz $sound_flags
"$work/extras"

# shellcheck disable=SC2086
g++ -std=c++17 -fPIC -o "$work/read_pdf" \
  -I"$repo/core/src" \
  "$here/read_pdf.cpp" \
  $qt_core_flags
"$work/read_pdf" "$work/farewell-to-westphalia-foss-edition.pdf"

# shellcheck disable=SC2086
g++ -std=c++17 -fPIC -o "$work/fetch_dest" \
  -I"$repo/core/src" \
  "$here/fetch_dest.cpp" \
  $qt_core_flags
"$work/fetch_dest" mwgvu2lo-9qytof pdf

# shellcheck disable=SC2086
g++ -std=c++17 -fPIC -o "$work/open_bytes" \
  -I"$repo/core/src" \
  "$here/open_bytes.cpp" \
  $qt_core_flags
"$work/open_bytes" "$work/farewell-to-westphalia-foss-edition.pdf"

# shellcheck disable=SC2086
g++ -std=c++17 -fPIC -o "$work/hold_map" \
  -I"$repo/core/src" \
  "$here/hold_map.cpp" \
  $qt_core_flags
"$work/hold_map"

# shellcheck disable=SC2086
g++ -std=c++17 -fPIC -o "$work/held_memory" \
  -I"$repo/core/src" \
  "$here/held_memory.cpp" \
  $qt_core_flags
"$work/held_memory"

# shellcheck disable=SC2086
g++ -std=c++17 -fPIC -o "$work/incoming" \
  -I"$repo/core/src" \
  "$here/incoming.cpp" \
  $qt_core_flags
"$work/incoming"

# shellcheck disable=SC2086
g++ -std=c++17 -fPIC -o "$work/render_page" \
  -I"$repo/core/src" \
  "$here/render_page.cpp" \
  $qt_core_gui_flags -lz
"$work/render_page" "$work/farewell-to-westphalia-foss-edition.pdf"

# shellcheck disable=SC2086
g++ -std=c++17 -fPIC -o "$work/epub" \
  -I"$repo/core/src" \
  "$here/epub.cpp" \
  $qt_core_flags -lz
"$work/epub" "$work/pride-and-prejudice-pg1342-noimages.epub"

# zstd: pkg-config where it knows libzstd (Homebrew, most Linux), else the plain library name.
zstd_flags="$(pkg-config --cflags --libs libzstd 2>/dev/null || echo -lzstd)"
# shellcheck disable=SC2086
g++ -std=c++17 -fPIC -o "$work/lez_file" \
  -I"$repo/core/src" \
  "$here/lez_file.cpp" \
  $qt_core_network_flags $zstd_flags
"$work/lez_file"

# shellcheck disable=SC2086
g++ -std=c++17 -fPIC -o "$work/free_books" \
  -I"$repo/core/src" \
  "$here/free_books.cpp" \
  $qt_core_network_flags -lz
"$work/free_books"

# shellcheck disable=SC2086
g++ -std=c++17 -fPIC -o "$work/parallel_wiki" \
  -I"$repo/core/src" \
  "$here/parallel_wiki.cpp" \
  $qt_core_network_flags -lz
"$work/parallel_wiki"

export QML2_IMPORT_PATH="$repo/src/qml:$repo/tests${QML2_IMPORT_PATH:+:$QML2_IMPORT_PATH}"
export QML_IMPORT_PATH="$QML2_IMPORT_PATH"
export QT_QML_IMPORT_PATH="$QML2_IMPORT_PATH"
export HOME="$work"
export XDG_CONFIG_HOME="$work/config"
export QT_QPA_PLATFORM="${QT_QPA_PLATFORM:-offscreen}"

# Mac Basecamp: no QML_XHR_ALLOW_FILE_READ, and Storage cannot open Downloads.
# Prove open, FolderListModel size, then Share through parallel_shelf_core
# (view does not import tests/TestFileBytes; FakeBasecamp stands in for the core).
export QML_XHR_ALLOW_FILE_WRITE=1
unset QML_XHR_ALLOW_FILE_READ || true
"$runner" -import "$repo/src/qml" -import "$repo/tests" -input "$here/ui/tst_open_ui_qml.qml"
"$runner" -import "$repo/src/qml" -import "$repo/tests" -input "$here/ui/tst_filebytes_qml.qml"
"$runner" -import "$repo/src/qml" -import "$repo/tests" -input "$here/ui/tst_sandbox_bytes.qml"
"$runner" -import "$repo/src/qml" -import "$repo/tests" -input "$here/ui/tst_filebytes.qml"
"$runner" -import "$repo/src/qml" -import "$repo/tests" -input "$here/ui/tst_share_noxhr.qml"
unset QML_XHR_ALLOW_FILE_WRITE || true
"$runner" -import "$repo/src/qml" -import "$repo/tests" -input "$here/ui/tst_open_noxhr.qml"
export QML_XHR_ALLOW_FILE_WRITE=1

export QML_XHR_ALLOW_FILE_READ=1
"$runner" -import "$repo/src/qml" -import "$repo/tests" -input "$here/ui" "$@"
