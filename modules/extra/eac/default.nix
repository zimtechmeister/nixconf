{
  flake.nixosModules.eac = {
    config,
    lib,
    pkgs,
    extendModules,
    ...
  }: let
    sources = import ./_opensuse-sources.nix;
    misc = pkgs.callPackage ./_opensuse-misc.nix {inherit sources;};
    kernel = pkgs.callPackage ./_opensuse-kernel.nix {
      inherit sources;
      inherit (misc) opensuseCA;
      kmps = ["bcachefs"];
      # Otherwise callPackage fills it from `pkgs.kernelPatches`.
      kernelPatches = [];
    };

    esp = config.boot.loader.efi.efiSysMountPoint;
    sdboot = "${misc.opensuseSystemdBoot}/systemd-bootx64.efi";
    efiLabel = "NixOS EAC";
    configurationLimit = 1;
    eacServiceLibs = with pkgs; [systemd stdenv.cc.cc.lib];

    # Linked as $out/eac rather than a standard NixOS specialisation so Limine
    # does not add a useless menu entry for it or waste ESP space duplicating it.
    eacSystem =
      (extendModules {
        modules = [
          {
            specialisation = lib.mkOverride 0 {};
            isSpecialisation = lib.mkOverride 0 true;
            system.nixos.tags = ["eac"];

            boot.kernelPackages = lib.mkForce (pkgs.linuxPackagesFor kernel);
            boot.extraModulePackages = lib.mkForce [];
            boot.kernelPatches = lib.mkForce [];
            boot.kernelParams = [
              "lockdown=integrity"
              "iommu.passthrough=0"
              "intel_iommu=on"
              "amd_iommu=on"
              "module.sig_enforce=1"
              "sysctl.kernel.kexec_load_disabled=1"
            ];
            security.lsm = lib.mkForce [
              "landlock"
              "lockdown"
              "yama"
              "integrity"
              "bpf"
            ];

            hardware.graphics = {
              enable = true;
              enable32Bit = true;
            };

            security.polkit = {
              enable = true;
              enablePkexecWrapper = true;
            };

            programs.nix-ld = {
              enable = true;
              libraries = eacServiceLibs;
            };

            # Epic's installer writes its binary and vendor units to these directories
            # and fails if they do not exist.
            systemd.tmpfiles.rules = [
              "d /usr/local/bin 0755 root root -"
              "d /usr/lib/systemd/system/sockets.target.d 0755 root root -"
            ];

            # NixOS does not read /usr/lib/systemd/system, where Epic's installer writes
            # these units; declare the equivalent socket and on-demand service in /etc.
            systemd.sockets.easyanticheat_eos = {
              description = "Easy Anti-Cheat (Epic Online Services) - starts the anti-cheat service when a protected game launches";
              documentation = ["https://easy.ac"];
              wantedBy = ["sockets.target"];
              socketConfig.ListenSequentialPacket = "@easyanticheat_eos";
            };
            systemd.services.easyanticheat_eos = {
              description = "Easy Anti-Cheat (Epic Online Services)";
              documentation = ["https://easy.ac"];
              requires = ["easyanticheat_eos.socket"];
              startLimitIntervalSec = 10;
              startLimitBurst = 20;
              unitConfig.ConditionPathExists = "/usr/local/bin/easyanticheat_eos";
              environment = {
                EAC_MODE_SERVICE = "1";
                NIX_LD = pkgs.stdenv.cc.bintools.dynamicLinker;
                NIX_LD_LIBRARY_PATH = lib.makeLibraryPath eacServiceLibs;
              };
              serviceConfig = {
                ExecStart = "/usr/local/bin/easyanticheat_eos";
                Type = "notify";
                NotifyAccess = "main";
                NonBlocking = true;
                TimeoutStartSec = 10;
              };
            };
          }
        ];
      })
      .config
      .system
      .build
      .toplevel;

    installer = pkgs.replaceVarsWith {
      src = ./install-entries.sh;
      isExecutable = true;
      replacements = {
        inherit (pkgs) bash;
        path = lib.makeBinPath (with pkgs; [coreutils gawk gnused util-linux efibootmgr diffutils]);
        configurationLimit = toString configurationLimit;
        sdboot = misc.opensuseSystemdBoot;
        efiLabel = lib.escapeShellArg efiLabel;
        canTouchEfiVariables =
          if config.boot.loader.efi.canTouchEfiVariables
          then "1"
          else "0";
      };
    };

    eacReboot = pkgs.writeShellApplication {
      name = "eac-reboot";
      runtimeInputs = with pkgs; [coreutils findutils gawk efibootmgr config.systemd.package];
      text = ''
        if [ "$(id -u)" -ne 0 ]; then
          echo "eac-reboot: run with sudo" >&2
          exit 1
        fi
        # Boot once into the openSUSE-signed systemd-boot firmware entry and
        # select the newest EAC generation. Next reboot returns to Limine.
        entry=""
        if [ -d "${esp}/loader/entries" ]; then
          entry=$(find "${esp}/loader/entries" -maxdepth 1 -name 'eac-generation-*.conf' -printf '%f\n' | sort -t- -k3 -n | tail -1)
        fi
        [ -n "$entry" ] || {
          echo "eac-reboot: no EAC boot entry installed" >&2
          exit 1
        }
        efiboot=$(efibootmgr)
        num=$(awk -v label=${lib.escapeShellArg efiLabel} '
          /^Boot[0-9A-Fa-f]{4}\*? / {
            id = substr($1, 5, 4)
            rest = substr($0, length($1) + 2)
            sub(/\t.*/, "", rest)
            if (rest == label) { print id; exit }
          }
        ' <<< "$efiboot")
        [ -n "$num" ] || {
          echo "eac-reboot: no firmware boot entry labelled '${efiLabel}'" >&2
          exit 1
        }
        bootctl --esp-path="${esp}" set-oneshot "$entry"
        efibootmgr -q -n "$num"
        echo "Rebooting into $entry via Boot$num (${efiLabel})"
        systemctl reboot
      '';
    };

    eacCheck = pkgs.writeShellApplication {
      name = "eac-check";
      runtimeInputs = with pkgs; [coreutils diffutils gnugrep mokutil config.systemd.package];
      runtimeEnv = {
        inherit esp;
        opensuse_sdboot = sdboot;
      };
      text = builtins.readFile ./check.sh;
    };
  in {
    config = lib.mkMerge [
      {
        environment.systemPackages = [
          eacReboot
          eacCheck
          pkgs.efibootmgr
          pkgs.mokutil
        ];
      }

      (lib.mkIf (!config.isSpecialisation) {
        assertions = [
          {
            assertion = config.boot.loader.limine.enable && config.boot.loader.limine.secureBoot.enable;
            message = "eac module expects boot.loader.limine with secureBoot enabled.";
          }
        ];

        # Stage the openSUSE Secure Boot CA into sbctl's custom db directory.
        # sbctl skips symlinks, so C+ copies the DER certificate as a regular file.
        systemd.tmpfiles.rules = [
          "d /var/lib/sbctl/keys/custom/db 0700 root root -"
          "C+ /var/lib/sbctl/keys/custom/db/opensuse-secureboot-ca.der - - - - ${misc.opensuseCA}/opensuse-ca.der"
        ];

        # Ensure fresh Secure Boot key enrollments include the staged openSUSE CA.
        boot.loader.limine.secureBoot.autoEnrollKeys.extraArgs = [
          "--custom"
        ];

        # Link the EAC boot closure at $out/eac for install-entries.sh.
        system.systemBuilderCommands = ''
          ln -s ${eacSystem} $out/eac
        '';

        # Install openSUSE-signed systemd-boot, EAC kernel/initrd, and UEFI entry
        # after Limine finishes installing.
        boot.loader.limine.extraInstallCommands = ''
          (
            shopt -s nullglob
            ${installer} "${esp}" /nix/var/nix/profiles/system-*-link
          )
        '';
      })
    ];
  };
}
