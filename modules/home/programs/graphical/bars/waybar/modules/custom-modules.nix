{
  config,
  lib,
  pkgs,

  ...
}:
let
  inherit (lib) getExe getExe' hasAttrByPath;
  recorder = getExe pkgs.khanelinix.record-screen;
  codexbar = pkgs.khanelinix.codexbar-cli;
  codexbarWaybar = pkgs.khanelinix.codexbar-waybar;
  hasGithubAccessToken = hasAttrByPath [ "sops" "secrets" "github/access-token" ] config;
  codexbarResetTimeFormat = config.khanelinix.programs.graphical.bars.waybar.resetTimeFormat;
  codexbarEnv = "CODEXBAR_RESET_TIME_FORMAT=${codexbarResetTimeFormat}";
  codexbarWaybarCommand = "CODEXBAR_BIN=${getExe codexbar} ${codexbarEnv} ${getExe codexbarWaybar}";
  codexbarPopupCommand = "CODEXBAR_BIN=${getExe codexbar} ${codexbarEnv} ${getExe' codexbarWaybar "codexbar-waybar-popup"}";
  notificationDot = "<span foreground='${config.khanelinix.theme.active.danger}'><sup></sup></span>";

  enabledDmenuLaunchers =
    let
      inherit (config.khanelinix.programs.graphical) launchers;
    in
    lib.flatten [
      (lib.optional launchers.vicinae.enable "vicinae dmenu")
      (lib.optional launchers.anyrun.enable "anyrun --show-results-immediately true")
      (lib.optional launchers.walker.enable "walker --stream")
      (lib.optional launchers.sherlock.enable "sherlock")
      (lib.optional launchers.rofi.enable "rofi -dmenu")
    ];

  dmenuCommand =
    if enabledDmenuLaunchers == [ ] then "rofi -dmenu" else builtins.elemAt enabledDmenuLaunchers 0;

  mkWaybarCachePrelude = name: ttlSecs: ''
    CACHE_DIR="''${XDG_CACHE_HOME:-$HOME/.cache}/waybar"
    CACHE_FILE="$CACHE_DIR/${name}.json"
    LOCK_FILE="$CACHE_DIR/${name}.lock"
    ${getExe' pkgs.coreutils "mkdir"} -p "$CACHE_DIR"

    exec 9>"$LOCK_FILE"
    ${getExe' pkgs.util-linux "flock"} 9

    NOW="$(${getExe' pkgs.coreutils "date"} +%s)"
    if [ -f "$CACHE_FILE" ]; then
      MTIME="$(${getExe' pkgs.coreutils "stat"} -c %Y "$CACHE_FILE" 2>/dev/null || echo 0)"
      if [ $((NOW - MTIME)) -ge 0 ] && [ $((NOW - MTIME)) -lt ${toString ttlSecs} ] && ${getExe pkgs.jq} -e . "$CACHE_FILE" >/dev/null 2>&1; then
        ${getExe' pkgs.coreutils "cat"} "$CACHE_FILE"
        exit 0
      fi
    fi
  '';

  writeWaybarCache = valueExpr: ''
    TMP_FILE="$(${getExe' pkgs.coreutils "mktemp"} "$CACHE_FILE.tmp.XXXXXX")"
    printf '%s\n' ${valueExpr} > "$TMP_FILE"
    ${getExe' pkgs.coreutils "mv"} -f "$TMP_FILE" "$CACHE_FILE"
    printf '%s\n' ${valueExpr}
  '';

  githubHelper = pkgs.writeShellScriptBin "githubHelper" ''
    ${mkWaybarCachePrelude "github-notifications" 120}

    ${lib.optionalString ((config.khanelinix.services.sops.enable or false) && hasGithubAccessToken) ''
      export GH_TOKEN="$(< ${config.sops.secrets."github/access-token".path})"
    ''}

    # Get notifications and format them for the tooltip
    if ! NOTIFICATIONS="$(${getExe pkgs.gh} api notifications)" || ! echo "$NOTIFICATIONS" | ${getExe pkgs.jq} -e 'type == "array"' >/dev/null 2>&1; then
      exit 1
    fi
    COUNT=$(echo "$NOTIFICATIONS" | ${getExe pkgs.jq} 'length')

    if [ "$COUNT" -eq 0 ]; then
      RESULT='{"text":"0","tooltip":"No notifications","class":""}'
    else
      # Format notifications into a tooltip with HTML
      TOOLTIP=$(echo "$NOTIFICATIONS" | ${getExe pkgs.jq} -r '
        def escape_html:
          gsub("&";"&amp;") | gsub("<";"&lt;") | gsub(">";"&gt;") | gsub("\"";"&quot;");

        def get_icon:
          if .subject.type == "Issue" then ""
          elif .subject.type == "Discussion" then "󰙯"
          elif .subject.type == "PullRequest" then ""
          elif .subject.type == "Commit" then ""
          else ""
          end;

        def repo_name:
          .repository.full_name // .repository.name // "Unknown";

        def indent:
          "  ";

        def notification_line:
          indent + "<span color=\"${config.khanelinix.theme.active.muted}\">" + (get_icon | escape_html) + "</span> " +
          ((.subject.title // "Untitled") | escape_html);

        sort_by(repo_name, (.subject.title // ""))
        | group_by(repo_name)
        | map(
          "<span color=\"${config.khanelinix.theme.active.accent}\"><b>󰳏 " + ((.[0] | repo_name) | escape_html) + "</b></span>\n" +
          (map(notification_line) | join("\n"))
        )
        | join("\n\n")
      ' | sed 's/api.github.com\/repos/github.com/g' | sed 's/\/pulls\//\/pull\//g' | sed 's/\/commits\//\/commit\//g')

      RESULT="{\"text\":\"$COUNT\",\"tooltip\":$(echo "$TOOLTIP" | ${getExe pkgs.jq} -R -s .),\"class\":\"has-notifications\"}"
    fi

    ${writeWaybarCache "\"$RESULT\""}
  '';

  githubMenuHelper = pkgs.writeShellScriptBin "waybar-github-menu" ''
    ${lib.optionalString ((config.khanelinix.services.sops.enable or false) && hasGithubAccessToken) ''
      export GH_TOKEN="$(< ${config.sops.secrets."github/access-token".path})"
    ''}

    NOTIFICATIONS_JSON=$(${getExe pkgs.gh} api notifications 2>/dev/null)

    if [ -z "$NOTIFICATIONS_JSON" ] || [ "$NOTIFICATIONS_JSON" = "[]" ]; then
      echo "No notifications" | ${dmenuCommand} -p "GitHub Notifications"
      exit 0
    fi

    # Format for dmenu: grouped by repo with icon + title entries.
    MENU_ENTRIES=$(echo "$NOTIFICATIONS_JSON" | ${getExe pkgs.jq} -r '
      def repo_name:
        .repository.full_name // .repository.name // "Unknown";

      def indent:
        "  ";

      def get_icon:
        if .subject.type == "Issue" then ""
        elif .subject.type == "Discussion" then "󰙯"
        elif .subject.type == "PullRequest" then ""
        elif .subject.type == "Commit" then ""
        else ""
        end;

      sort_by(repo_name, (.subject.title // ""))
      | group_by(repo_name)
      | map(
        map(indent + "\(repo_name): \(get_icon) \(.subject.title // "Untitled")")
        | join("\n")
      )
      | join("\n\n")
    ')
    SELECTED=$(echo "$MENU_ENTRIES" | ${dmenuCommand} -p "GitHub Notifications")
    SELECTED_NORMALIZED=$(echo "$SELECTED" | ${getExe pkgs.gnused} 's/^ *//')

    if [ -n "$SELECTED_NORMALIZED" ] && [ "''${SELECTED_NORMALIZED#*: }" != "$SELECTED_NORMALIZED" ]; then
      # Find the matching notification and get its URL.
      URL=$(echo "$NOTIFICATIONS_JSON" | ${getExe pkgs.jq} -r --arg selected "$SELECTED_NORMALIZED" '
        def repo_name:
          .repository.full_name // .repository.name // "Unknown";

        def get_icon:
          if .subject.type == "Issue" then ""
          elif .subject.type == "Discussion" then "󰙯"
          elif .subject.type == "PullRequest" then ""
          elif .subject.type == "Commit" then ""
          else ""
          end;

        .[]
        | select("\(repo_name): \(get_icon) \(.subject.title // "Untitled")" == $selected)
        | .subject.url
      ' | ${getExe' pkgs.coreutils "head"} -n1)
      WEB_URL=$(echo "$URL" | ${getExe pkgs.gnused} -E 's|api\.github\.com/repos/|github.com/|; s|/pulls/|/pull/|')

      ${getExe' pkgs.xdg-utils "xdg-open"} "$WEB_URL"
    fi
  '';

  weatherHelper = pkgs.writeShellScriptBin "waybar-weather-helper" ''
    ${mkWaybarCachePrelude "weather" 1800}

    ${lib.optionalString (config.khanelinix.services.sops.enable or false) ''
      LOCATION=$(${lib.getExe pkgs.jq} -ers '
      if length == 1 then .[0].wttr.location else null end
      | if type == "string" then
          if length > 0 and (test("[\u0000-\u001f\u007f]") | not) then .
          else error("weather location must be nonempty and contain no control characters") end
        else error("weather location must be a string") end
      ' ${lib.escapeShellArg "${config.home.homeDirectory}/weather_config.json"}) || exit $?
    ''}
    WEATHER_JSON="$(${getExe pkgs.wttrbar} --fahrenheit --ampm${
      lib.optionalString (config.khanelinix.services.sops.enable or false) " --location=\"$LOCATION\""
    })"

    if ! echo "$WEATHER_JSON" | ${getExe pkgs.jq} -e . >/dev/null 2>&1; then
      echo "$WEATHER_JSON"
      exit 0
    fi

    WEATHER_TOOLTIP=$(echo "$WEATHER_JSON" | ${getExe pkgs.jq} -r '.tooltip // ""' | ${getExe pkgs.gawk} '
      function trim(s) {
        sub(/^[[:space:]]+/, "", s)
        sub(/[[:space:]]+$/, "", s)
        return s
      }

      BEGIN {
        firstHeader = 1
      }

      {
        line = $0
        if (line ~ /<b>/) {
          gsub(/<\/?b>/, "", line)
          line = trim(line)

          if (line == "") {
            next
          }

          if (!firstHeader) {
            print ""
            print "────────────────────"
          }

          print line
          firstHeader = 0
          next
        }

        line = trim(line)
        if (line == "") {
          next
        }

        if (line ~ /⬆/ || line ~ /⬇/) {
          print "  " line
          print ""
          next
        }

        if (match(line, /^([^[:space:]]+)[[:space:]]+([^[:space:]]+)[[:space:]]+([^[:space:]]+)[[:space:]]+(.*)$/, fields)) {
          split(fields[4], descParts, ",")
          shortDesc = trim(descParts[1])
          print "  " fields[1] " " fields[2] " " fields[3] " " shortDesc
          next
        }

        print "  " line
      }
    ')

    RESULT="$(echo "$WEATHER_JSON" | ${getExe pkgs.jq} -c --arg tooltip "$WEATHER_TOOLTIP" '.tooltip = $tooltip')"
    if echo "$RESULT" | ${getExe pkgs.jq} -e . >/dev/null 2>&1; then
      ${writeWaybarCache "\"$RESULT\""}
    fi
  '';
in
{
  "custom/control-center-divider" = {
    format = "│";
    tooltip = false;
  };

  "custom/ellipses" = {
    format = "";
    tooltip = false;
  };

  "custom/codexbar" = {
    exec = codexbarWaybarCommand;
    return-type = "json";
    format = "{}";
    interval = 300;
    signal = 8;
    on-click = codexbarPopupCommand;
    on-click-right = "${getExe' pkgs.bash "bash"} -c '${getExe' pkgs.libnotify "notify-send"} -a CodexBar -t 8000 \"AI usage\" \"$(${codexbarWaybarCommand} | ${getExe pkgs.jq} -r .tooltip)\"'";
    tooltip = true;
    max-length = 24;
  };

  "custom/github" = {
    format = " {text}";
    return-type = "json";
    interval = 180;
    exec = "${getExe githubHelper}";
    on-click = "${getExe' pkgs.coreutils "sleep"} 0.1 && ${getExe githubMenuHelper}";
  };

  "custom/lock" = {
    format = "󰍁";
    tooltip = false;
    on-click = "${getExe config.programs.swaylock.package}";
  };

  "custom/meeting" = {
    exec = "meeting-mode waybar";
    interval = 3;
    tooltip-format = "Meeting mode: displays awake, notifications silenced\nClick to end · Right-click for audio devices";
    on-click = "meeting-mode off";
    on-click-right = "desktop-audio";
  };

  "custom/recording" = {
    exec = "${recorder} status";
    interval = 1;
    return-type = "json";
    on-click = "${recorder} stop";
  };

  "custom/notification" = {
    tooltip = true;
    format = "{icon} {text}";
    format-icons = {
      notification = "${notificationDot}";
      none = "";
      dnd-notification = "${notificationDot}";
      dnd-none = "";
      inhibited-notification = "${notificationDot}";
      inhibited-none = "";
      dnd-inhibited-notification = "${notificationDot}";
      dnd-inhibited-none = "";
    };
    return-type = "json";
    exec-if = "which ${getExe' config.services.swaync.package "swaync-client"}";
    exec = "${getExe' config.services.swaync.package "swaync-client"} -swb";
    on-click = "${getExe' pkgs.coreutils "sleep"} 0.1 && ${getExe' config.services.swaync.package "swaync-client"} -t -sw";
    on-click-right = "${getExe' pkgs.coreutils "sleep"} 0.1 && ${getExe' config.services.swaync.package "swaync-client"} -d -sw";
    escape = true;
  };

  "custom/power" = {
    format = "";
    tooltip = false;
    menu = "on-click";
    menu-file = pkgs.writeText "powermenu.xml" /* xml */ ''
      <?xml version="1.0" encoding="UTF-8"?>
      <interface>
       <object class="GtkMenu" id="menu">
        <child>
         <object class="GtkMenuItem" id="top">
          <property name="label">Activity</property>
         </object>
        </child>
        <child>
         <object class="GtkSeparatorMenuItem" id="delimiter1"/>
        </child>
        <child>
         <object class="GtkMenuItem" id="lock">
          <property name="label">Lock</property>
         </object>
        </child>
        <child>
         <object class="GtkMenuItem" id="logout">
          <property name="label">Logout</property>
         </object>
        </child>
        <child>
         <object class="GtkMenuItem" id="suspend">
          <property name="label">Suspend</property>
         </object>
        </child>
        <child>
         <object class="GtkMenuItem" id="hibernate">
          <property name="label">Hibernate</property>
         </object>
        </child>
        <child>
         <object class="GtkSeparatorMenuItem" id="delimiter2"/>
        </child>
        <child>
         <object class="GtkMenuItem" id="shutdown">
          <property name="label">Shutdown</property>
         </object>
        </child>
        <child>
         <object class="GtkMenuItem" id="reboot">
          <property name="label">Reboot</property>
         </object>
        </child>
       </object>
      </interface>
    '';
    menu-actions =
      let
        systemctl = getExe' pkgs.systemd "systemctl";
        poweroff = getExe' pkgs.systemd "poweroff";
        reboot = getExe' pkgs.systemd "reboot";
        terminal = getExe config.programs.kitty.package;
        top = getExe config.programs.btop.package;
      in
      {
        inherit reboot;
        shutdown = poweroff;

        hibernate = "${systemctl} hibernate";
        lock = import (lib.getFile "modules/home/programs/graphical/screenlockers/menu-command.nix") {
          inherit config lib;
        };
        suspend = "${systemctl} suspend";
        top = "${terminal} ${top}";
        logout = "wayland-session-stop";
      };
  };

  "custom/separator-right" = {
    format = "";
    tooltip = false;
  };

  "custom/separator-left" = {
    format = "";
    tooltip = false;
  };

  "custom/weather" = {
    exec = "${getExe weatherHelper}";
    return-type = "json";
    format = "{}";
    tooltip = true;
    interval = 3600;
  };

  "custom/wlogout" = {
    format = "";
    interval = "once";
    tooltip = false;
    on-click = "${getExe' pkgs.coreutils "sleep"} 0.1 && ${getExe pkgs.wlogout} -c 5 -r 5 -p layer-shell";
  };
}
