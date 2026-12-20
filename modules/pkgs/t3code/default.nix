{
  perSystem = {
    lib,
    pkgs,
    ...
  }: let
    arch = pkgs.stdenv.hostPlatform.node.arch;
    t3codeUnwrapped = pkgs.t3code.unwrapped.overrideAttrs (old: {
      postPatch =
        (old.postPatch or "")
        + ''
          cp .env.example .env
        '';
      postFixup =
        (old.postFixup or "")
        + lib.optionalString pkgs.stdenv.hostPlatform.isLinux ''
          # Patch bundled Linux native modules (koffi + transcribe-cpp for voice input,
          # plus sharp/utf-8-validate/xa11y) so Electron's Node runtime can dlopen them.
          for module in \
            "$out"/libexec/t3code/node_modules/.pnpm/@koromix+koffi-linux-${arch}@*/node_modules/@koromix/koffi-linux-${arch}/linux_${arch}/koffi.node \
            "$out"/libexec/t3code/node_modules/.pnpm/@img+sharp-linux-${arch}@*/node_modules/@img/sharp-linux-${arch}/lib/*.node \
            "$out"/libexec/t3code/node_modules/.pnpm/@img+sharp-libvips-linux-${arch}@*/node_modules/@img/sharp-libvips-linux-${arch}/lib/libvips-cpp.so.* \
            "$out"/libexec/t3code/node_modules/.pnpm/utf-8-validate@*/node_modules/utf-8-validate/prebuilds/linux-${arch}/utf-8-validate.node; do
            if [ -f "$module" ] && [ ! -L "$module" ]; then
              patchelf --add-rpath ${lib.makeLibraryPath [pkgs.stdenv.cc.cc.lib]} "$module"
            fi
          done

          for libfile in "$out"/libexec/t3code/node_modules/.pnpm/@transcribe-cpp+linux-${arch}-*@*/node_modules/@transcribe-cpp/linux-${arch}-*/*.so; do
            if [ -f "$libfile" ] && [ ! -L "$libfile" ]; then
              patchelf --add-rpath ${lib.makeLibraryPath [pkgs.stdenv.cc.cc.lib pkgs.vulkan-loader]} "$libfile"
            fi
          done

          for module in "$out"/libexec/t3code/node_modules/.pnpm/@crowecawcaw+xa11y-linux-${arch}-gnu@*/node_modules/@crowecawcaw/xa11y-linux-${arch}-gnu/*.node; do
            if [ -f "$module" ] && [ ! -L "$module" ]; then
              patchelf --add-rpath ${lib.makeLibraryPath [pkgs.libxkbcommon]} "$module"
            fi
          done
        '';
    });
  in {
    packages.t3code =
      (pkgs.t3code.override {
        t3code-unwrapped = t3codeUnwrapped;
        t3code-resource-monitor = pkgs.t3code.resourceMonitor;
        enableCodex = false;
        enableJujutsu = true;
      }).overrideAttrs (old: let
        patchedBuildCommand =
          builtins.replaceStrings
          [''wrapProgram "$program"'']
          [''wrapProgram "$program" --set-default T3CODE_DESKTOP_LAUNCHER_PATH /run/current-system/sw/bin/t3code-desktop'']
          old.buildCommand;
      in {
        buildCommand = assert lib.assertMsg (patchedBuildCommand != old.buildCommand)
        "t3code wrapper: expected 'wrapProgram \"$program\"' in upstream buildCommand"; patchedBuildCommand;
      });
  };
}
