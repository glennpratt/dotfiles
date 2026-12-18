# Personal clones of Herdr's shipped mods and `main` layout, built from the
# upstream source at the app's version plus the patches in ./herdr-mods.
#
# Herdr replaces its own mods and layouts whole on every start, so edits to
# them don't last; clones named differently are left alone (see the app's
# AGENTS.md, "Herdr's own layouts and mods are read-only"). Instead of
# carrying hand-edited clones, derive them: patch upstream, then rename.
#
# The patched mod is `worktree`, but the shipped `menu`, `new-menu`,
# `sheet-side` and `sheet-tabs` open it by name, so those are cloned too and
# pointed at the clone, and `main` is cloned to use the cloned sheet mods.
# Output: mods/my-*/ and layouts/my-main.json, copied into ~/.config/herdr-app.
#
# To update: bump version (the app's), set hash to lib.fakeHash and rebuild.
# A patch that no longer applies fails the build; refresh it against the new
# source. Drop it once upstream has the feature (herdrdev/herdr-app#1191).
{
  lib,
  stdenvNoCC,
  fetchFromGitHub,
}:

let
  # Mods cloned, in dependency order irrelevant: each name is rewritten to
  # "${prefix}${name}" wherever one mod opens another or the layout uses it.
  cloned = [
    "worktree"
    "menu"
    "new-menu"
    "sheet-side"
    "sheet-tabs"
  ];
  prefix = "my-";
  layout = "main";
in
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "herdr-mods";
  version = "0.1.21";

  src = fetchFromGitHub {
    owner = "herdrdev";
    repo = "herdr-app";
    tag = "v${finalAttrs.version}";
    hash = "sha256-JC3gNoaSXypf6Zy5nukTGfYXSA1lzpIZAoTkjnBErsI=";
  };

  patches = [ ./herdr-mods/worktree-relative-dir.patch ];

  dontConfigure = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out/mods $out/layouts
    ${lib.concatMapStringsSep "\n" (m: ''
      cp -r defaults/mods/${m} $out/mods/${prefix}${m}
    '') cloned}
    cp defaults/layouts/${layout}.json $out/layouts/${prefix}${layout}.json
    chmod -R u+w $out

    # Rewrite how one mod opens another (`mod: "x"`, `"mod": "x"`) and a
    # mod's own asset paths (`mods/x/`).
    ${lib.concatMapStringsSep "\n" (m: ''
      find $out -type f \( -name '*.js' -o -name '*.json' \) -exec sed -i -E \
        -e 's|(mod"?: *")${m}"|\1${prefix}${m}"|g' \
        -e 's|mods/${m}/|mods/${prefix}${m}/|g' {} +
    '') cloned}

    # Every rewrite must have left the originals unreferenced.
    if grep -rEn '(mod"?: *")(${lib.concatStringsSep "|" cloned})"' $out; then
      echo "herdr-mods: an unrenamed mod reference is left" >&2
      exit 1
    fi
    runHook postInstall
  '';

  meta = {
    description = "Patched, renamed clones of Herdr's shipped worktree mods and main layout";
    homepage = "https://github.com/herdrdev/herdr-app";
    license = lib.licenses.asl20;
    platforms = lib.platforms.all;
  };
})
