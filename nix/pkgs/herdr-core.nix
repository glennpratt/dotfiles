# herdr-core (`hc`): the server behind the Herdr desktop app, which runs its
# terminals and agents. Not in nixpkgs (its `herdr` is the separate TUI).
#
# Release binaries rather than a source build: the source build needs Zig and
# a ghostty submodule whose Zig dependencies would need vendoring. The macOS
# binary is signed; the Linux ones are static.
#
# From the nix store, `hc update` and the app leave it alone and point to the
# package manager. The app finds it in ~/.nix-profile/bin.
#
# To update: bump version and copy the hashes from
# https://releases.herdr.dev/core/latest.json, converted with
#   nix hash convert --hash-algo sha256 --to sri <hex>
{
  lib,
  stdenvNoCC,
  fetchurl,
}:

let
  version = "0.1.23";
  targets = {
    aarch64-darwin = {
      target = "macos-aarch64";
      hash = "sha256-QmJ8uTKNGBuAqqgvZOT0BP198S+fjHIyadcgjV6nbQk=";
    };
    x86_64-darwin = {
      target = "macos-x86_64";
      hash = "sha256-4PtWoe1iCb//CCrXg0TitYR/vjEi21XfNV1bu0wqjjM=";
    };
    aarch64-linux = {
      target = "linux-aarch64";
      hash = "sha256-fqLUo+0dW4uTMx9yZmqr9uIZ3HPBeRqEq0/0pu+TSD0=";
    };
    x86_64-linux = {
      target = "linux-x86_64";
      hash = "sha256-wneaGD2NrlGD4Io0krf8sk6V1domOGQoNlqISpwCBm0=";
    };
  };
  release =
    targets.${stdenvNoCC.hostPlatform.system}
      or (throw "herdr-core: no release for ${stdenvNoCC.hostPlatform.system}");
in
stdenvNoCC.mkDerivation {
  pname = "herdr-core";
  inherit version;

  src = fetchurl {
    url = "https://releases.herdr.dev/core/${version}/herdr-core-${release.target}.tar.gz";
    inherit (release) hash;
  };

  sourceRoot = ".";

  # Keep the macOS signature intact.
  dontStrip = true;
  dontFixup = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 herdr-core $out/bin/herdr-core
    ln -s herdr-core $out/bin/hc
    install -Dm644 -t $out/share/doc/herdr-core LICENSE THIRD-PARTY-NOTICES
    runHook postInstall
  '';

  meta = {
    description = "Runs terminals and coding agents that keep going when their window closes";
    homepage = "https://github.com/herdrdev/herdr-core";
    license = lib.licenses.asl20;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = "hc";
    platforms = builtins.attrNames targets;
  };
}
