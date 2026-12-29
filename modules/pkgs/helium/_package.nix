{
  lib,
  stdenv,
  fetchurl,
  buildPackages,
  alsa-lib,
  at-spi2-atk,
  at-spi2-core,
  atk,
  cairo,
  coreutils,
  cups,
  dbus,
  dpkg,
  expat,
  fontconfig,
  freetype,
  gdk-pixbuf,
  glib,
  adwaita-icon-theme,
  gsettings-desktop-schemas,
  gtk3,
  gtk4,
  qt6,
  kdePackages,
  libx11,
  libxscrnsaver,
  libxcomposite,
  libxcursor,
  libxdamage,
  libxext,
  libxfixes,
  libxi,
  libxrandr,
  libxrender,
  libxtst,
  libdrm,
  libGL,
  libkrb5,
  libuuid,
  libxkbcommon,
  libxshmfence,
  libgbm,
  nspr,
  nss,
  pango,
  pciutils,
  pipewire,
  snappy,
  speechd-minimal,
  udev,
  wayland,
  xdg-utils,
  libxcb,
  vulkan-loader,
  zlib,
  commandLineArgs ? "",
  pulseSupport ? true,
  libpulseaudio,
  libvaSupport ? true,
  libva,
  enableVideoAcceleration ? libvaSupport,
  vulkanSupport ? false,
  enableVulkan ? vulkanSupport,
  plasmaSupport ? false,
}: let
  inherit
    (lib)
    optional
    optionals
    optionalString
    makeLibraryPath
    makeSearchPathOutput
    makeBinPath
    strings
    escapeShellArg
    ;

  deps =
    [
      stdenv.cc.cc.lib
      alsa-lib
      at-spi2-atk
      at-spi2-core
      atk
      cairo
      cups
      dbus
      expat
      fontconfig
      freetype
      gdk-pixbuf
      glib
      gtk3
      gtk4
      libdrm
      libx11
      libGL
      libxkbcommon
      libxscrnsaver
      libxcomposite
      libxcursor
      libxdamage
      libxext
      libxfixes
      libxi
      libxrandr
      libxrender
      libxshmfence
      libxtst
      libuuid
      libgbm
      nspr
      nss
      pango
      pciutils # ANGLE dlopens libpci to identify GPUs, including for VA-API device selection.
      pipewire
      udev
      wayland
      libxcb
      zlib
      snappy
      speechd-minimal
      libkrb5
      vulkan-loader # Chromium and Dawn dlopen libvulkan.so.1 by name.
      qt6.qtbase
    ]
    ++ optionals plasmaSupport [
      kdePackages.plasma-integration
      kdePackages.breeze
    ]
    ++ optional pulseSupport libpulseaudio
    ++ optional libvaSupport libva;

  rpath = makeLibraryPath deps + ":" + makeSearchPathOutput "lib" "lib64" deps;
  binpath = makeBinPath deps;

  enableFeatures =
    optionals enableVideoAcceleration [
      "AcceleratedVideoDecodeLinuxGL"
      "AcceleratedVideoEncoder"
    ]
    ++ optional enableVulkan "Vulkan";

  disableFeatures = optionals enableVideoAcceleration [
    "UseChromeOSDirectVideoDecoder"
  ];
