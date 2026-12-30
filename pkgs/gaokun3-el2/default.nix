{
  fetchFromGitHub,
  lib,
  llvmPackages,
  python3,
  runCommand,
  stdenv,
  stdenvNoCC,
}:
let
  sources = import ./sources.nix { inherit fetchFromGitHub; };
  clangUnwrapped = llvmPackages.clang-unwrapped;
  lld = llvmPackages.lld;

  selfPkg = stdenv.mkDerivation {
    pname = "gaokun3-el2";
    version = "0.1.0";

    src = ./.;

    strictDeps = true;

    nativeBuildInputs = [
      clangUnwrapped
      lld
      python3
    ];

    # EFI 固件运行时不提供 glibc 栈保护运行库。
    hardeningDisable = [ "stackprotector" ];

    buildPhase = ''
      runHook preBuild

      work="$TMPDIR/build"
      mkdir -p "$work/qebspil" "$work/gnu-efi" "$work/dtc" "$work/inc" "$work/obj"

      cp -r ${sources.qebspil}/src "$work/qebspil/src"
      cp ${sources.qebspil}/COPYING "$work/qebspil/COPYING"
      cp -r ${sources.gnuEfi}/inc "$work/gnu-efi/inc"
      cp -r ${sources.dtc}/libfdt "$work/dtc/libfdt"
      chmod -R u+w "$work"

      # 提供 qebspil fw.c 所需的最小 ELF32 常量与结构体，避免依赖宿主机 glibc 头文件。
      cat > "$work/inc/elf.h" <<'EOF'
      #ifndef GAOKUN3_MIN_ELF_H
      #define GAOKUN3_MIN_ELF_H
      #include <stdint.h>
      #define ELFMAG      "\177ELF"
      #define SELFMAG     4
      #define EI_CLASS    4
      #define EI_VERSION  6
      #define ELFCLASS32  1
      #define EV_CURRENT  1
      #define PT_NULL     0
      #define PT_LOAD     1
      typedef uint16_t Elf32_Half;
      typedef uint32_t Elf32_Word;
      typedef uint32_t Elf32_Off;
      typedef uint32_t Elf32_Addr;
      typedef struct {
          unsigned char e_ident[16];
          Elf32_Half    e_type;
          Elf32_Half    e_machine;
          Elf32_Word    e_version;
          Elf32_Addr    e_entry;
          Elf32_Off     e_phoff;
          Elf32_Off     e_shoff;
          Elf32_Word    e_flags;
          Elf32_Half    e_ehsize;
          Elf32_Half    e_phentsize;
          Elf32_Half    e_phnum;
          Elf32_Half    e_shentsize;
          Elf32_Half    e_shnum;
          Elf32_Half    e_shstrndx;
      } Elf32_Ehdr;
      typedef struct {
          Elf32_Word p_type;
          Elf32_Off  p_offset;
          Elf32_Addr p_vaddr;
          Elf32_Addr p_paddr;
          Elf32_Word p_filesz;
          Elf32_Word p_memsz;
          Elf32_Word p_flags;
          Elf32_Word p_align;
      } Elf32_Phdr;
      #endif
      EOF

      cat > "$work/inc/stdlib.h" <<'EOF'
      #ifndef GAOKUN3_MIN_STDLIB_H
      #define GAOKUN3_MIN_STDLIB_H
      #include <stddef.h>
      #endif
      EOF

      cat > "$work/inc/string.h" <<'EOF'
      #ifndef GAOKUN3_MIN_STRING_H
      #define GAOKUN3_MIN_STRING_H
      #include <stddef.h>
      void *memcpy(void *dest, const void *src, size_t n);
      void *memmove(void *dest, const void *src, size_t n);
      void *memset(void *dest, int ch, size_t n);
      int memcmp(const void *a, const void *b, size_t n);
      void *memchr(const void *s, int c, size_t n);
      size_t strlen(const char *s);
      size_t strnlen(const char *s, size_t maxlen);
      int strcmp(const char *a, const char *b);
      int strncmp(const char *a, const char *b, size_t n);
      char *strchr(const char *s, int c);
      char *strrchr(const char *s, int c);
      #endif
      EOF

      # 裁剪 qebspil 的 fw.c 与 pil.c：外部/内置固件加载与资源释放由 pil_bridge.c 接管。
      python3 - "$work/qebspil/src/fw.c" "$work/qebspil/src/pil.c" <<'PY'
      import sys
      from pathlib import Path

      fw_path, pil_path = Path(sys.argv[1]), Path(sys.argv[2])
      fw = fw_path.read_text()
      fw_path.write_text(
          fw[:fw.index("static EFI_STATUS fw_read_file")]
          + fw[fw.index("/* Used to upgrade"):fw.index("void fw_free(")]
      )
      pil = pil_path.read_text()
      pil_path.write_text(pil[:pil.index("void pil_free(")])
      PY

      TARGET="--target=aarch64-unknown-windows"
      COMMON_CFLAGS=(
        "$TARGET"
        -ffreestanding
        -fno-stack-protector
        -fno-stack-check
        -mno-stack-arg-probe
        -fshort-wchar
        -fno-builtin
        -O2
        -ffunction-sections
        -fdata-sections
      )

      # 1. 编译最小独立模块（main.c / sl.c / initrd_lf2.c / sl_trampoline.S）
      for src_file in main sl initrd_lf2; do
        clang "''${COMMON_CFLAGS[@]}" -std=c11 -Wall -Wextra -Werror \
          -Isrc -c "src/$src_file.c" -o "$work/obj/$src_file.o"
      done
      clang "$TARGET" -c src/sl_trampoline.S -o "$work/obj/sl_trampoline.o"

      # 2. 编译 qebspil 核心、只读 libfdt 与 pil_bridge.c
      QEB_CFLAGS=(
        "''${COMMON_CFLAGS[@]}"
        -std=gnu11
        -I"$work/inc"
        -I"$work/gnu-efi/inc"
        -I"$work/gnu-efi/inc/aarch64"
        -I"$work/gnu-efi/inc/protocol"
        -I"$work/qebspil/src"
        -I"$work/dtc/libfdt"
        -Isrc
        -Wall
        -Wextra
        -Werror
        -Wno-gnu-alignof-expression
      )
      clang "''${QEB_CFLAGS[@]}" -c src/pil_bridge.c -o "$work/obj/pil_bridge.o"
      for qfile in scm external/cache event pil-types pil fw; do
        out_name="$(basename "$qfile")"
        clang "''${QEB_CFLAGS[@]}" -c "$work/qebspil/src/$qfile.c" -o "$work/obj/qeb_$out_name.o"
      done
      for fdt_file in fdt fdt_ro; do
        clang "''${COMMON_CFLAGS[@]}" -std=gnu11 \
          -I"$work/inc" -I"$work/dtc/libfdt" \
          -Wall -Wextra -Wno-sign-compare \
          -c "$work/dtc/libfdt/$fdt_file.c" -o "$work/obj/$fdt_file.o"
      done

      # 3. 链接为标准 ARM64 PE32+ EFI_APPLICATION
      lld-link \
        /subsystem:efi_application \
        /entry:EfiMain \
        /nodefaultlib \
        /base:0 \
        /filealign:512 \
        /opt:ref \
        /timestamp:0 \
        /out:"$work/gaokun3-el2-stub.efi" \
        "$work"/obj/*.o

      runHook postBuild
    '';

    doCheck = true;

    checkPhase = ''
      runHook preCheck

      # 编译并运行宿主 C 单元测试（含边界与越界检查）
      "$CC" -std=c11 -O2 -Wall -Wextra -Werror -Isrc \
        tests/host_test.c -o "$TMPDIR/host_test"
      "$TMPDIR/host_test"

      # 运行组装脚本单元测试并验证刚链接出的 stub PE32+ 完整性与节区追加
      python3 tests/test_wrap.py "$TMPDIR/build/gaokun3-el2-stub.efi"

      runHook postCheck
    '';

    installPhase = ''
      runHook preInstall

      install -Dm0644 "$TMPDIR/build/gaokun3-el2-stub.efi" \
        "$out/share/gaokun3/gaokun3-el2-stub.efi"

      install -Dm0755 tools/wrap-el2-efi.py \
        "$out/libexec/gaokun3-el2/wrap-el2-efi.py"

      mkdir -p "$out/bin"
      cat > "$out/bin/gaokun3-el2-wrap" <<EOF
      #!${stdenv.shell}
      exec ${python3}/bin/python3 "$out/libexec/gaokun3-el2/wrap-el2-efi.py" \
        --stub "$out/share/gaokun3/gaokun3-el2-stub.efi" \
        "\$@"
      EOF
      chmod 0755 "$out/bin/gaokun3-el2-wrap"

      install -Dm0644 "$TMPDIR/build/qebspil/COPYING" \
        "$out/share/licenses/gaokun3-el2/COPYING.gpl2"

      runHook postInstall
    '';

    passthru = {
      # 极薄内核包装器：保留既有内核的 modules/dtbs/dev/version/modDirVersion，
      # 不重新编译内核，仅将启动入口 Image 替换为内嵌原 Image、tcblaunch.exe 与
      # 3 个 DSP 固件的独立 EL2 EFI 应用。
      wrapKernel =
        {
          kernel,
          tcblaunch ? null,
          adspFirmware ? null,
          cdspFirmware ? null,
          slpiFirmware ? null,
        }:
        let
          mkWrapped =
            k:
            let
              hasUnfree =
                tcblaunch != null || adspFirmware != null || cdspFirmware != null || slpiFirmware != null;
              wrapped = stdenvNoCC.mkDerivation {
                name = "${k.name}-el2-wrapped";
                inherit (k) version;

                dontUnpack = true;
                dontBuild = true;

                installPhase = ''
                  runHook preInstall
                  mkdir -p "$out"
                  for item in ${k}/*; do
                    base="$(basename "$item")"
                    if [ "$base" != "Image" ]; then
                      ln -s "$item" "$out/$base"
                    fi
                  done

                  ${selfPkg}/bin/gaokun3-el2-wrap \
                    --linux ${lib.escapeShellArg "${k}/Image"} \
                    ${lib.optionalString (tcblaunch != null) "--tcblaunch ${lib.escapeShellArg tcblaunch}"} \
                    ${lib.optionalString (adspFirmware != null) "--adsp-fw ${lib.escapeShellArg adspFirmware}"} \
                    ${lib.optionalString (cdspFirmware != null) "--cdsp-fw ${lib.escapeShellArg cdspFirmware}"} \
                    ${lib.optionalString (slpiFirmware != null) "--slpi-fw ${lib.escapeShellArg slpiFirmware}"} \
                    --output "$out/Image"
                  runHook postInstall
                '';

                passthru = (k.passthru or { }) // {
                  inherit (k)
                    config
                    configfile
                    dev
                    features
                    kernelAtLeast
                    kernelOlder
                    modDirVersion
                    modules
                    structuredExtraConfig
                    ;
                  unwrappedKernel = k;
                  containsUnfreePayloads = hasUnfree;
                  override = f: mkWrapped (k.override f);
                  overrideAttrs = f: mkWrapped (k.overrideAttrs f);
                };

                meta = (k.meta or { }) // {
                  description = "gaokun3-el2 EFI-wrapped ${k.meta.description or k.name}";
                };
              };
            in
            wrapped;
        in
        mkWrapped kernel;

      # 完整自包含的单文件 EL2 EFI 应用（含 .linux/.initrd/.dtb/.cmdline/.tcb/.q*），
      # 供 GRUB chainloader、Limine efi_chainload、rEFInd 或 UEFI 固件直启使用。
      buildStandaloneEfi =
        {
          kernel,
          initrd,
          devicetree,
          cmdline,
          tcblaunch ? null,
          adspFirmware ? null,
          cdspFirmware ? null,
          slpiFirmware ? null,
          name ? "gaokun3-el2.efi",
        }:
        runCommand name
          {
            passthru = {
              inherit selfPkg;
            };
          }
          ''
            ${selfPkg}/bin/gaokun3-el2-wrap \
              --linux ${lib.escapeShellArg kernel} \
              --initrd ${lib.escapeShellArg initrd} \
              --dtb ${lib.escapeShellArg devicetree} \
              --cmdline ${lib.escapeShellArg cmdline} \
              ${lib.optionalString (tcblaunch != null) "--tcblaunch ${lib.escapeShellArg tcblaunch}"} \
              ${lib.optionalString (adspFirmware != null) "--adsp-fw ${lib.escapeShellArg adspFirmware}"} \
              ${lib.optionalString (cdspFirmware != null) "--cdsp-fw ${lib.escapeShellArg cdspFirmware}"} \
              ${lib.optionalString (slpiFirmware != null) "--slpi-fw ${lib.escapeShellArg slpiFirmware}"} \
              --output "$out"
          '';
    };

    meta = {
      description = "Standalone ARM64 EFI application for gaokun3 EL2 Secure Launch and DSP preload";
      homepage = "https://github.com/gaokun3/nixos-gaokun3";
      # 融合 BSD-3-Clause (slbounce/gaokun3-macos) 与 GPL-2.0-only (qebspil)，
      # 纯 stub 包不含任何专有固件或 tcblaunch.exe，有效分发许可为 GPL-2.0-only。
      license = lib.licenses.gpl2Only;
      platforms = lib.platforms.aarch64;
    };
  };
in
selfPkg
