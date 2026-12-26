#!/bin/bash

PROJECT_NAME='iina'

# universal | arm64 | x86_64
ARCH="universal"
DYLIB_VERSION="latest"
# github | iina (use iina to get the binary included in the latest release)
YT_DLP_SOURCE="github"
PARALLEL_DOWNLOADS=5
SKIP_PLUGINS=false

DYLIBS_DOWNLOAD_PATH="https://iina.io/dylibs/${DYLIB_VERSION}/${ARCH}"
YT_DLP_DOWNLOAD_PATH="https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp_macos"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

printUsageHelp() {
  echo
  echo -e "${BLUE}Usage:${NC}"
  echo -e "    ${GREEN}$0 [-h|--help]:${NC}           Displays this help message"
  echo -e "    ${GREEN}$0 [--arch] <ARCH>:${NC}       Architecture to download dylibs for: universal | arm64 | x86_64"
  echo -e "    ${GREEN}$0 [--version] <VERSION>:${NC} Dylib version to download (default: latest)"
  echo -e "    ${GREEN}$0 [--yt-dlp-src] <SRC>:${NC}  Source to download youtube-dl from: github | iina"
  echo -e "    ${GREEN}$0 [--parallel] <N>:${NC}      Number of parallel downloads (default: 5)"
  echo -e "    ${GREEN}$0 [--skip-plugins]:${NC}      Skip downloading official plugins"
  echo
}

realpath() (
  OURPWD=$PWD
  cd "$(dirname "$1")" || exit
  LINK=$(readlink "$(basename "$1")")
  while [ "$LINK" ]; do
    cd "$(dirname "$LINK")" || exit
    LINK=$(readlink "$(basename "$1")")
  done
  REALPATH="$PWD/$(basename "$1")"
  cd "$OURPWD" || exit
  echo "$REALPATH"
)

while [[ $# -gt 0 ]]; do
  case "$1" in
  -h | --help)
    printUsageHelp
    exit 0
    ;;
  --arch)
    if [[ -z "$2" || "$2" == -* ]]; then
      echo -e "${RED}You need to specify an architecture when using --arch${NC}" >&2
      printUsageHelp
      exit 1
    fi
    ARCH=$2
    shift 2
    ;;
  --arch=*)
    ARCH=${1#*=}
    if [[ -z "$ARCH" ]]; then
      echo -e "${RED}You need to specify an architecture when using --arch${NC}" >&2
      printUsageHelp
      exit 1
    fi
    shift
    ;;
  --version)
    if [[ -z "$2" || "$2" == -* ]]; then
      echo -e "${RED}You need to specify a dylib version when using --version${NC}" >&2
      printUsageHelp
      exit 1
    fi
    DYLIB_VERSION=$2
    shift 2
    ;;
  --version=*)
    DYLIB_VERSION=${1#*=}
    if [[ -z "$DYLIB_VERSION" ]]; then
      echo -e "${RED}You need to specify a dylib version when using --version${NC}" >&2
      printUsageHelp
      exit 1
    fi
    shift
    ;;
  --yt-dlp-src)
    if [[ -z "$2" || "$2" == -* ]]; then
      echo -e "${RED}You need to specify a source when using --yt-dlp-src${NC}" >&2
      printUsageHelp
      exit 1
    fi
    YT_DLP_SOURCE=$2
    shift 2
    ;;
  --yt-dlp-src=*)
    YT_DLP_SOURCE=${1#*=}
    if [[ -z "$YT_DLP_SOURCE" ]]; then
      echo -e "${RED}You need to specify a source when using --yt-dlp-src${NC}" >&2
      printUsageHelp
      exit 1
    fi
    shift
    ;;
  --parallel)
    if [[ -z "$2" || "$2" == -* ]]; then
      echo -e "${RED}You need to specify a number of parallel downloads when using --parallel${NC}" >&2
      printUsageHelp
      exit 1
    fi
    PARALLEL_DOWNLOADS=$2
    shift 2
    ;;
  --parallel=*)
    PARALLEL_DOWNLOADS=${1#*=}
    if [[ -z "$PARALLEL_DOWNLOADS" ]]; then
      echo -e "${RED}You need to specify a number of parallel downloads when using --parallel${NC}" >&2
      printUsageHelp
      exit 1
    fi
    shift
    ;;
  --skip-plugins)
    SKIP_PLUGINS=true
    shift
    ;;
  --)
    shift
    break
    ;;
  -*)
    echo -e "${RED}Unknown option: $1${NC}" >&2
    printUsageHelp
    exit 1
    ;;
  *)
    echo -e "${RED}Unexpected argument: $1${NC}" >&2
    printUsageHelp
    exit 1
    ;;
  esac
