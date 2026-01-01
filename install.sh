#!/usr/bin/env bash
set -euo pipefail
# NeoForge Installation Script
#
# Server Files: /mnt/server

readonly BASE_MAVEN_URL="https://maven.neoforged.net/releases/net/neoforged/neoforge"

INSTALLER_JAR=

# ==== PANEL_VARIABLES ====
# Remove spaces from the version number to avoid issues with curl
NEOFORGE_VERSION="$(echo "${NEOFORGE_VERSION:-}" | tr -d ' ')"
MC_VERSION="$(echo "${MC_VERSION:-}" | tr -d ' ')"
# ==== END PANEL VARS ====

function resolve_versions() {
  local neoforge_version_filter all_neoforge_versions

  all_neoforge_versions=$( curl -sSL "${BASE_MAVEN_URL}/maven-metadata.xml" | xq -x "/metadata/versioning/versions" | grep -v alpha | tr -d ' ' | sort -V)

  if [[ -z "${MC_VERSION}" || "${MC_VERSION}" == "latest" ]] && [[ -z "${NEOFORGE_VERSION}" || "${NEOFORGE_VERSION}" == "latest" ]]; then
    # If we have neither version
    echo "No Minecraft or NeoForge version provided (or latest), resolving latest versions"

    NEOFORGE_VERSION=$(tail -n1 <<<"${all_neoforge_versions}")
    MC_VERSION="1.$(cut -d. -f1-2 <<<"${NEOFORGE_VERSION}")"

  elif [[ -n "${MC_VERSION}" ]] && [[ -z "${NEOFORGE_VERSION}" || "${NEOFORGE_VERSION}" == "latest" ]]; then
    # If we have MC and not NEOFORGE, find latest NF version for provided MC version
    echo "Provided Minecraft version but no NeoForge (or latest), verifying Minecraft version has matching NeoForge"

    if [[ "${MC_VERSION}" == 1.* || "${MC_VERSION}" == 1.*.* ]]; then
      neoforge_version_filter="$(cut -d. -f2-3 <<<"${MC_VERSION}")."

      NEOFORGE_VERSION="$(grep --fixed-strings "${neoforge_version_filter}" <<<"${all_neoforge_versions}" | tail -n1)"

      if [[ -z "${NEOFORGE_VERSION}" ]]; then
        echo "ERROR: No NeoForge version found for Minecraft version: ${MC_VERSION}" >&2
        exit 1
      fi
    else
      echo "ERROR: Invalid MC_VERSION format" >&2
      exit 1
    fi

  elif [[ -n "${NEOFORGE_VERSION}" ]]; then
    # If we have NEOFORGE and not MC, verify NF version resolves and set matching MC version
    echo "Provided NeoForge version, ignoring Minecraft version and verifying NeoForge version exists"

    if ! grep --quiet "${NEOFORGE_VERSION}" <<<"${all_neoforge_versions}"; then
      echo "ERROR: NeoForge version ${NEOFORGE_VERSION} not found"
      exit 1
    fi

    MC_VERSION="1.$(cut -d. -f1-2 <<<"${NEOFORGE_VERSION}")"
  else
    echo "ERROR: Something has gone severely wrong. good luck and thanks for all the fish"
    exit 69
  fi

  echo "Resolved versions: MC ${MC_VERSION} - NeoForge ${NEOFORGE_VERSION}"
}

function download_installer() {
  local base_url file_list installer_jar_url

  base_url="${BASE_MAVEN_URL}/${NEOFORGE_VERSION}/"
  echo "Fetching file list from: ${base_url}"

  file_list="$(curl -s "${base_url}" | grep -oP 'href="[^"]+"' | cut -d'"' -f2)"

  INSTALLER_JAR="$(grep -E "neoforge-${NEOFORGE_VERSION}.*(installer|universal).*\.jar$" <<<"${file_list}" | sort | head -n1 | cut -d/ -f2)"

  if [[ -z "$INSTALLER_JAR" ]]; then
    echo "ERROR: Could not find a valid .jar installer for NeoForge version ${NEOFORGE_VERSION}."
    exit 1
  fi

  installer_jar_url="${base_url}/${INSTALLER_JAR}"

  echo "Downloading ${installer_jar_url}..."
  curl -o "${INSTALLER_JAR}" "${installer_jar_url}"
}

function main() {
  echo "Installing dependencies"
  apt-get -qq update  && apt-get -qq install  -y --no-install-suggests --no-install-recommends curl xq openjdk-17-jdk && apt-get clean

  if [[ ! -d /mnt/server ]]; then
      echo "ERROR: No server file directory! Where do I install to?? PANIK!!!!" >&2
      exit 69
  fi

  cd /mnt/server || exit

  echo "Resolving versions"
  resolve_versions

  echo "Downloading installer"
  download_installer

  echo "Cleaning old install files"
  rm -rf libraries/net/neoforged/neoforge

  echo "Running installer jar..."
  java -Xms128M -XX:MaxRAMPercentage=50.0 -jar "${INSTALLER_JAR}" --installServer

  # Symlink unix_args.txt if it exists
  echo "Creating unix_args.txt symlink"
  ln -sf "libraries/net/neoforged/neoforge/${NEOFORGE_VERSION}/unix_args.txt" unix_args.txt

  if [[ ! -f unix_args.txt ]]; then
    echo "ERROR: Installer did not generate unix_args.txt. Installation failed." >&2
    exit 1
  fi

  # Removal of unnecessary files
  echo "Cleaning up unnecessary files"
  rm run.bat run.sh

  echo "Installation complete."
}

main "$@"
