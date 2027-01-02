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
    guardSleepPid=""
    guardCaffeinatePid=""
    # Charge below which system mode lets go on battery, so a forgotten toggle
    # cannot run the Mac flat.
    batteryFloor=30
    # Seconds a released hold lingers. Once the idle timer has run out, sleep
    # starts within seconds of the last hold ending and a later hold does not
    # stop it, so turning a hold off and another on needs the overlap.
    releaseGrace=30

    modePidFile() {
      mode="$1"
      printf '%s/%s.pid\n' "$lockDir" "$mode"
    }

    modeLabel() {
      case "$1" in
        awake | system | clamshell)
          printf 'org.khanelinix.clamshell.%s\n' "$1"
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

    # Only awake holds the display on. system keeps the Mac reachable and lets
    # the display sleep.
    setCaffeinateArgs() {
      case "$1" in
        awake) caffeinateArgs=(-d -i -m) ;;
        system) caffeinateArgs=(-i -m) ;;
        clamshell) caffeinateArgs=(-i -m -s) ;;
        *)
          echo "unknown mode: $1" >&2
          exit 1
          ;;
      esac
    }

    startCaffeinate() {
      setCaffeinateArgs "$1"
      "$caffeinateBin" "''${caffeinateArgs[@]}" >/dev/null 2>&1 &
    }

    onBattery() {
      case "$(/usr/bin/pmset -g ps 2>/dev/null || true)" in
        *"'Battery Power'"*) return 0 ;;
        *) return 1 ;;
      esac
    }

    onAcPower() {
      case "$(/usr/bin/pmset -g ps 2>/dev/null || true)" in
        *"'AC Power'"*) return 0 ;;
        *) return 1 ;;
      esac
    }

    belowBatteryFloor() {
      local charge
      onBattery || return 1
      charge="$(/usr/bin/pmset -g ps 2>/dev/null | /usr/bin/sed -n 's/.*[^0-9]\([0-9][0-9]*\)%;.*/\1/p' || true)"
      [ -n "$charge" ] && [ "$charge" -lt "$batteryFloor" ]
    }

    # True once battery power ends the mode. disablesleep also applies on
    # battery, so clamshell lets go without AC power: a closed Mac would
    # otherwise stay awake in a bag. awake has no limit.
    batteryLimitReached() {
      case "$1" in
        clamshell) onBattery ;;
        system) belowBatteryFloor ;;
        *) return 1 ;;
      esac
    }

    requirePower() {
      local mode
      mode="$1"

      if ! batteryLimitReached "$mode"; then
        return
      fi

      if [ "$mode" = "clamshell" ]; then
        echo "clamshell mode needs AC power" >&2
      else
        echo "$mode mode needs AC power or ''${batteryFloor}% charge" >&2
      fi
      exit 1
    }

    interruptibleSleep() {
      /bin/sleep "$1" &
      guardSleepPid="$!"
      wait "$guardSleepPid" 2>/dev/null || true
      guardSleepPid=""
    }

    waitForRelease() {
      local mode pid
      mode="$1"
      pid="$2"

      if [ "$mode" = "awake" ]; then
        wait "$pid"
        return
      fi

      while kill -0 "$pid" 2>/dev/null && ! batteryLimitReached "$mode"; do
        interruptibleSleep 30
      done
    }

    # Body of the detached job for a mode with a battery limit. It restores
    # sleep itself because removing the job from inside would stop it first.
    # clamshell stays loaded on battery and takes the hold again on AC power.
    runGuard() {
      local mode rearm
      mode="$1"

      # Background sleeps plus an explicit trap let SIGTERM stop the guard
      # immediately instead of hitting launchd's exit timeout (exit 137).
      guardStop() {
        trap - HUP INT TERM
        if [ -n "$guardSleepPid" ]; then
          kill "$guardSleepPid" 2>/dev/null || true
          guardSleepPid=""
        fi
        if [ -n "$guardCaffeinatePid" ]; then
          kill "$guardCaffeinatePid" 2>/dev/null || true
          guardCaffeinatePid=""
        fi
        if [ "$mode" = "clamshell" ]; then
          restorePmsetSleepOverride || true
        fi
        exit 0
      }

      trap guardStop HUP INT TERM

      while true; do
        startCaffeinate "$mode"
        guardCaffeinatePid="$!"
        waitForRelease "$mode" "$guardCaffeinatePid"
        rearm=false
        if [ "$mode" = "clamshell" ] && kill -0 "$guardCaffeinatePid" 2>/dev/null; then
          rearm=true
        fi
        kill "$guardCaffeinatePid" 2>/dev/null || true
        guardCaffeinatePid=""
        if [ "$mode" = "clamshell" ]; then
          restorePmsetSleepOverride || true
        fi
        notifySketchybar
        if [ "$rearm" = false ]; then
          # launchctl submit creates a KeepAlive job; remove our label before
          # exiting so launchd does not respawn and throttle the guard forever.
          /bin/launchctl remove "$(modeLabel "$mode")" >/dev/null 2>&1 || true
          break
        fi

        # A closed Mac wakes for only about ten seconds when plugged in.
        # Require positive AC power so transient pmset errors fail closed.
        while true; do
          while ! onAcPower; do
            interruptibleSleep 5
          done
          if enablePmsetSleepOverride; then
            break
          fi
          interruptibleSleep 5
        done
        notifySketchybar
      done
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
      local infoMode
      for infoMode in awake system clamshell; do
        if isRunning "$infoMode"; then
          if [ "$(printModeState "$infoMode")" = "waiting" ]; then
            echo "$infoMode waiting for AC power"
          else
            echo "$infoMode caffeinate active"
          fi
          echo "$infoMode pid: $(readActivePid "$infoMode")"
        else
          echo "$infoMode caffeinate inactive"
        fi
      done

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
        if ! isRunning clamshell; then
          echo "off"
        elif isSleepDisabled; then
          echo "on"
        elif onBattery; then
          echo "waiting"
        else
          echo "off"
        fi
        return
      fi

      if isRunning "$mode"; then
        echo "on"
      else
        echo "off"
      fi
    }

    printSnapshot() {
      local snapshotMode
      for snapshotMode in awake system clamshell; do
        printf '%s=%s\n' "$snapshotMode" "$(printModeState "$snapshotMode")"
      done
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

      if [ "$mode" = "awake" ]; then
        setCaffeinateArgs "$mode"
        /bin/launchctl submit -l "$label" -o /dev/null -e /dev/null -- \
          "$caffeinateBin" "''${caffeinateArgs[@]}"
      else
        /bin/launchctl submit -l "$label" -o /dev/null -e /dev/null -- "$0" guard "$mode"
      fi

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
      requirePower "$mode"

      if [ "$mode" = "clamshell" ]; then
        requirePmsetAccess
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
        if [ -n "$guardSleepPid" ]; then
          kill "$guardSleepPid" 2>/dev/null || true
          guardSleepPid=""
        fi
        disableMode "$mode" >/dev/null 2>&1 || true
      }

      trap cleanup EXIT
      trap 'exit 129' HUP
      trap 'exit 130' INT
      trap 'exit 143' TERM
      waitForRelease "$mode" "$pid"
    }

    disableMode() {
      local mode label servicePid
      mode="$1"

      if [ "$mode" = "clamshell" ]; then
        requirePmsetAccess
      fi

      if isRunning "$mode"; then
        "$caffeinateBin" -i -t "$releaseGrace" >/dev/null 2>&1 &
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
        case "$(printModeState clamshell)" in
          on)
            echo "already enabled"
            exit 0
            ;;
          waiting)
            echo "already enabled, waiting for AC power"
            exit 0
            ;;
        esac
      elif isRunning "$mode"; then
        echo "already enabled"
        exit 0
      fi

      requirePower "$mode"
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
          if [ "$(printModeState "$mode")" != "off" ]; then
            disableMode "$mode"
          else
            enableMode "$mode"
          fi
          ;;
        *)
          echo "usage: clamshell [awake|system|clamshell] [hold|enable|disable|start|off|status|state|toggle|on]" >&2
          exit 1
          ;;
      esac
    }

    case "''${1:-hold}" in
      awake | system | clamshell)
        modeAction "$1" "''${2:-status}"
        ;;
      hold)
        startModeHold clamshell
        ;;
      guard)
        runGuard "''${2:-clamshell}"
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
        echo "usage: clamshell [awake|system|clamshell] [hold|enable|disable|start|off|status|state|toggle|on|snapshot|info]" >&2
        exit 1
        ;;
    esac
  '';
}