done
if [[ $# -gt 0 ]]; then
  echo -e "${RED}Unexpected argument: $1${NC}" >&2
  printUsageHelp
  exit 1
fi

case $YT_DLP_SOURCE in
github)
  YT_DLP_DOWNLOAD_PATH="https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp_macos"
  ;;
iina)
  YT_DLP_DOWNLOAD_PATH="https://iina.io/dylibs/youtube-dl"
  ;;
*)
  echo -e "${RED}Invalid youtube-dl source: $YT_DLP_SOURCE${NC}"
  printUsageHelp
  exit 1
  ;;
esac

case $ARCH in
universal | arm64 | x86_64)
  DYLIBS_DOWNLOAD_PATH="https://iina.io/dylibs/${DYLIB_VERSION}/${ARCH}"
  ;;
*)
  echo -e "${RED}Invalid architecture: $ARCH${NC}"
  printUsageHelp
  exit 1
  ;;
esac

SCRIPT_PATH=$(realpath "$0")
ROOT_PATH=$(dirname "$SCRIPT_PATH")

if [[ $(basename "$ROOT_PATH") != "$PROJECT_NAME" ]]; then
  while [[ "$ROOT_PATH" != "/" && $(basename "$ROOT_PATH") != "$PROJECT_NAME" ]]; do
    ROOT_PATH=$(dirname "$ROOT_PATH")
  done
  if [[ "$ROOT_PATH" == "/" ]]; then
    echo -e "${RED}Unable to find the root directory '$PROJECT_NAME' containing the script file.${NC}" >&2
    exit 1
  fi
fi

DEPS_PATH="$ROOT_PATH/deps"
LIB_PATH="$DEPS_PATH/lib"
EXEC_PATH="$DEPS_PATH/executable"
PLUGIN_PATH="$DEPS_PATH/plugins"
YT_DLP_PATH="$EXEC_PATH/youtube-dl"

IFS=$'\n' read -r -d '' -a files < <(curl -s "${DYLIBS_DOWNLOAD_PATH}/filelist.txt" && printf '\0')

if [[ -e "$LIB_PATH" || -L "$LIB_PATH" ]]; then
  trash "$LIB_PATH" || exit 1
fi
mkdir -p "$LIB_PATH" || exit 1

echo -e "${BLUE}Starting downloads in parallel...${NC}"

# Function to download a single file
download_file() {
  local file="$1"
  echo -e "${YELLOW}Downloading ${file}...${NC}"
  curl -s "${DYLIBS_DOWNLOAD_PATH}/${file}" -o "${LIB_PATH}/${file}" && echo -e "${GREEN}Downloaded ${file}${NC}"
}

# Export the function so it can be used by xargs
export -f download_file
export DYLIBS_DOWNLOAD_PATH
export LIB_PATH
export YELLOW
export GREEN
export NC

# Process files in smaller batches using xargs
printf "%s\n" "${files[@]}" | xargs -n 1 -P "$PARALLEL_DOWNLOADS" bash -c 'download_file "$@"' _

mkdir -p "$EXEC_PATH"
echo -e "${YELLOW}Downloading yt-dlp...${NC}"
curl -s -L "$YT_DLP_DOWNLOAD_PATH" -o "$YT_DLP_PATH" && echo -e "${GREEN}yt-dlp downloaded${NC}"
chmod +x "$YT_DLP_PATH"

mkdir -p "$PLUGIN_PATH"

if [[ "$SKIP_PLUGINS" == true ]]; then
  echo -e "${YELLOW}Skipping official plugin downloads.${NC}"
  echo -e "${GREEN}All downloads completed.${NC}"
  exit 0
fi

