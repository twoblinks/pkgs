# Written by twoblinks' release job: changes here are lost. The programs are
# finished archives, fetched by the hashes in programs/<program>.json.
{
  description = "Programs of Two Blinks";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

  outputs =
    { self, nixpkgs }:
    let
      inherit (nixpkgs) lib;
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];
      # Without a program there is no such directory.
      files = lib.optionalAttrs (builtins.pathExists "${self}/programs") (
        builtins.readDir "${self}/programs"
      );
      programs = lib.mapAttrs' (
        file: _:
        lib.nameValuePair (lib.removeSuffix ".json" file) (lib.importJSON "${self}/programs/${file}")
      ) files;
      programsFor = system: lib.filterAttrs (_: program: program.files ? ${system}) programs;

      package =
        pkgs: name: program:
        let
          inherit (pkgs.stdenv.hostPlatform) system isLinux;
          app = "${program.title}.app";
          # Those of nixpkgs in place of the archive's, and those that the
          # program opens for its window.
          libraries = map (attr: lib.getLib pkgs.${attr}) program.libraries;
        in
        pkgs.stdenv.mkDerivation {
          pname = name;
          inherit (program) version;
          src = pkgs.fetchurl { inherit (program.files.${system}) url sha256; };
          sourceRoot = ".";

          nativeBuildInputs = lib.optional isLinux pkgs.autoPatchelfHook;
          buildInputs = lib.optionals isLinux ([ (lib.getLib pkgs.stdenv.cc.cc) ] ++ libraries);
          runtimeDependencies = lib.optionals isLinux libraries;

          dontConfigure = true;
          dontBuild = true;
          dontStrip = true;
          # The Mac app stays as it was signed.
          dontFixup = !isLinux;
          installPhase =
            if isLinux then
              ''
                runHook preInstall
                mkdir -p $out
                cp -R */. $out/
                mkdir -p $out/share/doc/${name}
                mv $out/LICENSE.txt $out/licenses.txt $out/share/doc/${name}/
                for library in $out/lib/*; do
                  for dir in ${lib.escapeShellArgs (map (l: "${l}/lib") libraries)}; do
                    if [ -e "$dir/''${library##*/}" ]; then rm -f "$library"; fi
                  done
                done
                runHook postInstall
              ''
            else
              ''
                runHook preInstall
                mkdir -p $out/Applications $out/bin
                cp -R ${lib.escapeShellArg app} $out/Applications/
                printf '#!%s\nexec "%s" "$@"\n' ${pkgs.runtimeShell} \
                  "$out/Applications/"${lib.escapeShellArg app}"/Contents/MacOS/${name}" > $out/bin/${name}
                chmod +x $out/bin/${name}
                runHook postInstall
              '';

          meta = {
            inherit (program) description;
            homepage = "https://dl.two-blinks.net/${name}/";
            license = map (license: {
              fullName = license.name;
              inherit (license) url;
              free = false;
            }) program.licenses;
            sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
            platforms = lib.attrNames program.files;
            mainProgram = name;
          };
        };
    in
    {
      # These packages are allowed here, although their licence is not free.
      packages = lib.genAttrs systems (
        system:
        lib.mapAttrs (package (
          import nixpkgs {
            inherit system;
            config.allowUnfreePredicate = pkg: programs ? ${lib.getName pkg};
          }
        )) (programsFor system)
      );

      # For your own nixpkgs, which decides about such licences itself.
      overlays.default =
        final: prev: lib.mapAttrs (package final) (programsFor prev.stdenv.hostPlatform.system);
    };
}
