{
  flake.nixosModules.monitoring = {
    config,
    lib,
    pkgs,
    ...
  }: let
    cfg = config.nixconf.monitoring;
    host = config.networking.hostName;
    ntfyUrlPath = config.sops.secrets."ntfy-url".path;

    ntfySend = pkgs.writeShellScriptBin "ntfy-send" ''
            set -euo pipefail

            priority="default"
            tags=""

            while [ "$#" -gt 0 ]; do
              case "$1" in
                --priority)
                  if [ "$#" -lt 2 ]; then
                    echo "Error: --priority requires a value" >&2
                    exit 1
                  fi
                  priority="$2"
                  shift 2
                  ;;
                --tags)
                  if [ "$#" -lt 2 ]; then
                    echo "Error: --tags requires a value" >&2
                    exit 1
                  fi
                  tags="$2"
                  shift 2
                  ;;
                --)
                  shift
                  break
                  ;;
                *)
                  break
                  ;;
              esac
            done

            if [ "$#" -lt 1 ]; then
              echo "Usage: ntfy-send [--priority <p>] [--tags <csv>] <title> [message]" >&2
              exit 1
            fi

            title="$(printf '%s' "$1" | ${pkgs.coreutils}/bin/tr -d '\r\n')"
            priority="$(printf '%s' "$priority" | ${pkgs.coreutils}/bin/tr -d '\r\n')"
            tags="$(printf '%s' "$tags" | ${pkgs.coreutils}/bin/tr -d '\r\n')"
            shift

            if [ "$#" -gt 0 ]; then
              body="$*"
            elif [ ! -t 0 ]; then
              body="$(${pkgs.coreutils}/bin/cat)"
            else
              body=""
            fi

            if [ ! -r "${ntfyUrlPath}" ]; then
              echo "ntfy-url secret is not readable at ${ntfyUrlPath}" >&2
              exit 1
            fi

            url="$(${pkgs.coreutils}/bin/tr -d '\r\n' < "${ntfyUrlPath}")"
            if [ -z "$url" ]; then
              echo "ntfy-url secret is empty" >&2
              exit 1
            fi

            # Keep payload under ntfy.sh's 4096-byte inline limit so it renders as a push notification
            body_bytes="$(printf '%s' "$body" | ${pkgs.coreutils}/bin/wc -c)"
            if [ "$body_bytes" -gt 3500 ]; then
              body="$(printf '%s' "$body" | ${pkgs.coreutils}/bin/head -c 3500)
      ... (truncated)"
            fi

            args=(
              -fsS
              --connect-timeout 5
              --max-time 15
              --retry 2
              --retry-connrefused
              -H "Title: $title"
              -H "Priority: $priority"
            )
            if [ -n "$tags" ]; then
              args+=(-H "Tags: $tags")
            fi

            # Pass secret URL via curl config file descriptor instead of argv (/proc/<pid>/cmdline)
            printf '%s' "$body" | ${pkgs.curl}/bin/curl "''${args[@]}" \
              -K <(printf 'url = "%s"\n' "''${url//\"/\\\"}") \
              --data-binary @- >/dev/null
    '';

    smartdNotify = pkgs.writeShellScript "smartd-ntfy" ''
      set -euo pipefail

      body="$(${pkgs.coreutils}/bin/cat || true)"
      failtype="''${SMARTD_FAILTYPE:-Alert}"
      device="''${SMARTD_DEVICE:-unknown device}"
      if [ -z "$body" ] && [ -n "''${SMARTD_FULLMESSAGE:-}" ]; then
        body="$SMARTD_FULLMESSAGE"
      fi

      printf '%s' "$body" | ${ntfySend}/bin/ntfy-send \
        --priority urgent \
        --tags warning,floppy_disk \
        "[${host}] SMART $failtype on $device"
    '';
  in {
    options.nixconf.monitoring = {
      watchedServices = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [];
        description = "Systemd service names (without .service) that trigger notify-failure@ on failure.";
      };

      diskUsageThreshold = lib.mkOption {
        type = lib.types.ints.between 1 100;
        default = 85;
        description = "Disk usage percentage threshold for ntfy alerts.";
      };

      smartd = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Enable smartd drive health monitoring with ntfy notifications.";
      };

      notifyBin = lib.mkOption {
        type = lib.types.str;
        readOnly = true;
        default = "${ntfySend}/bin/ntfy-send";
        description = "Path to the ntfy-send helper binary.";
      };
    };

    config = {
      sops.secrets."ntfy-url" = {
        owner = "root";
        mode = "0400";
      };

      environment.systemPackages = [ntfySend];

      systemd.services = lib.mkMerge [
        (lib.genAttrs cfg.watchedServices (_: {
          onFailure = ["notify-failure@%n.service"];
        }))
        {
          "notify-failure@" = {
            description = "Send ntfy alert when %i fails";
            after = ["network-online.target"];
            wants = ["network-online.target"];
            unitConfig = {
              StartLimitIntervalSec = 600;
              StartLimitBurst = 5;
            };
            serviceConfig.Type = "oneshot";
            scriptArgs = "%i";
            script = ''
              unit="$1"
              logs="$(${pkgs.systemd}/bin/journalctl -u "$unit" -n 25 --no-pager --output=short-iso 2>&1 || true)"
              printf '%s' "$logs" | ${ntfySend}/bin/ntfy-send \
                --priority high \
                --tags warning,rotating_light \
                "[${host}] $unit failed"
            '';
          };

          disk-usage-check = {
            description = "Check mounted filesystems and alert via ntfy if above threshold";
            after = ["network-online.target"];
            wants = ["network-online.target"];
            serviceConfig.Type = "oneshot";
            script = ''
                            set -euo pipefail
                            threshold="${toString cfg.diskUsageThreshold}"
                            alerts=""

                            while read -r pct fs mount; do
                              pct_num="''${pct%\%}"
                              [[ "$pct_num" =~ ^[0-9]+$ ]] || continue
                              if [ "$pct_num" -ge "$threshold" ]; then
                                alerts="''${alerts}''${mount} (''${fs}): ''${pct} used
              "
                              fi
                            done < <(${pkgs.coreutils}/bin/df -P -l --output=pcent,source,target -x tmpfs -x devtmpfs -x squashfs -x overlay -x efivarfs | ${pkgs.coreutils}/bin/tail -n +2)

                            if [ -n "$alerts" ]; then
                              summary="$(${pkgs.coreutils}/bin/df -h -l -x tmpfs -x devtmpfs -x squashfs -x overlay -x efivarfs)"
                              printf 'Filesystems at or above %s%%:\n%s\n%s\n' "$threshold" "$alerts" "$summary" | \
                                ${ntfySend}/bin/ntfy-send \
                                  --priority high \
                                  --tags warning,floppy_disk \
                                  "[${host}] Disk usage >= ''${threshold}%"
                            fi
            '';
          };
        }
      ];

      systemd.timers.disk-usage-check = {
        description = "Periodic disk usage check";
        wantedBy = ["timers.target"];
        timerConfig = {
          OnCalendar = "*-*-* 00/6:15:00";
          RandomizedDelaySec = "5min";
          Persistent = true;
        };
      };

      services.smartd = lib.mkIf cfg.smartd {
        enable = true;
        autodetect = true;
        # Monitor all attributes + weekly short test (Sun 03:00) and monthly long test (1st 04:00)
        defaults.autodetected = "-a -s (S/../../7/03|L/../01/./04)";
        notifications = {
          wall.enable = false;
          x11.enable = false;
          systembus-notify.enable = false;
          mail = {
            enable = true;
            recipient = "root";
            mailer = "${smartdNotify}";
          };
        };
      };
    };
  };
}
