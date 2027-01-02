# Keep native Tern.app CLI on PATH (omp and ovnfs are managed by mise).
# shellcheck shell=bash

_tern_bin="/Applications/Tern.app/Contents/MacOS"
if [[ -d $_tern_bin ]]; then
  case ":$PATH:" in
    *":$_tern_bin:"*) ;;
    *) export PATH="$_tern_bin:$PATH" ;;
  esac
fi
unset _tern_bin
