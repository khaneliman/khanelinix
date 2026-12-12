{ lib, writeShellApplication, ... }:
writeShellApplication {
  name = "clamshell";

  meta = {
    platforms = lib.platforms.darwin;
    mainProgram = "clamshell";
    description = "Control macOS caffeinate and pmset power modes";
  };

  passthru.updateScript = null;

  text = ''
    set -eu

    # Shells and launch agents can have different TMPDIR values.
    if ! runtimeDir="$(/usr/bin/getconf DARWIN_USER_TEMP_DIR)" ||
      [[ "$runtimeDir" != /* || ! -d "$runtimeDir" || ! -O "$runtimeDir" ]]; then
      echo "cannot find the current user's Darwin temporary directory" >&2
      exit 1
    fi
    lockDir="''${runtimeDir%/}/clamshell.lock"
    if [[ -L "$lockDir" || ( -e "$lockDir" && ( ! -d "$lockDir" || ! -O "$lockDir" ) ) ]]; then
      echo "unsafe clamshell state directory: $lockDir" >&2
      exit 1
    fi
    umask 077
    caffeinateBin="/usr/bin/caffeinate"

    modePidFile() {
      mode="$1"
      printf '%s/%s.pid\n' "$lockDir" "$mode"
    }

    modeLabel() {
      case "$1" in
        awake)
          printf 'org.khanelinix.clamshell.awake\n'
          ;;
        clamshell)
          printf 'org.khanelinix.clamshell.clamshell\n'
          ;;
        *)
          echo "unknown mode: $1" >&2
          exit 1
          ;;
      esac
    }

    readPid() {
      mode="$1"
      /bin/cat "$(modePidFile "$mode")" 2>/dev/null || true
    }

    readServicePid() {
      local label listOut
      label="$(modeLabel "$1")"
      listOut="$(/bin/launchctl list "$label" 2>/dev/null || true)"
      printf '%s\n' "$listOut" | /usr/bin/sed -n 's/.*[" ]PID[" ] *= *\([0-9][0-9]*\).*/\1/p'
    }

    readActivePid() {
      local mode pid
      mode="$1"
      pid="$(readServicePid "$mode")"
      if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
        printf '%s\n' "$pid"
        return 0
      fi

      pid="$(readPid "$mode")"
      if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
        printf '%s\n' "$pid"
      fi
      return 0
    }

    isRunning() {
      local pid
      pid="$(readActivePid "$1")"
      [ -n "$pid" ]
    }

    isSleepDisabled() {
      stateLine="$(
        /usr/bin/pmset -g 2>/dev/null | /usr/bin/grep -Ei 'SleepDisabled|sleep disabled|disablesleep' || true
      )"
      [ -n "$stateLine" ] && printf '%s\n' "$stateLine" | /usr/bin/grep -Eq '(^|[^0-9])1([^0-9]|$)'
    }

    removeRuntimeState() {
      mode="$1"
      /bin/rm -f "$(modePidFile "$mode")"
      /bin/rmdir "$lockDir" 2>/dev/null || true
    }

    notifySketchybar() {
      local candidate
      for candidate in \
        "$(command -v sketchybar 2>/dev/null || true)" \
        "/etc/profiles/per-user/''${USER:-}/bin/sketchybar" \
        "''${HOME:-}/.nix-profile/bin/sketchybar"; do
        if [ -n "$candidate" ] && [ -x "$candidate" ]; then
          BAR_NAME=sketchybar "$candidate" --trigger power_mode_change >/dev/null 2>&1 || true
          break
        fi
      done
    }

    startCaffeinate() {
      local -a args

      case "$1" in
        awake)
          # No -d: the system stays up, the display may sleep.
          args=(-i -m)
          ;;
        clamshell)
          args=(-i -m -s)
          ;;
        *)
          echo "unknown mode: $1" >&2
          exit 1
          ;;
      esac

      "$caffeinateBin" "''${args[@]}" >/dev/null 2>&1 &
    }

    onBattery() {
      case "$(/usr/bin/pmset -g ps)" in
        *"'Battery Power'"*) return 0 ;;
        *) return 1 ;;
      esac
    }

    # disablesleep also applies on battery, so clamshell mode must end with AC
    # power: a closed Mac would otherwise stay awake in a bag.
    requireAcPower() {
      if onBattery; then
        echo "clamshell mode needs AC power" >&2
        exit 1
      fi
    }

    waitForRelease() {
      local mode pid
      mode="$1"
      pid="$2"

      if [ "$mode" != "clamshell" ]; then
        wait "$pid"
        return
      fi

      while kill -0 "$pid" 2>/dev/null && ! onBattery; do
        /bin/sleep 30
      done
    }

    # Body of the detached clamshell job. It restores sleep itself because
    # removing the job from inside would stop it first.
    runClamshellGuard() {
      local pid
      startCaffeinate clamshell
      pid="$!"
      waitForRelease clamshell "$pid"
      kill "$pid" 2>/dev/null || true
      restorePmsetSleepOverride || true
      notifySketchybar
    }

    requirePmsetAccess() {
      if ! /usr/bin/sudo -n /usr/bin/pmset -g >/dev/null 2>&1; then
        echo "passwordless pmset access is not configured" >&2
        exit 1
      fi
    }

    enablePmsetSleepOverride() {
      /usr/bin/sudo -n /usr/bin/pmset disablesleep 1 >/dev/null
    }

    restorePmsetSleepOverride() {
      /usr/bin/sudo -n /usr/bin/pmset disablesleep 0 >/dev/null
    }

    ensureRuntimeDir() {
      if [ -d "$lockDir" ]; then
        return
      fi

      /bin/mkdir -p "$lockDir"
    }

    waitForExit() {
      pid="$1"

      for _ in 1 2 3 4 5; do
        if ! kill -0 "$pid" 2>/dev/null; then
          return 0
        fi
        /bin/sleep 0.2
      done

      return 1
    }

    printInfo() {
      if isRunning awake; then
        echo "awake caffeinate active"
        echo "awake pid: $(readActivePid awake)"
      else
        echo "awake caffeinate inactive"
      fi

      if isRunning clamshell; then
        echo "clamshell caffeinate active"
        echo "clamshell pid: $(readActivePid clamshell)"
      else
        echo "clamshell caffeinate inactive"
      fi

      if isSleepDisabled; then
        echo "pmset disablesleep active"
      else
        echo "pmset disablesleep inactive"
      fi

      /usr/bin/pmset -g assertions | /usr/bin/grep -E 'PreventUserIdleSystemSleep|PreventSystemSleep' || true
    }

    printModeState() {
      mode="$1"

      if [ "$mode" = "clamshell" ]; then
        if isRunning clamshell && isSleepDisabled; then
          echo "on"
        else
          echo "off"
        fi
        return
      fi

      if isRunning awake; then
        echo "on"
      else
        echo "off"
      fi
    }

    printSnapshot() {
      awakeState="$(printModeState awake)"
      clamshellState="$(printModeState clamshell)"
      printf 'awake=%s\nclamshell=%s\n' "$awakeState" "$clamshellState"
    }

    startModeDetached() {
      local mode label
      mode="$1"

      if [ "$mode" = "clamshell" ]; then
        requirePmsetAccess
        enablePmsetSleepOverride
      fi

      label="$(modeLabel "$mode")"
      /bin/launchctl remove "$label" >/dev/null 2>&1 || true

      case "$mode" in
        awake)
          /bin/launchctl submit -l "$label" -o /dev/null -e /dev/null -- "$caffeinateBin" -i -m
          ;;
        clamshell)
          /bin/launchctl submit -l "$label" -o /dev/null -e /dev/null -- "$0" guard
          ;;
        *)
          echo "unknown mode: $mode" >&2
          exit 1
          ;;
      esac

      for _ in 1 2 3 4 5; do
        if isRunning "$mode"; then
          break
        fi
        /bin/sleep 0.1
      done

      if ! isRunning "$mode"; then
        /bin/launchctl remove "$label" >/dev/null 2>&1 || true
        if [ "$mode" = "clamshell" ]; then
          restorePmsetSleepOverride || true
        fi
        removeRuntimeState "$mode"
        echo "failed to start ''${mode} assertion" >&2
        exit 1
      fi

      notifySketchybar
      echo "enabled"
    }

    startModeHold() {
      mode="$1"
      ensureRuntimeDir

      if [ "$mode" = "clamshell" ]; then
        requirePmsetAccess
        requireAcPower
        echo "Clamshell keep-awake enabled. Press Ctrl+C or unplug to restore normal sleep."
        echo "Avoid heavy workloads in a bag or other enclosed space."
        enablePmsetSleepOverride
      else
        echo "Keep-awake enabled. Press Ctrl+C to restore normal sleep."
      fi

      startCaffeinate "$mode"
      pid="$!"
      printf '%s\n' "$pid" > "$(modePidFile "$mode")"
      notifySketchybar

      cleanup() {
        disableMode "$mode" >/dev/null 2>&1 || true
      }

      trap cleanup EXIT HUP INT TERM
      waitForRelease "$mode" "$pid"
    }

    disableMode() {
      local mode label servicePid
      mode="$1"

      if [ "$mode" = "clamshell" ]; then
        requirePmsetAccess
      fi

      label="$(modeLabel "$mode")"
      servicePid="$(readServicePid "$mode")"
      /bin/launchctl remove "$label" >/dev/null 2>&1 || true
      if [ -n "$servicePid" ] && kill -0 "$servicePid" 2>/dev/null; then
        if ! waitForExit "$servicePid"; then
          kill -9 "$servicePid" 2>/dev/null || true
        fi
      fi

      pidFile="$(modePidFile "$mode")"
      if [ -f "$pidFile" ]; then
        pid="$(readPid "$mode")"
        if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
          kill "$pid" 2>/dev/null || true

          if ! waitForExit "$pid"; then
            kill -9 "$pid" 2>/dev/null || true
          fi
        fi
      fi

      if [ "$mode" = "clamshell" ] && isSleepDisabled; then
        restorePmsetSleepOverride
      fi

      removeRuntimeState "$mode"
      notifySketchybar
      echo "normal sleep restored"
    }

    enableMode() {
      mode="$1"

      if [ "$mode" = "clamshell" ]; then
        requirePmsetAccess
        if isRunning clamshell && isSleepDisabled; then
          echo "already enabled"
          exit 0
        fi
        requireAcPower
      elif isRunning awake; then
        echo "already enabled"
        exit 0
      fi

      disableMode "$mode" >/dev/null 2>&1 || true
      startModeDetached "$mode"
    }

    modeAction() {
      mode="$1"
      action="$2"

      case "$action" in
        hold)
          startModeHold "$mode"
          ;;
        enable|start|on)
          enableMode "$mode"
          ;;
        disable|off)
          disableMode "$mode"
          ;;
        status|state)
          printModeState "$mode"
          ;;
        toggle)
          if [ "$(printModeState "$mode")" = "on" ]; then
            disableMode "$mode"
          else
            enableMode "$mode"
          fi
          ;;
        *)
          echo "usage: clamshell [awake|clamshell] [hold|enable|disable|start|off|status|state|toggle|on]" >&2
          exit 1
          ;;
      esac
    }

    case "''${1:-hold}" in
      awake)
        modeAction awake "''${2:-status}"
        ;;
      clamshell)
        modeAction clamshell "''${2:-status}"
        ;;
      hold)
        startModeHold clamshell
        ;;
      guard)
        runClamshellGuard
        ;;
      enable)
        enableMode clamshell
        ;;
      disable)
        disableMode clamshell
        ;;
      start)
        enableMode clamshell
        ;;
      off)
        disableMode clamshell
        ;;
      status)
        printModeState clamshell
        ;;
      state)
        printModeState clamshell
        ;;
      snapshot)
        printSnapshot
        ;;
      info)
        printInfo
        ;;
      toggle)
        modeAction clamshell toggle
        ;;
      on)
        enableMode clamshell
        ;;
      *)
        echo "usage: clamshell [awake|clamshell] [hold|enable|disable|start|off|status|state|toggle|on|snapshot|info]" >&2
        exit 1
        ;;
    esac
  '';
}
