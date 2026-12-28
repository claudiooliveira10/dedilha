#!/bin/sh
# Gera o projeto e compila uma das apps, com o bloqueio comum.
#   build.sh ipad|mac [argumentos extra do xcodebuild]
# DERIVED_DATA: pasta dos artefactos, sempre fora do projeto.
# PAINEL_JOBS: tarefas em paralelo (4 por omissão).
# MAC_SIGNING=adhoc (omissão) | team
#   adhoc: abre neste Mac sem perfil, mas sem o grupo de porta-chaves (Config/Mac/Dedilha.entitlements menos essa chave).
#   team:  assinatura automática da equipa, com todas as permissões; precisa de um perfil para macOS.
set -eu
here=$(cd "$(dirname "$0")" && pwd -P)
[ -n "${PAINEL_LOCK_HELD:-}" ] || exec "$here/with-lock.sh" "$here/build.sh" "$@"

app=$(dirname "$here")
platform="${1:-}"
[ $# -eq 0 ] || shift
derived="${DERIVED_DATA:-$(getconf DARWIN_USER_CACHE_DIR)painel-dd}"
derived=$(python3 -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "$derived")
root=$(git -C "$app" rev-parse --show-toplevel 2>/dev/null || dirname "$app")
case "$derived/" in
  "$root"/*) echo "DERIVED_DATA tem de ficar fora do projeto: $derived" >&2; exit 64 ;;
esac
mkdir -p "$derived"

free_gb=$(df -g "$derived" | awk 'NR==2 {print $4}')
[ "$free_gb" -ge 5 ] || { echo "Só há $free_gb GB livres; são precisos 5." >&2; exit 74; }

case "$platform" in
  ipad)
    scheme="Dedilha iPad"
    destination="generic/platform=iOS Simulator"
    set -- ONLY_ACTIVE_ARCH=YES ARCHS="$(uname -m)" "$@" ;;
  mac)
    scheme="Dedilha Mac"
    destination="platform=macOS,arch=$(uname -m)"
    case "${MAC_SIGNING:-adhoc}" in
      team) ;;
      adhoc)
        entitlements="$derived/Dedilha-adhoc.entitlements"
        cp "$app/Config/Mac/Dedilha.entitlements" "$entitlements"
        /usr/libexec/PlistBuddy -c "Delete :keychain-access-groups" "$entitlements"
        set -- CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= \
          CODE_SIGN_ENTITLEMENTS="$entitlements" "$@" ;;
      *) echo "MAC_SIGNING tem de ser adhoc ou team" >&2; exit 64 ;;
    esac ;;
  *) echo "uso: $0 ipad|mac [argumentos do xcodebuild]" >&2; exit 64 ;;
esac

cd "$app"
xcodegen generate --quiet --spec project.yml
exec xcodebuild build -quiet -project Painel.xcodeproj -scheme "$scheme" -configuration Debug \
  -destination "$destination" -derivedDataPath "$derived" -jobs "${PAINEL_JOBS:-4}" "$@"
