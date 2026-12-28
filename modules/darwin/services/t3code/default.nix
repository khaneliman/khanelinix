{
  config,
  lib,
  pkgs,

  ...
}:
let
  cfg = config.khanelinix.services.t3code;
  homeCfg = lib.khanelinix.hmUserConfig config;
  policy = import ../../../common/services/t3code/policy.nix { inherit homeCfg pkgs; };
  hostEntries = lib.concatMap (host: [
    "127.0.0.1 ${host}"
    "::1 ${host}"
  ]) policy.blockedHosts;
in
{
  imports = [ ../../../common/services/t3code ];

  config.system.activationScripts.postActivation.text = lib.mkAfter ''
    (
      set -eu

      policyDir="/Library/Application Support/T3Code"
      policyPath="$policyDir/policy.json"
      managedPreferencesPath="/Library/Managed Preferences/com.t3tools.t3code.plist"
      hostsFile="/etc/hosts"
      beginMarker="# BEGIN khanelinix t3code"
      endMarker="# END khanelinix t3code"

      hasCompleteBlock=false
      if [ -f "$hostsFile" ] && /usr/bin/awk -v begin="$beginMarker" -v end="$endMarker" '
        $0 == begin { seen = 1; next }
        seen && $0 == end { found = 1; exit }
        END { exit !found }
      ' "$hostsFile"; then
        hasCompleteBlock=true
      fi

      ${lib.optionalString cfg.policy.enable ''
        if [ -e "$managedPreferencesPath" ]; then
          echo >&2 "Warning: skipping $policyPath because $managedPreferencesPath exists; T3 Code refuses two policy sources."
        else
          /usr/bin/install -d -m 0755 -o root -g wheel "$policyDir"
          if [ -L "$policyPath" ] || [ ! -f "$policyPath" ] || ! /usr/bin/cmp -s "${policy.file}" "$policyPath"; then
            /usr/bin/install -m 0644 -o root -g wheel "${policy.file}" "$policyPath"
          fi
        fi

        tmpHosts="$(/usr/bin/mktemp /tmp/khanelinix-hosts.XXXXXX)"
        trap '/bin/rm -f "$tmpHosts"' EXIT

        if [ "$hasCompleteBlock" = true ]; then
          /usr/bin/awk -v begin="$beginMarker" -v end="$endMarker" '
            $0 == begin { skip = 1; next }
            skip && $0 == end { skip = 0; next }
            !skip { print }
          ' "$hostsFile" > "$tmpHosts"
        elif [ -f "$hostsFile" ]; then
          /usr/bin/awk '{ print }' "$hostsFile" > "$tmpHosts"
        else
          : > "$tmpHosts"
        fi

        {
          /usr/bin/printf '%s\n' "$beginMarker"
          /usr/bin/printf '%s\n' ${lib.escapeShellArgs hostEntries}
          /usr/bin/printf '%s\n' "$endMarker"
        } >> "$tmpHosts"

        if [ ! -f "$hostsFile" ] || ! /usr/bin/cmp -s "$tmpHosts" "$hostsFile"; then
          /usr/bin/install -m 0644 -o root -g wheel "$tmpHosts" "$hostsFile"
          /usr/bin/dscacheutil -flushcache >/dev/null 2>&1 || true
          /usr/bin/killall -HUP mDNSResponder >/dev/null 2>&1 || true
        fi
      ''}

      ${lib.optionalString (!cfg.policy.enable) ''
        if [ -f "$policyPath" ] && /usr/bin/grep -Eq '"organization"[[:space:]]*:[[:space:]]*"khanelinix"' "$policyPath"; then
          /bin/rm -f "$policyPath"
        fi

        if [ "$hasCompleteBlock" = true ]; then
          tmpHosts="$(/usr/bin/mktemp /tmp/khanelinix-hosts.XXXXXX)"
          trap '/bin/rm -f "$tmpHosts"' EXIT

          /usr/bin/awk -v begin="$beginMarker" -v end="$endMarker" '
            $0 == begin { skip = 1; next }
            skip && $0 == end { skip = 0; next }
            !skip { print }
          ' "$hostsFile" > "$tmpHosts"

          if ! /usr/bin/cmp -s "$tmpHosts" "$hostsFile"; then
            /usr/bin/install -m 0644 -o root -g wheel "$tmpHosts" "$hostsFile"
            /usr/bin/dscacheutil -flushcache >/dev/null 2>&1 || true
            /usr/bin/killall -HUP mDNSResponder >/dev/null 2>&1 || true
          fi
        fi
      ''}
    )
  '';
}
