#!/bin/bash

# ==============================================================================
# Server Update Script
# Updates the system via yum, with special handling for kmod-mpt3sas when a
# new kernel is available. Aborts if the matching kmod RPM is not yet published
# to the CentOS CBS koji server, preventing a broken SAS driver after reboot.
# ==============================================================================

set -o pipefail

LOG_FILE="/var/log/server_update.log"
TIMESTAMP() { date '+%Y-%m-%d %H:%M:%S'; }

# Tee all output to log file and stdout
exec > >(tee -a "$LOG_FILE") 2>&1

log()  { echo "[$(TIMESTAMP)] $*"; }
warn() { echo "[$(TIMESTAMP)] WARNING: $*"; }
die()  { echo "[$(TIMESTAMP)] ERROR: $*"; exit "${2:-1}"; }

# ------------------------------------------------------------------------------
# Sanity checks
# ------------------------------------------------------------------------------
[ "$EUID" -ne 0 ] && die "This script must be run as root." 1

# Validate that version strings look like a real kernel version (e.g. 5.14.0-427.13.1.el9_4)
validate_version() {
  local version="$1"
  if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+-[a-zA-Z0-9._]+$ ]]; then
    die "Version string '$version' looks malformed. Aborting to be safe." 1
  fi
}

# ------------------------------------------------------------------------------
# Check for available updates (single call — reused throughout)
# ------------------------------------------------------------------------------
log "Checking for updates..."
UPDATE_LIST=$(yum check-update --refresh 2>/dev/null)
YUM_EXIT=$?

# yum check-update exit codes: 0 = no updates, 1 = error, 100 = updates available
if [ "$YUM_EXIT" -eq 0 ]; then
  log "No updates available."
  exit 0
elif [ "$YUM_EXIT" -ne 100 ]; then
  die "yum check-update failed with exit code $YUM_EXIT." 1
fi

# ------------------------------------------------------------------------------
# Updates are available — check if a new kernel is among them
# ------------------------------------------------------------------------------
NEWKERNEL_VERSION=$(echo "$UPDATE_LIST" | grep 'kernel\.x86_64' | awk '{print $2}')

if [ -n "$NEWKERNEL_VERSION" ]; then
  validate_version "$NEWKERNEL_VERSION"
  log "New kernel found: $NEWKERNEL_VERSION"

  # Derive the kmod-mpt3sas version from the kernel version
  # Kernel format:  5.14.0-427.13.1.el9_4   (dash separates base from release)
  # kmod format:    5.14.0~427.13.1.el9_4    (dash replaced with tilde, arch stripped)
  MPT3SAS_VERSION=$(echo "$NEWKERNEL_VERSION" | sed 's/-/~/g' | rev | cut -d '.' -f 2- | rev)
  validate_version_loose() { true; }  # Version already validated above; kmod version is derived

  RPM_URL="https://cbs.centos.org/kojifiles/packages/kmod-mpt3sas/${MPT3SAS_VERSION}/1.el9s/x86_64/kmod-mpt3sas-${MPT3SAS_VERSION}-1.el9s.x86_64.rpm"

  # Pre-flight: confirm matching kmod RPM is published before touching the system
  log "Checking availability of kmod-mpt3sas-${MPT3SAS_VERSION}..."
  if ! curl --head --silent --fail "$RPM_URL" 2>/dev/null 1>/dev/null; then
    die "kmod-mpt3sas-${MPT3SAS_VERSION} is not yet available at CBS. Aborting to prevent a broken SAS driver after reboot." 1
  fi
  log "kmod-mpt3sas-${MPT3SAS_VERSION} is available. Proceeding with update."

  # Run the system update (--nobest allows the update to succeed even if some
  # deps can't be perfectly resolved — intentional for kernel update path)
  log "Running yum update (--nobest)..."
  if ! yum -yq --nobest update; then
    die "yum update failed." 3
  fi

  # Install the matching kmod RPM
  log "Installing kmod-mpt3sas-${MPT3SAS_VERSION}-1.el9s..."
  if ! yum -yq install "$RPM_URL"; then
    die "kmod-mpt3sas-${MPT3SAS_VERSION}-1.el9s install FAILED." 2
  fi
  log "kmod-mpt3sas-${MPT3SAS_VERSION}-1.el9s installed successfully."

else
  # No new kernel — straightforward update
  log "No new kernel found. Running standard update."
  if ! yum -yq update; then
    die "yum update failed." 3
  fi
fi

log "Update complete."

# ------------------------------------------------------------------------------
# Check if a reboot is required (needs-restarting is part of yum-utils)
# ------------------------------------------------------------------------------
if command -v needs-restarting &>/dev/null; then
  if ! needs-restarting -r &>/dev/null; then
    warn "A reboot is required to apply the updates (kernel or core libs changed)."
    warn "Please schedule a reboot at your earliest convenience."
  else
    log "No reboot required."
  fi
else
  warn "needs-restarting not found (install yum-utils to enable reboot detection)."
fi

exit 0
