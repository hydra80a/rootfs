# WinHub on DroidSpaces environment setup
export WINHUB_DROIDSPACES=1

# Default to Turnip KGSL Vulkan ICD
if [ -z "${VK_DRIVER_FILES:-}" ] && [ -r /usr/share/vulkan/icd.d/freedreno_icd.json ]; then
  export VK_DRIVER_FILES=/usr/share/vulkan/icd.d/freedreno_icd.json
  export VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/freedreno_icd.json
fi

# Default XDG_RUNTIME_DIR if systemd-logind has not created one
if [ -z "${XDG_RUNTIME_DIR:-}" ]; then
  export XDG_RUNTIME_DIR="/run/user/$(id -u)"
  mkdir -p "$XDG_RUNTIME_DIR" 2>/dev/null || true
  chmod 700 "$XDG_RUNTIME_DIR" 2>/dev/null || true
fi

# Termux-X11 display fallback when no DISPLAY is set
if [ -z "${DISPLAY:-}" ] && [ -S /tmp/.X11-unix/X0 ]; then
  export DISPLAY=:0
fi

# Mesa / Zink defaults for Adreno Turnip
export MESA_LOADER_DRIVER_OVERRIDE="${MESA_LOADER_DRIVER_OVERRIDE:-zink}"
export TU_DEBUG="${TU_DEBUG:-noconform}"
