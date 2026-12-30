{
  description = "U-Boot builds for Pine64 ROCK64 (RK3328) with expanded kernel/initrd memory layout for NixOS and general Linux distros";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs = {
    self,
    nixpkgs,
  }: let
    memLayoutPatch = ./patches/0001-rockchip-rk3328-expand-space-for-decompressed-kernel.patch;
    lpddr3_933Dtsi = ./dts/rk3328-sdram-lpddr3-1866.dtsi;

    mkRock64UBoot = {
      pkgs,
      baseAttr,
      pname,
      use933 ? false,
    }:
      pkgs.${baseAttr}.overrideAttrs (old: {
        inherit pname;
        patches = (old.patches or []) ++ [memLayoutPatch];
        postPatch =
          (old.postPatch or "")
          + pkgs.lib.optionalString use933 ''
            cp ${lpddr3_933Dtsi} arch/arm/dts/rk3328-sdram-lpddr3-1600.dtsi
          '';
        postInstall =
          (old.postInstall or "")
          + ''
            if [ -f u-boot-rockchip-spi.bin ]; then
              cp u-boot-rockchip-spi.bin "$out/"
              echo "file binary-dist $out/u-boot-rockchip-spi.bin" >> "$out/nix-support/hydra-build-products"
            fi
          '';
      });

    mkPackages = pkgs: let
      uboot-rock64-666 = mkRock64UBoot {
        inherit pkgs;
        baseAttr = "ubootRock64v2";
        pname = "uboot-rock64-666";
      };
      uboot-rock64-1600 = mkRock64UBoot {
        inherit pkgs;
        baseAttr = "ubootRock64";
        pname = "uboot-rock64-1600";
      };
      uboot-rock64-933 = mkRock64UBoot {
        inherit pkgs;
        baseAttr = "ubootRock64";
        pname = "uboot-rock64-933";
        use933 = true;
      };
    in {
      inherit
        uboot-rock64-666
        uboot-rock64-1600
        uboot-rock64-933
        ;
      default = uboot-rock64-666;
    };
  in {
    packages = {
      aarch64-linux = mkPackages (import nixpkgs {
        system = "aarch64-linux";
      });
      x86_64-linux = mkPackages (import nixpkgs {
        localSystem = "x86_64-linux";
        crossSystem = "aarch64-linux";
      });
    };
  };
}
