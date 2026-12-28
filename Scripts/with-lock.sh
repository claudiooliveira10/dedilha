#!/bin/sh
# Corre um comando com exclusividade entre todos os terminais e agentes deste Mac.
#   with-lock.sh comando [argumentos]
# PAINEL_LOCK_WAIT: segundos de espera (600 por omissão). PAINEL_LOCK_FILE: ficheiro do bloqueio.
# Sai com 75 se o bloqueio não ficar livre a tempo. O bloqueio é do núcleo (flock): desaparece com o
# processo que o tem, mesmo que este seja morto, por isso nunca fica um bloqueio velho para limpar.
set -eu
[ $# -gt 0 ] || { echo "uso: $0 comando [argumentos]" >&2; exit 64; }

# Já dentro do bloqueio (build.sh chamado por with-lock.sh): não esperar por nós próprios.
[ -z "${PAINEL_LOCK_HELD:-}" ] || exec "$@"

lock="${PAINEL_LOCK_FILE:-/private/tmp/painel-$(id -u).lock}"
export PAINEL_LOCK_HELD=1
exec /usr/bin/lockf -k -t "${PAINEL_LOCK_WAIT:-600}" "$lock" "$@"
