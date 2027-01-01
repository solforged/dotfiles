# Keep Tern's bundled CLIs (omp, ovnfs) and native Tern.app CLI ahead on PATH.
# shellcheck shell=bash

for _tern_bin in \
  "/Applications/Tern.app/Contents/MacOS" \
  "$HOME/Library/Application Support/Tern/ovnfs/bin" \
  "$HOME/Library/Application Support/Tern/omp/bin"; do
  if [[ -d $_tern_bin ]]; then
    case ":$PATH:" in
      *":$_tern_bin:"*) ;;
      *) export PATH="$_tern_bin:$PATH" ;;
    esac
  fi
done
unset _tern_bin