in
  stdenv.mkDerivation (finalAttrs: {
    pname = "helium";
    version = "0.23.4.1";

    __structuredAttrs = true;
    strictDeps = true;

    src = fetchurl {
      url = "https://github.com/imputnet/helium-linux/releases/download/${finalAttrs.version}/helium-bin_${finalAttrs.version}-1_amd64.deb";
      hash = "sha256-75EjIMbbC4bN+JEQUSlYcgk/ndOHXtzOXIuTeZyV2k0=";
    };

    dontConfigure = true;
    dontBuild = true;
    dontPatchELF = true;
    doInstallCheck = true;

    nativeBuildInputs = [
      dpkg
      (buildPackages.wrapGAppsHook3.override {
        makeWrapper = buildPackages.makeShellWrapper;
      })
    ];

    buildInputs = [
      glib
      gsettings-desktop-schemas
      gtk3
      gtk4
      adwaita-icon-theme
    ];

    installPhase = ''
      runHook preInstall

      mkdir -p $out/bin

      cp -R usr/share $out/share
      cp -R opt $out/opt

      wrapper=$out/opt/helium/helium-wrapper
      substituteInPlace "$wrapper" \
        --replace-fail '#!/bin/sh' "#!${stdenv.shell}" \
        --replace-fail 'CHROME_VERSION_EXTRA=deb' 'CHROME_VERSION_EXTRA=nix' \
        --replace-fail 'CHROME_WRAPPER' 'WRAPPER'

      ln -sf "$wrapper" $out/bin/helium

      for exe in $out/opt/helium/{helium,helium_crashpad_handler,chromedriver}; do
        patchelf \
          --set-interpreter "$(cat $NIX_CC/nix-support/dynamic-linker)" \
          --set-rpath "${rpath}:$out/opt/helium" \
          "$exe"
      done

      for lib in $out/opt/helium/{libEGL.so,libGLESv2.so,libvk_swiftshader.so,libqt6_shim.so}; do
        patchelf --set-rpath "${rpath}:$out/opt/helium" "$lib"
      done

      # ANGLE loads this copy by path; the NixOS-patched loader finds ICDs under /run/opengl-driver.
      rm $out/opt/helium/libvulkan.so.1
      ln -s ${lib.getLib vulkan-loader}/lib/libvulkan.so.1 $out/opt/helium/libvulkan.so.1

      substituteInPlace $out/share/applications/helium.desktop \
        --replace-fail 'Exec=helium' "Exec=$out/bin/helium"

      runHook postInstall
    '';

    preFixup = ''
      gappsWrapperArgs+=(
        --prefix LD_LIBRARY_PATH : "${rpath}"
        --prefix PATH : "${binpath}"
        --suffix PATH : "${lib.makeBinPath [xdg-utils coreutils]}"
        --set WRAPPER "${finalAttrs.pname}"
        --prefix QT_PLUGIN_PATH : "${qt6.qtbase}/lib/qt-6/plugins"
        ${optionalString plasmaSupport ''
        --prefix QT_PLUGIN_PATH : "${kdePackages.plasma-integration}/lib/qt-6/plugins"
        --prefix QT_PLUGIN_PATH : "${kdePackages.breeze}/lib/qt-6/plugins"
      ''}
        ${optionalString (enableFeatures != []) ''
        --add-flags "--enable-features=${strings.concatStringsSep "," enableFeatures}\''${NIXOS_OZONE_WL:+\''${WAYLAND_DISPLAY:+,WaylandWindowDecorations}}"
      ''}
        ${optionalString (disableFeatures != []) ''
        --add-flags "--disable-features=${strings.concatStringsSep "," disableFeatures}"
      ''}
        --add-flags "\''${NIXOS_OZONE_WL:+\''${WAYLAND_DISPLAY:+--ozone-platform-hint=auto}}"
        --add-flags "\''${NIXOS_OZONE_WL:+\''${WAYLAND_DISPLAY:+--enable-wayland-ime=true}}"
        ${optionalString (commandLineArgs != "") ''
        --add-flags ${escapeShellArg commandLineArgs}
      ''}
      )
    '';

    installCheckPhase = ''
      runHook preInstallCheck
      $out/opt/helium/helium --version
      $out/bin/helium --version
      runHook postInstallCheck
    '';

    meta = {
      homepage = "https://helium.computer";
      description = "Private, fast, and honest web browser based on Chromium";
      license = lib.licenses.gpl3Only;
      sourceProvenance = with lib.sourceTypes; [binaryNativeCode];
      platforms = ["x86_64-linux"];
      mainProgram = "helium";
    };
  })
