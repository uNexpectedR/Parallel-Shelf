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

plugin_dir="$repo/tests/TestFileBytes"
(cd "$plugin_dir" && "$qmake_bin" FileBytes.pro && make -j"$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)")

work=/tmp/parallel-shelf-tests
rm -rf "$work"
mkdir -p "$work/config" "$work/Downloads" "$work/Users/unexpectedr/Downloads"

# Same size as the 2.2 MB proof PDF, with a NUL in the first piece and 381
# /Type/Page tokens so Share/Open tests work without external store files.
proof="/cursor/stores/bc-a13b448c-7ad4-47f5-a01c-a53f4b3ed883/internal/farewell-to-westphalia-foss-edition.pdf"
if [ -f "$proof" ]; then
  cp "$proof" "$work/farewell-to-westphalia-foss-edition.pdf"
else
  python3 -c '
p = bytearray(2276462)
p[0:9] = b"%PDF-1.4\n"
p[819] = 0
pages = b"/Type/Page\n" * 381
p[1024:1024+len(pages)] = pages
open("/tmp/parallel-shelf-tests/farewell-to-westphalia-foss-edition.pdf", "wb").write(p)
'
fi
cp "$work/farewell-to-westphalia-foss-edition.pdf" \
   "$work/Users/unexpectedr/Downloads/farewell-to-westphalia-foss-edition.pdf"

# shellcheck disable=SC2086
g++ -std=c++17 -fPIC -o "$work/path_guard" \
  -I"$repo/core/src" \
  "$here/path_guard.cpp" \
  $qt_core_flags
"$work/path_guard"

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
g++ -std=c++17 -fPIC -o "$work/render_page" \
  -I"$repo/core/src" \
  "$here/render_page.cpp" \
  $qt_core_gui_flags
if [ -f "$proof" ]; then
  "$work/render_page" "$proof"
else
  "$work/render_page"
fi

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
"$runner" -import "$repo/src/qml" -import "$repo/tests" -input "$here/ui/tst_xhr_hang.qml"
"$runner" -import "$repo/src/qml" -import "$repo/tests" -input "$here/ui/tst_sandbox_bytes.qml"
"$runner" -import "$repo/src/qml" -import "$repo/tests" -input "$here/ui/tst_filebytes.qml"
"$runner" -import "$repo/src/qml" -import "$repo/tests" -input "$here/ui/tst_share_noxhr.qml"
unset QML_XHR_ALLOW_FILE_WRITE || true
"$runner" -import "$repo/src/qml" -import "$repo/tests" -input "$here/ui/tst_open_noxhr.qml"
export QML_XHR_ALLOW_FILE_WRITE=1

export QML_XHR_ALLOW_FILE_READ=1
"$runner" -import "$repo/src/qml" -import "$repo/tests" -input "$here/ui" "$@"
if [ -f /cursor/stores/bc-a13b448c-7ad4-47f5-a01c-a53f4b3ed883/media/open-0.48.0-page12.png ]; then
  python3 "$here/png_ink.py" \
    /cursor/stores/bc-a13b448c-7ad4-47f5-a01c-a53f4b3ed883/media/open-0.48.0-page12.png
fi