fetch_latest_plugin_asset() {
  local repo="$1"
  local response_file
  local status_code
  local curl_args=()

  if [[ -n "${GITHUB_TOKEN:-}" ]]; then
    curl_args=(-H "Authorization: Bearer ${GITHUB_TOKEN}")
  fi

  response_file=$(mktemp) || return 1
  status_code=$(curl -s -L "${curl_args[@]}" -o "$response_file" -w "%{http_code}" "https://api.github.com/repos/${repo}/releases/latest") || {
    echo -e "${RED}Failed to contact GitHub for ${repo}.${NC}" >&2
    rm -f "$response_file"
    return 1
  }

  if [[ "$status_code" -lt 200 || "$status_code" -ge 300 ]]; then
    echo -e "${RED}GitHub API returned HTTP ${status_code} for ${repo}.${NC}" >&2
    python3 -c '
import json
import pathlib
import sys

path = pathlib.Path(sys.argv[1])
text = path.read_text(encoding="utf-8", errors="replace").strip()
if not text:
    raise SystemExit(0)
try:
    payload = json.loads(text)
except json.JSONDecodeError:
    print(text[:240], file=sys.stderr)
    raise SystemExit(0)
message = payload.get("message")
if message:
    print(message, file=sys.stderr)
' "$response_file"
    rm -f "$response_file"
    return 1
  fi

  python3 -c '
import json
import pathlib
import sys

path = pathlib.Path(sys.argv[1])
text = path.read_text(encoding="utf-8", errors="replace")
try:
    release = json.loads(text)
except json.JSONDecodeError as exc:
    print(f"Failed to decode GitHub API response as JSON: {exc}", file=sys.stderr)
    preview = text.strip()
    if preview:
        print(preview[:240], file=sys.stderr)
    raise SystemExit(1)
assets = [asset for asset in release.get("assets", []) if asset.get("name", "").endswith(".iinaplgz")]
if not assets:
    message = release.get("message")
    if message:
        print(message, file=sys.stderr)
    else:
        print("Latest release does not contain a .iinaplgz asset.", file=sys.stderr)
    raise SystemExit(1)
asset = assets[0]
print(asset["name"])
print(asset["browser_download_url"])
' "$response_file"
  local status=$?
  rm -f "$response_file"
  return $status
}

# IINA separated the "execute" capability (running external programs via
# iina.utils.exec) out of the broad "file-system" permission, for least privilege
# (see JavascriptPlugin.Permission.executeProcess). The official plugins still declare
# only "file-system" in their upstream manifests, so add "execute" here until their
# releases ship it. Without this, bundled plugins (ytdl/opensub/userscript) lose exec
# access and features such as YouTube playback break on a fresh install.
patch_plugin_execute_permission() {
  local plgz="$1"
  local workdir info
  workdir=$(mktemp -d) || return 1
  if ! unzip -q -o "$plgz" -d "$workdir"; then
    echo -e "${RED}Could not unpack ${plgz} to add the 'execute' permission.${NC}" >&2
    rm -rf "$workdir"
    return 1
  fi
  info="$workdir/Info.json"
  if [[ -f "$info" ]] && python3 - "$info" <<'PY'
import json, sys
path = sys.argv[1]
with open(path) as f:
    data = json.load(f)
perms = data.get("permissions")
if isinstance(perms, list) and "file-system" in perms and "execute" not in perms:
    perms.append("execute")
    with open(path, "w") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
    sys.exit(0)   # patched
sys.exit(10)      # nothing to change
PY
  then
    if ! ( rm -f "$plgz" && cd "$workdir" && zip -q -r -X "$plgz" . ); then
      echo -e "${RED}Could not repack ${plgz} after adding 'execute'.${NC}" >&2
      rm -rf "$workdir"
      return 1
    fi
    echo -e "${GREEN}Added 'execute' permission to $(basename "$plgz")${NC}"
  fi
  rm -rf "$workdir"
  return 0
}

download_plugin() {
  local repo="$1"
  local prefix="$2"
  local asset_info
  local asset_name
  local asset_url
  local tmp_path

  echo -e "${YELLOW}Downloading latest plugin release for ${repo}...${NC}"
  asset_info=$(fetch_latest_plugin_asset "$repo") || {
    echo -e "${RED}Failed to fetch the latest plugin asset for ${repo}.${NC}" >&2
    return 1
  }

  asset_name=$(printf "%s\n" "$asset_info" | sed -n "1p")
  asset_url=$(printf "%s\n" "$asset_info" | sed -n "2p")
  tmp_path="${PLUGIN_PATH}/${asset_name}.download"

  curl -s -f -L "$asset_url" -o "$tmp_path" || {
    echo -e "${RED}Failed downloading ${asset_name}.${NC}" >&2
    rm -f "$tmp_path"
    return 1
  }

  find "$PLUGIN_PATH" -maxdepth 1 -type f -name "${prefix}-*.iinaplgz" -delete
  mv "$tmp_path" "${PLUGIN_PATH}/${asset_name}"
  echo -e "${GREEN}Downloaded ${asset_name}${NC}"
  patch_plugin_execute_permission "${PLUGIN_PATH}/${asset_name}" || return 1
}

download_plugin "iina/plugin-online-media" "iina-plugin-ytdl" || exit 1
download_plugin "iina/plugin-userscript" "iina-plugin-userscript" || exit 1
download_plugin "iina/plugin-opensub" "iina-plugin-opensub" || exit 1

echo -e "${GREEN}All downloads completed.${NC}"
