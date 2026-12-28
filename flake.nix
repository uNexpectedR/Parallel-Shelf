{
  description = "Parallel Shelf — a public library in Logos Basecamp.";

  nixConfig = {
    extra-substituters = [ "https://cache.nix.logos.co/public" ];
    extra-trusted-public-keys = [ "public:l4HrXgL4nw246+LBh2SOJyhz64BoGegOYLheT/iIAPU=" ];
  };

  inputs = {
    logos-module-builder.url = "github:logos-co/logos-module-builder";
    delivery_module = {
      url = "github:logos-co/logos-delivery-module/v0.4.0";
      inputs.logos-module-builder.follows = "logos-module-builder";
    };
    storage_module = {
      url = "github:logos-co/logos-storage-module/v3.1.0";
      inputs.logos-module-builder.follows = "logos-module-builder";
    };
    rln_module = {
      url = "github:logos-co/logos-rln-module/3ecb3ee35697700d90d9b1d004cfd5c2e2064358";
    };
    parallel_shelf_core = {
      url = "path:./core";
      inputs.logos-module-builder.follows = "logos-module-builder";
    };
  };

  outputs = inputs@{ logos-module-builder, ... }:
    let
      # View: type ui_qml, empty main, no IComponent. Same open path as 0.14.0.
      # Bytes: parallel_shelf_core (type:core) in a Logos host process.
      ui = logos-module-builder.lib.mkLogosQmlModule {
        src = ./.;
        configFile = ./metadata.json;
        flakeInputs = inputs;
      };
      core = logos-module-builder.lib.mkLogosModule {
        src = ./core;
        configFile = ./core/metadata.json;
        flakeInputs = inputs;
        postInstall = builtins.readFile ./core/nix/stage-pdftoppm.sh;
      };
      nixpkgs = logos-module-builder.inputs.nixpkgs;
      inherit (nixpkgs) lib;
      lgxFor = system:
        logos-module-builder.inputs.nix-bundle-lgx.inputs.logos-package.packages.${system}.lgx;
      check = system: sysPkgs:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          lgxCli = lgxFor system;
          checkLgx = pkgs.writeText "check-lgx-open.py" ''
            import json, os, re, tarfile, sys
            path = os.environ["PKG"]
            with tarfile.open(path, "r:gz") as tar:
                names = tar.getnames()
                bad = [n for n in names if n.startswith("./") or n.startswith("/")]
                if bad:
                    raise SystemExit("tar members still have a ./ or absolute prefix: " + repr(bad[:8]))
                native = [
                    n for n in names
                    if n.endswith(".so") or n.endswith(".dylib") or n.endswith(".dll")
                    or "libfilebytesplugin" in n
                    or "parallel_shelf_plugin" in n
                ]
                if native:
                    raise SystemExit("ui_qml package must not ship a native plugin: " + repr(native))
                qml_main = [n for n in names if n.endswith("Main.qml")]
                if not qml_main:
                    raise SystemExit("Main.qml missing from lgx: " + repr(names[:40]))
                plugin_qmldir = []
                for n in names:
                    if not n.endswith("qmldir"):
                        continue
                    raw = tar.extractfile(n).read().decode("utf-8", "replace")
                    for line in raw.splitlines():
                        s = line.strip()
                        if s.startswith("plugin") or s.startswith("optional plugin"):
                            plugin_qmldir.append(n + ": " + line)
                if plugin_qmldir:
                    raise SystemExit("qmldir plugin line would crash-open or block import: " + repr(plugin_qmldir))
                blocked_imports = []
                blocked_re = re.compile(r"\bimport\s+(Qt\.labs\.platform|Qt\.labs\.settings|QtMultimedia)\b")
                for n in names:
                    if not n.endswith(".qml"):
                        continue
                    raw = tar.extractfile(n).read().decode("utf-8", "replace")
                    for m in blocked_re.finditer(raw):
                        blocked_imports.append(n + ": " + m.group(1))
                if blocked_imports:
                    raise SystemExit("ui_qml package contains blocked Basecamp 0.4.1 Qt imports: " + repr(blocked_imports))
                mf = json.load(tar.extractfile("manifest.json"))
                if mf.get("type") != "ui_qml":
                    raise SystemExit("manifest type is %r, want ui_qml" % (mf.get("type"),))
                if mf.get("version") != "0.4.3":
                    raise SystemExit("manifest version is %r, want 0.4.3" % (mf.get("version"),))
                main = mf.get("main")
                if main not in (None, "", {}):
                    raise SystemExit("manifest main must be empty for in-process QML open, got %r" % (main,))
                deps = mf.get("dependencies") or []
                if {"name": "parallel_shelf_core", "version": ">=0.4.3"} not in deps:
                    raise SystemExit("view must depend on parallel_shelf_core 0.4.3 or newer, got %r" % (deps,))
                print("openLgx type=ui_qml version=0.4.3 main=empty native=0 qml=" + qml_main[0], file=sys.stderr)
          '';
          extractVariant = ''
            variant=$(tar -tzf "$work/pkg.lgx" \
              | sed 's|^\./||' \
              | awk -F/ '$1=="variants" && $2!="" {print $2}' \
              | sort -u)
            if [ -z "$variant" ] || [ "$(printf '%s\n' "$variant" | grep -c .)" -ne 1 ]; then
              echo "lgx-check: expected one platform variant, got: ''${variant:-none}" >&2
              tar -tzf "$work/pkg.lgx" >&2
              exit 1
            fi
            case "$variant" in
              linux-amd64|linux-amd64-dev|linux-arm64|linux-arm64-dev|darwin-arm64|darwin-arm64-dev) ;;
              *) echo "lgx-check: unexpected variant $variant" >&2; exit 1 ;;
            esac
            # Basecamp 0.4.1 merges the root assets/ into the install dir and
            # re-hashes it; a variant file under assets/ next to root assets
            # (icon + lidl) can never match, so the install is refused as
            # "modified or damaged". Keep the icon out of assets/ (metadata icon).
            # List once to a file: grep -q on a pipe can SIGPIPE tar under pipefail.
            tar -tzf "$work/pkg.lgx" | sed 's|^\./||' > "$work/members.txt"
            if grep -q '^assets/[^/]' "$work/members.txt" \
               && grep -qE '^variants/[^/]+/assets/[^/]+' "$work/members.txt"; then
              echo "lgx-check: variant files under assets/ collide with the package root assets:" >&2
              grep -E '^variants/[^/]+/assets/' "$work/members.txt" >&2
              exit 1
            fi
            lgx verify "$work/pkg.lgx"
            lgx extract "$work/pkg.lgx" --variant "$variant" --output "$work/extracted"
            echo "lgx extract --variant $variant ok" >&2
          '';
          verifyLgx = drv:
            pkgs.runCommand "${drv.name}-open-check" {
              nativeBuildInputs = [ pkgs.python3 pkgs.gnutar pkgs.gzip lgxCli ];
            } ''
              set -euo pipefail
              mkdir -p "$out"
              src="${drv}"
              if [ -d "$src" ]; then
                files=( "$src"/*.lgx )
              else
                files=( "$src" )
              fi
              if [ ''${#files[@]} -eq 0 ]; then
                echo "open-check: no .lgx in $src" >&2
                ls -la "$src" >&2 || true
                exit 1
              fi
              for lgxsrc in "''${files[@]}"; do
                PKG="$lgxsrc" python3 ${checkLgx}
                work=$(mktemp -d)
                cp "$lgxsrc" "$work/pkg.lgx"
                ${extractVariant}
                find "$work/extracted" -name 'Main.qml' | grep -q . \
                  || { echo "open-check: Main.qml missing after lgx extract" >&2; find "$work/extracted" >&2; exit 1; }
                natives=$(find "$work/extracted" \( -name '*.so' -o -name '*.dylib' -o -name '*.dll' \) -print || true)
                if [ -n "$natives" ]; then
                  echo "ui_qml extract must not contain a native plugin: $natives" >&2
                  exit 1
                fi
                rm -rf "$work"
                cp "$lgxsrc" "$out/$(basename "$lgxsrc")"
              done
            '';
          verifyCoreLgx = drv:
            pkgs.runCommand "${drv.name}-extract-check" {
              nativeBuildInputs = [ pkgs.python3 pkgs.gnutar pkgs.gzip lgxCli ];
            } ''
              set -euo pipefail
              mkdir -p "$out"
              src="${drv}"
              if [ -d "$src" ]; then
                files=( "$src"/*.lgx )
              else
                files=( "$src" )
              fi
              if [ ''${#files[@]} -eq 0 ]; then
                echo "core-extract: no .lgx in $src" >&2
                ls -la "$src" >&2 || true
                exit 1
              fi
              for lgxsrc in "''${files[@]}"; do
                work=$(mktemp -d)
                cp "$lgxsrc" "$work/pkg.lgx"
                ${extractVariant}
                plugin=$(find "$work/extracted" \( -name 'parallel_shelf_core_plugin.so' -o -name 'parallel_shelf_core_plugin.dylib' \) | head -n1)
                if [ -z "$plugin" ]; then
                  echo "core-extract: parallel_shelf_core_plugin missing after lgx extract --variant $variant" >&2
                  find "$work/extracted" >&2 || true
                  exit 1
                fi
                echo "core-extract plugin=$plugin" >&2
                plugdir=$(dirname "$plugin")
                find "$work/extracted" \( -name pdftoppm -o -name pdftotext -o -name pdfinfo -o -name 'libpoppler*' \) >&2 || true
                beside=$(find "$plugdir" -maxdepth 1 \( -name pdftoppm -o -name pdftotext -o -name pdfinfo -o -name 'libpoppler*' \) -print)
                if [ -n "$beside" ]; then
                  echo "core-extract: pdftoppm/pdftotext/pdfinfo/libpoppler must not sit beside the plugin in $plugdir" >&2
                  echo "$beside" >&2
                  ls -l "$plugdir" >&2 || true
                  exit 1
                fi
                for tool in pdftoppm pdftotext pdfinfo; do
                  bin=$(find "$work/extracted" -path "*/bin/$tool" -type f | head -n1)
                  if [ -z "$bin" ]; then
                    echo "core-extract: $tool missing from bin/ after lgx extract --variant $variant" >&2
                    find "$work/extracted" >&2 || true
                    exit 1
                  fi
                  if head -c 2 "$bin" | grep -q '^#!'; then
                    echo "core-extract: $tool is still a wrapProgram script: $bin" >&2
                    exit 1
                  fi
                  echo "core-extract $tool=$bin" >&2
                done
                rm -rf "$work"
                cp "$lgxsrc" "$out/$(basename "$lgxsrc")"
              done
            '';
          corePkgs = core.packages.${system} or {};
        in sysPkgs // lib.optionalAttrs (sysPkgs ? lgx) {
          lgx = verifyLgx sysPkgs.lgx;
        } // lib.optionalAttrs (sysPkgs ? lgx-portable) {
          lgx-portable = verifyLgx sysPkgs.lgx-portable;
        } // lib.optionalAttrs (corePkgs ? lgx) {
          core-lgx = verifyCoreLgx corePkgs.lgx;
        } // lib.optionalAttrs (corePkgs ? lgx-portable) {
          core-lgx-portable = verifyCoreLgx corePkgs.lgx-portable;
        };
    in ui // {
      packages = lib.mapAttrs check ui.packages;
    };
}
