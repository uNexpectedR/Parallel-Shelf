# Isolate pdftoppm, pdftotext, pdfinfo and the shared libraries they need in $out/lib/bin.
# logos-module-builder packs $out/lib into the lgx variant root, so a file
# in $out/lib sits BESIDE the plugin. Mac 0.43.0 crash-opened because
# logoscore dlopened libpoppler next to parallel_shelf_core_plugin.dylib.
# metadata include copies pdftoppm/pdftotext/pdfinfo into $out/lib; this hook moves them
# under bin/ with their dylibs, then deletes the copies next to the plugin.
echo "Staging pdftoppm, pdftotext and pdfinfo into lib/bin (not beside the plugin)..."
mkdir -p "$out/lib/bin"

# Bagira's English lines (src/recorded_voice.h), in a folder of their own beside the plugin.
mkdir -p "$out/lib/voice"
cp "$src/voice/bagira-english-voice.zip" "$src/voice/CREDITS.txt" "$out/lib/voice/"

stage_poppler_bin() {
  local tool="$1"
  local src=""
  local cand
  for cand in \
      "$out/lib/bin/$tool" \
      "$out/lib/$tool" \
      "$out/bin/$tool" \
      "$(command -v "$tool" || true)"; do
    if [ -n "$cand" ] && [ -e "$cand" ]; then
      src="$cand"
      break
    fi
  done
  if [ -z "$src" ]; then
    echo "stage-pdftoppm: $tool not found (poppler_utils runtime + include)" >&2
    exit 1
  fi
  if [ -f "$src" ] && [ "$(head -c 2 "$src" 2>/dev/null || true)" = "#!" ]; then
    local wrapped
    wrapped=$(grep -oE "/nix/store/[^[:space:]\"]+/(\.${tool}-wrapped|${tool})" "$src" | tail -n1 || true)
    if [ -z "$wrapped" ] || [ ! -e "$wrapped" ]; then
      echo "stage-pdftoppm: wrapProgram script but no wrapped binary in $src" >&2
      exit 1
    fi
    src="$wrapped"
  fi
  if [ "$(readlink -f "$src")" != "$(readlink -f "$out/lib/bin/$tool" 2>/dev/null || true)" ]; then
    cp -Lf "$src" "$out/lib/bin/$tool"
  fi
  chmod u+w "$out/lib/bin/$tool"
  chmod +x "$out/lib/bin/$tool"
  # Never leave poppler binaries beside the plugin.
  rm -f "$out/lib/$tool"
}

stage_poppler_bin pdftoppm
stage_poppler_bin pdftotext
stage_poppler_bin pdfinfo

copy_one_lib() {
  local lib="$1"
  [ -f "$lib" ] || return 0
  local name
  name=$(basename "$lib")
  case "$name" in
    ld-linux*|ld-musl*|libc.so*|libm.so*|libpthread.so*|libdl.so*|librt.so*|libgcc_s.so*|libstdc++.so*)
      return 0
      ;;
  esac
  # Only next to pdftoppm/pdftotext in bin/, never $out/lib (plugin load path).
  if [ ! -e "$out/lib/bin/$name" ]; then
    cp -Lf "$lib" "$out/lib/bin/$name" || true
  fi
  chmod u+w "$out/lib/bin/$name" 2>/dev/null || true
}

if command -v ldd >/dev/null 2>&1 && ldd "$out/lib/bin/pdftoppm" >/dev/null 2>&1; then
  pass=0
  while [ "$pass" -lt 6 ]; do
    pass=$((pass + 1))
    for so in "$out/lib/bin/pdftoppm" "$out/lib/bin/pdftotext" "$out/lib/bin/pdfinfo" "$out/lib/bin/"*.so*; do
      [ -f "$so" ] || continue
      ldd "$so" 2>/dev/null | awk '/=> \// {print $3} /^\// {print $1}' | while read -r lib; do
        case "$lib" in
          /lib/*|/lib64/*|/usr/lib/*|*/ld-linux*) continue ;;
        esac
        copy_one_lib "$lib"
      done
    done
  done
  if command -v patchelf >/dev/null 2>&1; then
    patchelf --set-rpath '$ORIGIN' "$out/lib/bin/pdftoppm" || true
    patchelf --set-rpath '$ORIGIN' "$out/lib/bin/pdftotext" || true
    patchelf --set-rpath '$ORIGIN' "$out/lib/bin/pdfinfo" || true
    for so in "$out/lib/bin/"*.so*; do
      [ -f "$so" ] || continue
      patchelf --set-rpath '$ORIGIN' "$so" || true
    done
  fi
elif command -v otool >/dev/null 2>&1; then
  pass=0
  while [ "$pass" -lt 6 ]; do
    pass=$((pass + 1))
    for bin in "$out/lib/bin/pdftoppm" "$out/lib/bin/pdftotext" "$out/lib/bin/pdfinfo" "$out/lib/bin/"*.dylib; do
      [ -f "$bin" ] || continue
      otool -L "$bin" 2>/dev/null | awk '/compatibility/ {print $1}' | while read -r lib; do
        case "$lib" in
          /usr/lib/*|/System/*|@*|lib*) continue ;;
        esac
        [ -f "$lib" ] || continue
        copy_one_lib "$lib"
        name=$(basename "$lib")
        install_name_tool -change "$lib" "@loader_path/$name" "$bin" 2>/dev/null || true
      done
    done
  done
  for dylib in "$out/lib/bin/"*.dylib; do
    [ -f "$dylib" ] || continue
    name=$(basename "$dylib")
    install_name_tool -id "@loader_path/$name" "$dylib" 2>/dev/null || true
  done
  install_name_tool -add_rpath "@loader_path" "$out/lib/bin/pdftoppm" 2>/dev/null || true
  install_name_tool -add_rpath "@loader_path" "$out/lib/bin/pdftotext" 2>/dev/null || true
  install_name_tool -add_rpath "@loader_path" "$out/lib/bin/pdfinfo" 2>/dev/null || true
fi

rm -f "$out/lib/pdftoppm" "$out/lib/pdftotext" "$out/lib/pdfinfo"
find "$out/lib" -maxdepth 1 -name 'libpoppler*' -delete 2>/dev/null || true
if [ -e "$out/lib/pdftoppm" ] || [ -e "$out/lib/pdftotext" ] || [ -e "$out/lib/pdfinfo" ]; then
  echo "stage-pdftoppm: poppler binary still beside the plugin in $out/lib" >&2
  exit 1
fi
beside=$(find "$out/lib" -maxdepth 1 \( -name pdftoppm -o -name pdftotext -o -name pdfinfo -o -name 'libpoppler*' \) -print)
if [ -n "$beside" ]; then
  echo "stage-pdftoppm: poppler still beside the plugin in $out/lib:" >&2
  echo "$beside" >&2
  ls -l "$out/lib" >&2 || true
  exit 1
fi
for tool in pdftoppm pdftotext pdfinfo; do
  if [ ! -x "$out/lib/bin/$tool" ]; then
    echo "stage-pdftoppm: failed to install $out/lib/bin/$tool" >&2
    exit 1
  fi
done
echo "stage-pdftoppm: bin=$out/lib/bin/pdftoppm,$out/lib/bin/pdftotext,$out/lib/bin/pdfinfo"
ls -l "$out/lib/bin/pdftoppm" "$out/lib/bin/pdftotext" "$out/lib/bin/pdfinfo" >&2 || true
file "$out/lib/bin/pdftoppm" "$out/lib/bin/pdftotext" "$out/lib/bin/pdfinfo" >&2 || true
ls "$out/lib/bin" >&2 || true
