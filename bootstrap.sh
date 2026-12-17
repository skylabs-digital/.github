#!/usr/bin/env bash
#
# bootstrap.sh — deja una máquina nueva (macOS o Linux) lista para trabajar en
# la flota Skylabs.
#
#   curl -fsSL https://raw.githubusercontent.com/skylabs-digital/.github/main/bootstrap.sh | bash
#
# Se corre UNA VEZ POR MÁQUINA. Después, cada repo se alista con un comando:
#
#   git clone <repo> && cd <repo> && sl setup
#
# ─────────────────────────────────────────────────────────────────────────────
# QUÉ HACE, en orden. Cada paso es idempotente: volver a correrlo no reinstala
# nada ni pisa nada.
#
#   1. Verifica que estén `node` (>= 24), `gh`, `sops` y `age`. Lo que falte,
#      te lo dice y te PREGUNTA antes de instalarlo: en macOS con `brew`; en
#      Linux bajando el binario oficial, pineado y verificado por sha256, a tu
#      usuario (ver "EN LINUX", abajo).
#      Con `sops` no alcanza con que esté: tiene que ser 3.10 o más nuevo, que
#      es desde donde sabe usar una clave SSH como identidad, y hoy se descifra
#      con tu clave SSH. Si el que tenés es más viejo, entra en la lista de lo
#      que hay que ACTUALIZAR, igual que un node corto: si no, esta máquina
#      pasaría verde por acá para morir recién en el paso 5.
#      `age` ya no genera ninguna identidad tuya, pero sigue en la lista, y hay
#      un porqué: está escrito en la sección 1 (herramientas), más abajo.
#      También mira que esté `psql`, que `sl setup` usa para crear la base de
#      cada repo. Ése NO lo instala: en Linux sale del gestor de paquetes de la
#      distro, que pide sudo. Si falta, te lo dice al final con el comando
#      exacto para tu sistema (`sudo apt install postgresql-client`, …).
#   2. `corepack enable` — es lo que da `yarn`; los repos lo declaran en
#      `packageManager` y no traen yarn adentro.
#   3. `gh auth status`. Si no hay sesión, `gh auth login` pidiendo los DOS
#      scopes que la flota necesita y que `gh` no da por defecto; si ya la hay
#      pero al token le falta alguno, `gh auth refresh -s <el que falte>`:
#        · `read:packages` — sin él, instalar el CLI desde GitHub Packages
#          devuelve 403 (paso 4);
#        · `admin:public_key` — sin él, no se puede subir tu clave pública
#          SSH a tu cuenta de GitHub (paso 5, sea operador o developer).
#      Son los dos pasos que hoy nadie sabe que existen, y cada uno se cobra
#      una tarde.
#   4. Instala el CLI de la flota, PINEADO a la versión de abajo (nunca `latest`),
#      con el token que `gh auth token` resuelve en tu máquina, en el momento.
#   5. Tu identidad, según tu team en GitHub (`gh api user/teams`; si no se
#      puede leer, te pregunta):
#      · OPERADOR (team `skylabs-digital/operators`): llama a `sl auth init`,
#        que te da de alta como operador. Tu identidad es tu cuenta de GitHub,
#        y tu clave es una SSH tuya —por defecto la de siempre,
#        `~/.ssh/id_ed25519`—: con ella descifra sops y con ella entrás al
#        bastión. No se genera ninguna clave age, y no hay ningún PR. Elige tu
#        clave (en una terminal te las lista, con las que no sirven y por qué,
#        y genera una nueva sin passphrase si hace falta), la sube a tu cuenta
#        de GitHub si no estaba, le pide a infra que corra su reconciliador
#        —el que lee el team y reescribe el registro— y espera a que te sume y
#        a que CI re-cifre, avisándote cuando ya podés descifrar.
#      · DEVELOPER (cualquier otro): tu credencial es una dev key contra QA que
#        da `sl auth key`, firmando con una clave SSH tuya que tiene que estar
#        en tu cuenta de GitHub. Mira si alguna de `~/.ssh/*.pub` está en
#        github.com/<login>.keys; si tenés una que no está, te ofrece subirla
#        con `gh ssh-key add`; si no tenés ninguna, te dice cómo generarla.
#        Después ofrece `sl registry sync` y `sl auth key --ttl 12h`.
#
# QUÉ INSTALA: sólo lo de arriba, y sólo lo que falte. En macOS todo con `brew`,
# salvo el CLI, que va con `npm install -g`. Nada con `sudo`, en ningún sistema.
#
# EN LINUX no hay un gestor de paquetes que sirva sin `sudo` y que traiga las
# versiones que hacen falta (el `sops` de las distros suele no estar, o ser
# anterior a 3.10). Así que lo que falte se baja de su release oficial, en una
# versión PINEADA acá abajo y verificado contra un sha256 escrito en este
# archivo: si el hash no coincide, no se instala nada.
#   · gh, sops, age → ~/.local/bin
#   · node          → ~/.local/share/skylabs/tools/node-<versión>, con node,
#                     npm, npx y corepack enlazados en ~/.local/bin
#   · yarn          → `corepack enable` deja su shim en ~/.local/bin
#   · sl            → con el npm de ese node; si el prefijo global de npm no es
#                     tuyo (un node de apt), con --prefix ~/.local
# Si ~/.local/bin no está en tu PATH, el script lo usa igual durante la corrida
# y al final te dice qué línea agregar (no toca tu profile). Necesita `curl`,
# `tar`, `xz` y `sha256sum`; si falta alguno, te dice cómo instalarlo y corta.
# Un node, sops, etc. que ya tengas por otro lado (apt, nvm, fnm) se respeta:
# no se pisa ni se duplica.
#
# QUÉ NO HACE — y son garantías, no omisiones:
#
#   · NO escribe ningún secreto. El token sale de `gh auth token` en el momento,
#     vive en el entorno del `npm` que este script lanza, y no se guarda en
#     ningún archivo ni se imprime nunca.
#   · NO toca `~/.zshrc`, `~/.bash_profile` ni ningún otro profile. No hay
#     ninguna variable que tengas que exportar para que la flota ande: `sl` le
#     inyecta las credenciales a los procesos que lanza.
#   · NO instala "lo último". El CLI va pineado acá abajo, a la vista. Un
#     `curl | bash` que instala latest es un canal de despliegue automático
#     hacia las laptops del equipo.
#   · NO instala Homebrew por vos. Su instalador te pide que agregues una línea
#     a tu profile, y este script no toca profiles: si falta brew, te da el
#     comando y salís a correrlo vos.
#   · NO clona ningún repo ni corre nada con `sudo`.
#
# CI queda fuera de alcance a propósito: resuelve lo suyo con el
# `NODE_AUTH_TOKEN` de Actions.
#
# Fuente: https://github.com/skylabs-digital/.github/blob/main/bootstrap.sh
# ─────────────────────────────────────────────────────────────────────────────

set -euo pipefail

# La versión del CLI está pineada A PROPÓSITO. Para subirla hace falta un PR a
# este repo, que es lo que vuelve auditable lo que corre en las máquinas del
# equipo. `sl` avisa solo cuando se quedó viejo contra un descriptor nuevo.
CLI_PAQUETE="@skylabs-digital/cli"
CLI_VERSION="2.37.0"
CLI_REGISTRY="https://npm.pkg.github.com"
NODE_MAYOR_MINIMO=24

# El piso de sops, y no es una preferencia: `sl auth init` se planta abajo de
# esto (SOPS_MINIMO en su preflight). Es la versión desde la que sops sabe usar
# una clave SSH como identidad age, que es con lo que hoy se descifra.
SOPS_MAYOR_MINIMO=3
SOPS_MENOR_MINIMO=10

CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/skylabs"

# ── Linux: qué se baja, pineado y con su sha256 ──────────────────────────────
#
# Subir una versión = cambiar la versión Y los dos hashes, en un PR. Los hashes
# de gh, sops y node salen del archivo de checksums que publica cada release
# (gh_<v>_checksums.txt, sops-v<v>.checksums.txt, SHASUMS256.txt de nodejs.org);
# age no publica uno, así que es el sha256 del tarball bajado de su release.
LINUX_BIN_DIR="$HOME/.local/bin"
LINUX_TOOLS_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/skylabs/tools"
LINUX_BIN_EN_PATH=true

# Los *_SHA256_<arch> se leen por indirección (sha_pineado), que shellcheck no sigue.
# shellcheck disable=SC2034
{
GH_VERSION="2.107.0"
GH_SHA256_amd64="3ff57ee1d323cf8ccb836f8fa4e59b9490aec0ebf596478e90f2ddd796bbb270"
GH_SHA256_arm64="2aa49071b5cc4665ae6f3af7d513f874fa9a648daf0aa4107f0630444ffbca1f"

SOPS_VERSION="3.13.3"
SOPS_SHA256_amd64="e5bec3346a873ae91d871550f3e698c1aad962aff462a080e40f25fde17fef6b"
SOPS_SHA256_arm64="53b0abacd38ef1b12a66d6c100956691b9cefce018d91f81e73ddf7438b94d77"

AGE_VERSION="1.4.0"
AGE_SHA256_amd64="63d2f666efd5456eff86c956449ecb322f2b6eb6c5a5af4714ebb318650867cd"
AGE_SHA256_arm64="2d6f8a8c3eb30f365103993601a71fce71e57eeccf6a4c43c42192f899eab436"

NODE_VERSION="24.24.0"
NODE_SHA256_amd64="e18f625c59096773a08eabc889e41a9b44a265478ca3ad36441b66f8216dde17"
NODE_SHA256_arm64="1d72b6c0f94bed300f455af7a57c373b1b899cf6768c51176b336a200db5de31"
}

# ── salida ───────────────────────────────────────────────────────────────────

if [[ -t 1 ]]; then
  C_OK=$'\033[32m'; C_AVISO=$'\033[33m'; C_ERR=$'\033[31m'; C_TIT=$'\033[1m'; C_OFF=$'\033[0m'
else
  C_OK=""; C_AVISO=""; C_ERR=""; C_TIT=""; C_OFF=""
fi

titulo()  { printf '\n%s%s%s\n' "$C_TIT" "$*" "$C_OFF"; }
info()    { printf '  %s\n' "$*"; }
ok()      { printf '  %s✓%s %s\n' "$C_OK" "$C_OFF" "$*"; }
aviso()   { printf '  %s!%s %s\n' "$C_AVISO" "$C_OFF" "$*"; }
morir()   { printf '\n%s✗ %s%s\n\n' "$C_ERR" "$*" "$C_OFF" >&2; exit 1; }

# ── entrada ──────────────────────────────────────────────────────────────────
#
# Corriendo como `curl … | bash`, el script ES el stdin del shell: no se puede
# preguntar nada por ahí. Se abre `/dev/tty`, que es la terminal de verdad.
# Si no hay ninguna (un CI, un cron), no se pregunta ni se instala nada: el
# script dice qué falta y corta.

# Ojo: que `/dev/tty` exista no quiere decir que se pueda abrir — un proceso sin
# terminal de control la ve ahí y falla con "Device not configured". Por eso se
# prueba a abrirla de verdad, en un subshell para que el error no se propague.
TTY_IN=""
if [[ -t 0 ]]; then
  TTY_IN="/dev/stdin"
elif ( : </dev/tty ) 2>/dev/null; then
  TTY_IN="/dev/tty"
fi

hay_terminal() { [[ -n "$TTY_IN" ]]; }

# Pregunta por sí o por no. Default NO: nada se instala por inercia.
confirmar() {
  local pregunta="$1" respuesta=""
  hay_terminal || return 1
  printf '  %s [s/N] ' "$pregunta"
  IFS= read -r respuesta <"$TTY_IN" || respuesta=""
  [[ "$respuesta" == [sSyY]* ]]
}

# ── 0. dónde estamos ─────────────────────────────────────────────────────────

if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
  # El encabezado entero, menos el shebang: de la línea 2 a la de "Fuente:".
  # Por patrón y no por número, para que crecer el encabezado no corte `--help`.
  sed -n '2,/^# Fuente:/p' "$0" 2>/dev/null || true
  exit 0
fi

SO="$(uname -s)"
case "$SO" in
  Darwin|Linux) ;;
  *) morir "Este bootstrap es para macOS o Linux, y esto es '${SO}'. Instalá gh, sops (>= ${SOPS_MAYOR_MINIMO}.${SOPS_MENOR_MINIMO}), age y node (>= ${NODE_MAYOR_MINIMO}) a mano, y el CLI con: npm install -g ${CLI_PAQUETE}@${CLI_VERSION}" ;;
esac

[[ "${EUID:-$(id -u)}" -ne 0 ]] ||
  morir "No corras esto con sudo: instala en tu usuario, y con root te dejaría archivos que después no podés escribir."

titulo "Bootstrap de la flota Skylabs — CLI pineado a ${CLI_PAQUETE}@${CLI_VERSION}"
hay_terminal || aviso "Sin terminal interactiva: voy a verificar todo, pero no instalo nada sin poder preguntarte."

# ── 1. herramientas ──────────────────────────────────────────────────────────

titulo "1/5 · Herramientas"

FALTAN=()          # herramientas a instalar
ACTUALIZAR=()      # herramientas a actualizar

if [[ "$SO" == "Darwin" ]]; then
  # shellcheck disable=SC2016  # el $(curl …) es literal: es el comando que tiene
  # que correr la persona, no algo que expandamos nosotros.
  command -v brew >/dev/null 2>&1 || morir "$(
    printf 'Falta Homebrew, y es de donde sale todo lo demás.\n'
    printf '  Instalalo con el comando oficial y volvé a correr este script:\n\n'
    printf '    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"\n\n'
    printf '  (Su instalador te va a pedir que agregues una línea a tu profile:\n'
    printf '   hacelo vos. Este script no toca profiles.)'
  )"
  ok "brew — $(brew --version 2>/dev/null | head -1)"
else
  case "$(uname -m)" in
    x86_64|amd64)  ARCH="amd64" ;;
    aarch64|arm64) ARCH="arm64" ;;
    *) morir "Arquitectura '$(uname -m)' sin binarios pineados acá (hay amd64 y arm64). Instalá gh, sops, age y node a mano y volvé a correr este script." ;;
  esac

  # Lo mínimo para bajar y verificar. No lo instalamos nosotros: pide sudo.
  faltan_base=()
  for cmd in curl tar xz sha256sum; do
    command -v "$cmd" >/dev/null 2>&1 || faltan_base+=("$cmd")
  done
  [[ ${#faltan_base[@]} -eq 0 ]] || morir "$(
    printf 'Faltan %s, que hacen falta para bajar y verificar las herramientas.\n' "${faltan_base[*]}"
    printf '  Instalalos vos (pide sudo, y este script no usa sudo) y volvé a correrlo:\n\n'
    printf '    sudo apt install curl tar xz-utils coreutils     # Debian/Ubuntu\n'
    printf '    sudo dnf install curl tar xz coreutils           # Fedora'
  )"

  # ~/.local/bin entra al PATH de ESTA corrida, para encontrar lo que se instala.
  # Tu profile no se toca: si no estaba, al final te decimos qué línea agregar.
  case ":$PATH:" in
    *":$LINUX_BIN_DIR:"*) ;;
    *) LINUX_BIN_EN_PATH=false; export PATH="$LINUX_BIN_DIR:$PATH" ;;
  esac
  ok "linux/${ARCH} — lo que falte va a ${LINUX_BIN_DIR}, pineado y verificado por sha256"
fi

# ¿Lo instaló este script, y por eso le corresponde actualizarlo? Uno que vino
# por otro lado (apt, nvm, fnm, el binario suelto) no se pisa: dejaría dos.
es_nuestro() {
  local ruta real
  ruta="$(command -v "$1" 2>/dev/null)" || return 1
  if [[ "$SO" == "Darwin" ]]; then
    [[ "$ruta" == "$(brew --prefix)"/* ]]
  else
    real="$(readlink -f "$ruta" 2>/dev/null || printf '%s' "$ruta")"
    [[ "$ruta" == "$LINUX_BIN_DIR"/* || "$real" == "$LINUX_TOOLS_DIR"/* ]]
  fi
}
DE_DONDE="$([[ "$SO" == "Darwin" ]] && echo "brew" || echo "este script")"

# `age` ya no es parte de tu identidad: desde que los operadores salen de
# GitHub, tu clave es una SSH y sops la usa directo (por eso hace falta sops
# >= 3.10). Sigue en la lista igual, y no es inercia: `sl doctor` —el comando
# que este mismo script te recomienda al final— chequea el binario `age`, y una
# máquina que todavía tenga una clave age del modelo anterior la deriva con
# `age-keygen -y`. Sacarlo de acá dejaría rojo un doctor que hoy está verde.
for cmd in gh age; do
  if command -v "$cmd" >/dev/null 2>&1; then
    ok "$cmd — $(command -v "$cmd")"
  else
    aviso "$cmd — no está"
    FALTAN+=("$cmd")
  fi
done

# sops va aparte porque no alcanza con que esté: `sl auth init` corta en seco
# con un sops anterior a 3.10, que es la versión desde la que una clave SSH
# sirve de identidad age. Y ése es justamente el caso que este paso existe para
# atajar: una máquina que YA tenía sops 3.9 pasa verde por acá si sólo miramos
# que el binario exista, y recién muere en el paso 5, cuando ya instaló todo.
#
# `--disable-version-check` no es cosmético, y es la misma bandera que usa el
# CLI: sin ella `sops --version` sale a la red a preguntarle a GitHub si hay
# una versión nueva —una máquina sin internet se quedaría colgada acá— y desde
# sops 3.13 imprime encima un párrafo de deprecación más largo que la respuesta.
if command -v sops >/dev/null 2>&1; then
  sops_v="$(sops --version --disable-version-check 2>/dev/null | head -1 || true)"
  # Un sops lo bastante viejo no conoce la bandera y no imprime nada: ahí se
  # vuelve a preguntar sin ella. Es el caso que MÁS importa cazar —cuanto más
  # viejo, más seguro que no llega a 3.10—, así que no puede quedar en un
  # "no pude leer la versión" que lo deja pasar.
  [[ -n "$sops_v" ]] || sops_v="$(sops --version 2>/dev/null | head -1 || true)"
  sops_mayor=""; sops_menor=""
  if [[ "$sops_v" =~ ([0-9]+)\.([0-9]+) ]]; then
    sops_mayor="${BASH_REMATCH[1]}"
    sops_menor="${BASH_REMATCH[2]}"
  fi
  if [[ -z "$sops_mayor" ]]; then
    # Si la versión no se puede leer, no se opina — igual que hace el CLI. Peor
    # sería plantar acá a alguien cuyo sops sí sirve y sólo imprime distinto.
    aviso "sops — está ($(command -v sops)) pero no pude leerle la versión. Necesita >= ${SOPS_MAYOR_MINIMO}.${SOPS_MENOR_MINIMO}."
  elif [[ "$sops_mayor" -gt "$SOPS_MAYOR_MINIMO" ]] ||
       { [[ "$sops_mayor" -eq "$SOPS_MAYOR_MINIMO" ]] && [[ "$sops_menor" -ge "$SOPS_MENOR_MINIMO" ]]; }; then
    ok "sops — ${sops_v}"
  elif es_nuestro sops; then
    aviso "sops — ${sops_v}, y hace falta >= ${SOPS_MAYOR_MINIMO}.${SOPS_MENOR_MINIMO}"
    ACTUALIZAR+=("sops")
  else
    # Mismo criterio que con node: si no salió de acá, no es este script el
    # que lo tiene que tocar. El binario suelto de los releases es una forma
    # habitual de tener sops, y pisarlo dejaría dos.
    morir "sops ${sops_v} es menor que ${SOPS_MAYOR_MINIMO}.${SOPS_MENOR_MINIMO}, y no salió de ${DE_DONDE} ($(command -v sops)). Con uno más viejo, 'sl auth init' corta: es desde ${SOPS_MAYOR_MINIMO}.${SOPS_MENOR_MINIMO} que sops sabe descifrar con tu clave SSH. Actualizalo por donde lo instalaste (o bajá el binario de github.com/getsops/sops/releases) y volvé a correr este script."
  fi
else
  aviso "sops — no está"
  FALTAN+=("sops")
fi

# node necesita, además de existir, ser >= 24. Y si no salió de acá (nvm, fnm,
# volta, asdf, apt), no es este script el que lo tiene que tocar.
if command -v node >/dev/null 2>&1; then
  node_v="$(node -v 2>/dev/null | tr -d 'v')"
  node_mayor="${node_v%%.*}"
  if [[ "${node_mayor:-0}" -ge "$NODE_MAYOR_MINIMO" ]]; then
    ok "node — v${node_v}"
  elif es_nuestro node; then
    aviso "node — v${node_v}, y hace falta >= ${NODE_MAYOR_MINIMO}"
    ACTUALIZAR+=("node")
  else
    morir "node v${node_v} es menor que ${NODE_MAYOR_MINIMO}, y no salió de ${DE_DONDE} ($(command -v node)). Actualizalo con el manejador que lo instaló (nvm/fnm/volta/asdf/apt) y volvé a correr este script."
  fi
else
  aviso "node — no está"
  FALTAN+=("node")
fi

# corepack: node lo traía adentro hasta la 24; el de brew (26) ya no, y sin él
# no hay yarn. En Linux viene con el node que pinea este script.
if [[ "$SO" == "Darwin" ]] && ! command -v corepack >/dev/null 2>&1 && ! command -v yarn >/dev/null 2>&1; then
  aviso "corepack — no está"
  FALTAN+=("corepack")
fi

# psql: `sl setup` crea la base de cada repo con él, y sin él corta con "could
# not find `psql` on the PATH". No lo instalamos: en Linux sale del gestor de
# paquetes de la distro, que pide sudo. Se avisa acá y se repite al final, con
# el comando para tu sistema, igual que se hace con lo que no podemos instalar.
comando_psql() {
  local distro=""
  if [[ "$SO" == "Darwin" ]]; then
    # Trae psql, y también el servidor y el Redis que `sl setup` arranca. Con
    # `libpq` sola faltarían esos dos, y su `brew link` choca con postgresql@16.
    printf 'brew install postgresql@16 redis'
    return
  fi
  if [[ -r /etc/os-release ]]; then
    # shellcheck disable=SC1091  # el archivo es de la máquina, no de este repo
    distro="$(. /etc/os-release && printf ' %s %s ' "${ID:-}" "${ID_LIKE:-}")"
  fi
  case "$distro" in
    *" debian "*|*" ubuntu "*)              printf 'sudo apt install postgresql-client' ;;
    *" fedora "*|*" rhel "*|*" centos "*)   printf 'sudo dnf install postgresql' ;;
    *" arch "*)                             printf 'sudo pacman -S postgresql' ;;
    *" suse "*|*" opensuse "*)              printf 'sudo zypper install postgresql' ;;
    *" alpine "*)                           printf 'sudo apk add postgresql-client' ;;
    *) printf 'sudo apt install postgresql-client   (o el paquete del cliente de PostgreSQL de tu distro)' ;;
  esac
}
PSQL_FALTA=false
if command -v psql >/dev/null 2>&1; then
  ok "psql — $(command -v psql)"
else
  PSQL_FALTA=true
  aviso "psql — no está. Lo necesita 'sl setup' para crear la base; este script no lo instala:"
  aviso "  $(comando_psql)"
fi

# ── Linux: bajar, verificar, instalar ────────────────────────────────────────

# El sha256 pineado de una herramienta para esta arquitectura (GH, SOPS, …).
sha_pineado() { local var="${1}_SHA256_${ARCH}"; printf '%s' "${!var}"; }

# Baja $1 a $3 y lo compara contra $2. Si no coincide, corta ANTES de instalar.
bajar_verificado() {
  local url="$1" esperado="$2" destino="$3" real
  curl -fsSL --proto '=https' --tlsv1.2 -o "$destino" "$url" ||
    morir "No pude bajar ${url}. Esta herramienta no la instalé."
  real="$(sha256sum "$destino" | cut -d' ' -f1)"
  [[ "$real" == "$esperado" ]] ||
    morir "El sha256 de ${url} no coincide con el pineado en este script (esperaba ${esperado}, bajé ${real}). Esta herramienta no la instalé."
}

describir_linux() {
  case "$1" in
    gh)   printf 'gh %s → %s/gh' "$GH_VERSION" "$LINUX_BIN_DIR" ;;
    sops) printf 'sops %s → %s/sops' "$SOPS_VERSION" "$LINUX_BIN_DIR" ;;
    age)  printf 'age %s → %s/age y age-keygen' "$AGE_VERSION" "$LINUX_BIN_DIR" ;;
    node) printf 'node %s → %s/node-v%s (node, npm, npx y corepack enlazados en %s)' \
            "$NODE_VERSION" "$LINUX_TOOLS_DIR" "$NODE_VERSION" "$LINUX_BIN_DIR" ;;
  esac
}

instalar_linux() {
  local h="$1" tmp node_arch b
  tmp="$(mktemp -d)"
  mkdir -p "$LINUX_BIN_DIR"
  case "$h" in
    gh)
      bajar_verificado "https://github.com/cli/cli/releases/download/v${GH_VERSION}/gh_${GH_VERSION}_linux_${ARCH}.tar.gz" \
        "$(sha_pineado GH)" "$tmp/gh.tar.gz"
      tar -xzf "$tmp/gh.tar.gz" -C "$tmp"
      install -m 0755 "$tmp/gh_${GH_VERSION}_linux_${ARCH}/bin/gh" "$LINUX_BIN_DIR/gh"
      ;;
    sops)
      bajar_verificado "https://github.com/getsops/sops/releases/download/v${SOPS_VERSION}/sops-v${SOPS_VERSION}.linux.${ARCH}" \
        "$(sha_pineado SOPS)" "$tmp/sops"
      install -m 0755 "$tmp/sops" "$LINUX_BIN_DIR/sops"
      ;;
    age)
      bajar_verificado "https://github.com/FiloSottile/age/releases/download/v${AGE_VERSION}/age-v${AGE_VERSION}-linux-${ARCH}.tar.gz" \
        "$(sha_pineado AGE)" "$tmp/age.tar.gz"
      tar -xzf "$tmp/age.tar.gz" -C "$tmp"
      install -m 0755 "$tmp/age/age" "$LINUX_BIN_DIR/age"
      install -m 0755 "$tmp/age/age-keygen" "$LINUX_BIN_DIR/age-keygen"
      ;;
    node)
      node_arch="$([[ "$ARCH" == "amd64" ]] && echo x64 || echo arm64)"
      bajar_verificado "https://nodejs.org/dist/v${NODE_VERSION}/node-v${NODE_VERSION}-linux-${node_arch}.tar.xz" \
        "$(sha_pineado NODE)" "$tmp/node.tar.xz"
      mkdir -p "$LINUX_TOOLS_DIR"
      tar -xJf "$tmp/node.tar.xz" -C "$tmp"
      # Sólo se reemplaza el directorio de ESTA versión, que es nuestro.
      rm -rf "${LINUX_TOOLS_DIR:?}/node-v${NODE_VERSION}"
      mv "$tmp/node-v${NODE_VERSION}-linux-${node_arch}" "$LINUX_TOOLS_DIR/node-v${NODE_VERSION}"
      for b in node npm npx corepack; do
        ln -sfn "$LINUX_TOOLS_DIR/node-v${NODE_VERSION}/bin/$b" "$LINUX_BIN_DIR/$b"
      done
      ;;
  esac
  rm -rf "$tmp"
  ok "$h — $(describir_linux "$h")"
}

if [[ ${#FALTAN[@]} -gt 0 || ${#ACTUALIZAR[@]} -gt 0 ]]; then
  info ""
  if [[ "$SO" == "Darwin" ]]; then
    [[ ${#FALTAN[@]} -eq 0 ]]     || info "Voy a correr:  brew install ${FALTAN[*]}"
    [[ ${#ACTUALIZAR[@]} -eq 0 ]] || info "Voy a correr:  brew upgrade ${ACTUALIZAR[*]}"
  else
    for h in "${FALTAN[@]}" "${ACTUALIZAR[@]}"; do
      info "Voy a bajar:  $(describir_linux "$h")"
    done
    info "              (de su release oficial, verificado contra el sha256 de este script)"
  fi
  if confirmar "¿Lo hago?"; then
    if [[ "$SO" == "Darwin" ]]; then
      # `</dev/null`: con `curl … | bash` el stdin es ESTE script. brew (o algo
      # que lanza) lo lee, se come lo que falta y bash termina acá, en 0 y sin
      # decir nada. Medido en una Mac limpia el 2026-12-16.
      [[ ${#FALTAN[@]} -eq 0 ]]     || brew install "${FALTAN[@]}" </dev/null
      [[ ${#ACTUALIZAR[@]} -eq 0 ]] || brew upgrade "${ACTUALIZAR[@]}" </dev/null
    else
      for h in "${FALTAN[@]}" "${ACTUALIZAR[@]}"; do
        instalar_linux "$h"
      done
    fi
  else
    morir "$(
      printf 'Sin esas herramientas no sigo. Cuando las tengas, volvé a correr este script'
      if [[ "$SO" == "Darwin" ]]; then
        printf ':\n\n'
        [[ ${#FALTAN[@]} -eq 0 ]]     || printf '    brew install %s\n' "${FALTAN[*]}"
        [[ ${#ACTUALIZAR[@]} -eq 0 ]] || printf '    brew upgrade %s\n' "${ACTUALIZAR[*]}"
      else
        printf ' (te las vuelve a ofrecer).'
      fi
    )"
  fi
else
  ok "Nada para instalar."
fi

# ── 2. corepack ──────────────────────────────────────────────────────────────

titulo "2/5 · corepack (es lo que da yarn)"

# En Linux, `corepack enable` deja el shim de yarn al lado del node. Si ese node
# es el nuestro (fuera del PATH) o es de apt (no se puede escribir sin sudo), el
# shim va a ~/.local/bin; con nvm/fnm queda donde siempre.
corepack_args=()
if [[ "$SO" == "Linux" ]] && command -v node >/dev/null 2>&1; then
  node_bin_dir="$(dirname "$(readlink -f "$(command -v node)")")"
  if es_nuestro node || [[ ! -w "$node_bin_dir" ]]; then
    mkdir -p "$LINUX_BIN_DIR"
    corepack_args=(--install-directory "$LINUX_BIN_DIR")
  fi
fi

if command -v corepack >/dev/null 2>&1; then
  if corepack enable ${corepack_args[@]+"${corepack_args[@]}"} >/dev/null 2>&1; then
    ok "corepack enable — listo"
    if command -v yarn >/dev/null 2>&1; then
      ok "yarn — $(command -v yarn)"
    fi
  else
    aviso "corepack enable falló. Probá a mano: corepack enable"
    aviso "Sin yarn, 'sl setup' no va a poder instalar dependencias."
  fi
else
  if command -v yarn >/dev/null 2>&1; then
    ok "yarn — $(command -v yarn)"
  else
    aviso "No encontré corepack, y sin él no hay yarn. Instalalo con: npm install -g corepack"
  fi
fi

# ── 3. sesión de gh y los scopes que no vienen solos ─────────────────────────

titulo "3/5 · Sesión de GitHub"

scopes_de_gh() { gh auth status 2>&1 | sed -n "s/.*Token scopes: *//p" | tr -d "'"; }
tiene_scope()  { scopes_de_gh | grep -q "$1"; }

if gh auth status >/dev/null 2>&1; then
  ok "gh — ya hay sesión ($(gh api user --jq .login 2>/dev/null || echo 'usuario desconocido'))"
else
  aviso "gh — no hay sesión."
  hay_terminal || morir "Necesito una terminal para 'gh auth login'. Corré el script desde una, o corré: gh auth login -s read:packages -s admin:public_key"
  info "Voy a correr:  gh auth login -s read:packages -s admin:public_key"
  confirmar "¿Lo hago?" || morir "Sin sesión de gh no puedo bajar el CLI. Corré: gh auth login -s read:packages -s admin:public_key"
  gh auth login -s read:packages -s admin:public_key <"$TTY_IN"
fi

# El token que deja `gh auth login` NO trae read:packages salvo que se lo pidas.
# Sin ese scope, `npm install -g` contra GitHub Packages devuelve 403. Está
# medido, y es el paso que hoy hace perder la tarde.
if tiene_scope 'read:packages'; then
  ok "El token tiene read:packages."
elif [[ -n "${GH_TOKEN:-}${GITHUB_TOKEN:-}" ]]; then
  aviso "Estás autenticado con un token de una variable de entorno (GH_TOKEN/GITHUB_TOKEN):"
  aviso "no lo puedo refrescar. Asegurate de que ese token tenga read:packages."
else
  aviso "Al token le falta el scope read:packages — sin él, instalar el CLI da 403."
  info "Voy a correr:  gh auth refresh -s read:packages"
  if confirmar "¿Lo hago?"; then
    gh auth refresh -s read:packages <"${TTY_IN:-/dev/null}"
    if tiene_scope 'read:packages'; then
      ok "Listo: el token ya tiene read:packages."
    else
      aviso "Sigo sin ver read:packages en los scopes. Si el paso siguiente da 403, es por acá."
    fi
  else
    aviso "Seguimos sin el scope. Si el paso 4 da 403, corré: gh auth refresh -s read:packages"
  fi
fi

# Y el segundo que tampoco viene solo, por exactamente el mismo motivo por el
# que existe el bloque de arriba. En el paso 5, `sl auth init` sube tu clave
# pública a tu cuenta con `gh ssh-key add`, y eso pide `admin:public_key`, que
# `gh auth login` tampoco da por defecto. Ojo con pensar que es un caso raro:
# en una Mac nueva la clave se acaba de generar, así que NO está en tu cuenta
# todavía y la subida se intenta SIEMPRE. Mirar qué claves tenés cargadas no
# pide nada —`sl` las lee por el endpoint público—; subir una, sí.
if tiene_scope 'admin:public_key'; then
  ok "El token tiene admin:public_key."
elif [[ -n "${GH_TOKEN:-}${GITHUB_TOKEN:-}" ]]; then
  aviso "Estás autenticado con un token de una variable de entorno (GH_TOKEN/GITHUB_TOKEN):"
  aviso "no lo puedo refrescar. Asegurate de que ese token tenga admin:public_key."
else
  aviso "Al token le falta el scope admin:public_key — sin él, no se puede subir tu clave SSH a GitHub."
  info "Voy a correr:  gh auth refresh -s admin:public_key"
  if confirmar "¿Lo hago?"; then
    gh auth refresh -s admin:public_key <"${TTY_IN:-/dev/null}"
    if tiene_scope 'admin:public_key'; then
      ok "Listo: el token ya tiene admin:public_key."
    else
      aviso "Sigo sin ver admin:public_key en los scopes. Si el paso 5 no puede subir tu clave, es por acá."
    fi
  else
    aviso "Seguimos sin el scope. Si el paso 5 falla al subir la clave, corré: gh auth refresh -s admin:public_key"
    aviso "(o subila a mano en https://github.com/settings/keys, que es la otra salida que te va a ofrecer)."
  fi
fi

# ── 4. el CLI, pineado ───────────────────────────────────────────────────────

titulo "4/5 · CLI ${CLI_PAQUETE}@${CLI_VERSION}"

# Desde la 2.x, `sl` sin terminal contesta con su sobre JSON
# ({"command":"version",…,"data":{"version":"2.30.1"}}), y acá la salida va a
# un pipe: hay que sacar la versión de adentro, o nunca coincide con el pin y el
# CLI se reinstala en cada corrida. Una 1.x contesta la versión pelada.
version_de_sl() {
  local salida
  salida="$(sl --version 2>/dev/null || true)"
  if [[ "$salida" =~ \"version\":\"([^\"]+)\" ]]; then
    printf '%s' "${BASH_REMATCH[1]}"
  else
    printf '%s' "$salida" | tr -d '[:space:]'
  fi
}

version_instalada=""
command -v sl >/dev/null 2>&1 && version_instalada="$(version_de_sl)"

instalar_cli() {
  # El token se resuelve acá, se le pasa SÓLO al npm que lanzamos, y muere con
  # esta función: no se escribe en ningún archivo, no se exporta a la sesión y
  # no se imprime. `env` es la única forma de pasarle a npm claves de config que
  # no son identificadores válidos de shell (`@scope:registry`, `//host/:_authToken`).
  local token
  token="$(gh auth token 2>/dev/null || true)"
  [[ -n "$token" ]] || morir "gh no me devolvió un token. Corré: gh auth login -s read:packages"

  # En Linux, un node de apt tiene el prefijo global en /usr, que sin sudo no se
  # puede escribir: ahí el CLI va a ~/.local (bin en ~/.local/bin).
  local prefijo=()
  if [[ "$SO" == "Linux" ]] && [[ ! -w "$(npm prefix -g 2>/dev/null || echo /usr)" ]]; then
    prefijo=(--prefix "$HOME/.local")
  fi

  env \
    "npm_config_${CLI_PAQUETE%%/*}:registry=${CLI_REGISTRY}" \
    "npm_config_//npm.pkg.github.com/:_authToken=${token}" \
    "NODE_AUTH_TOKEN=${token}" \
    npm install --global --no-fund --no-audit ${prefijo[@]+"${prefijo[@]}"} "${CLI_PAQUETE}@${CLI_VERSION}"

  # Con el node nuestro, npm deja `sl` en el bin de ese node, que no está en el
  # PATH: se enlaza en ~/.local/bin, como node y npm.
  if [[ "$SO" == "Linux" ]] && es_nuestro node && [[ -x "$(npm prefix -g)/bin/sl" ]]; then
    ln -sfn "$(npm prefix -g)/bin/sl" "$LINUX_BIN_DIR/sl"
  fi
}

if [[ "$version_instalada" == "$CLI_VERSION" ]]; then
  ok "sl ${CLI_VERSION} ya está instalado ($(command -v sl)). No reinstalo nada."
else
  if [[ -z "$version_instalada" ]]; then
    aviso "sl — no está"
  else
    aviso "sl — tenés ${version_instalada}, y este bootstrap pinea ${CLI_VERSION}"
  fi
  info "Voy a correr:  npm install -g ${CLI_PAQUETE}@${CLI_VERSION}"
  info "               (con el token de 'gh auth token', que no queda escrito en ningún lado)"
  if confirmar "¿Lo hago?"; then
    instalar_cli
    command -v sl >/dev/null 2>&1 ||
      morir "$(
        printf 'npm lo instaló pero "sl" no está en tu PATH.\n'
        printf '  Está en: %s/bin\n' "$(npm prefix -g 2>/dev/null || echo '<npm prefix -g>')"
        printf '  Agregá ese directorio a tu PATH vos (este script no toca profiles) y volvé a correrlo.'
      )"
    ok "sl $(version_de_sl) — $(command -v sl)"
  else
    morir "Sin el CLI no hay flota. Cuando quieras: npm install -g ${CLI_PAQUETE}@${CLI_VERSION}"
  fi
fi

# ── 5. tu identidad: operador o developer ────────────────────────────────────
#
# Son dos altas distintas, y ofrecerle la equivocada a alguien es un error caro:
# `sl auth init` es el alta de OPERADOR (sops, bastión, registro); un developer
# necesita una dev key contra QA (`sl auth key`), que se firma con una clave SSH
# suya cargada en GitHub. Lo decide el team: `operators` → operador; cualquier
# otro → developer. `gh api user/teams` usa el scope `read:org`, que `gh auth
# login` da por defecto; si igual no se puede leer, se pregunta.

titulo "5/5 · Tu identidad en la flota"

LOGIN="$(gh api user --jq .login 2>/dev/null || true)"
ROL=""
TEAMS=""
if TEAMS="$(gh api --paginate user/teams \
      --jq '.[] | select(.organization.login == "skylabs-digital") | .slug' 2>/dev/null)"; then
  if grep -qx operators <<<"$TEAMS"; then
    ROL="operador"
  else
    ROL="developer"
  fi
  ok "${LOGIN:-tu cuenta} — $([[ "$ROL" == "operador" ]] && echo "operador (team operators)" || echo "developer (no estás en el team operators)")"
else
  aviso "No pude leer tus teams en GitHub (gh api user/teams)."
  if confirmar "¿Sos operador (team skylabs-digital/operators)?"; then
    ROL="operador"
  else
    ROL="developer"
  fi
fi

if [[ "$ROL" == "operador" ]]; then
  if [[ -f "$CONFIG_DIR/config.env" ]]; then
    ok "Ya tenés $CONFIG_DIR/config.env: esta máquina ya pasó por el alta."
    info "Quién sos, con qué clave y si el registro ya te lista, lo dice:  sl doctor"
    if confirmar "¿Corro 'sl auth init' igual?"; then
      sl auth init <"$TTY_IN"
    fi
  else
    info "'sl auth init' te da de alta como operador. Tu identidad es tu cuenta de"
    info "GitHub y tu clave es una SSH tuya: por defecto ~/.ssh/id_ed25519, y si tenés"
    info "varias te pregunta con cuál. La sube a tu cuenta si no estaba, le pide a infra"
    info "que corra su reconciliador, y espera a que te sume al registro y a que CI"
    info "re-cifre los secretos con tu clave."
    info "La aprobación es estar en el team skylabs-digital/operators: si todavía no"
    info "estás, te dice a quién pedírselo y sale sin tocar nada. No hay PR que mergear."
    info "Hasta que el registro te liste y CI re-cifre, tu clave no descifra NADA."
    if hay_terminal && confirmar "¿Lo corro ahora?"; then
      sl auth init <"$TTY_IN"
    else
      aviso "Saltado. Cuando quieras, corré:  sl auth init"
    fi
  fi
else
  info "Tu credencial es una dev key contra QA: la da 'sl auth key', firmando con una"
  info "clave SSH tuya que tiene que estar cargada en tu cuenta de GitHub. ('sl auth init'"
  info "es el alta de operador: no la necesitás.)"
  if [[ -n "$TEAMS" ]] && ! grep -qx developers <<<"$TEAMS"; then
    aviso "No estás en el team skylabs-digital/developers, y estar ahí ES la aprobación de"
    aviso "la dev key: pedile a un admin de la org que te sume antes de 'sl auth key'."
  fi

  # ¿Alguna de tus claves públicas está en github.com/<login>.keys? Es el mismo
  # endpoint público del que el hub las baja para verificar la firma, así que no
  # pide ningún scope. Se compara el material de la clave, no el comentario.
  publicadas=""
  if [[ -n "$LOGIN" ]]; then
    publicadas="$(curl -fsSL --proto '=https' --tlsv1.2 "https://github.com/${LOGIN}.keys" 2>/dev/null || true)"
  fi
  clave_ok=""
  clave_local=""
  for pub in "$HOME"/.ssh/*.pub; do
    [[ -f "$pub" ]] || continue
    material="$(awk '{print $2; exit}' "$pub" 2>/dev/null || true)"
    [[ -n "$material" ]] || continue
    if [[ -n "$publicadas" ]] && grep -qF -- "$material" <<<"$publicadas"; then
      clave_ok="$pub"
      break
    fi
    # Si hay que subir una, la de siempre primero.
    if [[ -z "$clave_local" || "$pub" == */id_ed25519.pub ]]; then
      clave_local="$pub"
    fi
  done

  titulo_clave="skylabs $(uname -n 2>/dev/null || echo laptop)"
  if [[ -n "$clave_ok" ]]; then
    ok "Tu clave ${clave_ok} está en github.com/${LOGIN}.keys."
  elif [[ -z "$LOGIN" ]]; then
    aviso "No sé tu login de GitHub, así que no pude ver si tu clave SSH está en tu cuenta."
  elif [[ -n "$clave_local" ]]; then
    aviso "Ninguna de tus claves de ~/.ssh está en github.com/${LOGIN}.keys."
    info "Voy a correr:  gh ssh-key add ${clave_local} --title \"${titulo_clave}\""
    if confirmar "¿Lo hago?" && gh ssh-key add "$clave_local" --title "$titulo_clave" <"${TTY_IN:-/dev/null}"; then
      ok "Subida: ${clave_local}."
      clave_ok="$clave_local"
    else
      aviso "Sin subir. Subila vos con el comando de arriba, o en https://github.com/settings/keys."
    fi
  else
    aviso "No tenés ninguna clave SSH en ~/.ssh. Generá una y subila a tu cuenta:"
    info ""
    info "    ssh-keygen -t ed25519 -f ~/.ssh/id_ed25519"
    info "    gh ssh-key add ~/.ssh/id_ed25519.pub --title \"${titulo_clave}\""
    info ""
    info "y después volvé a correr este script."
  fi

  # `sl registry sync` va antes porque, en una máquina sin `infra` al lado,
  # `sl auth key` no encuentra el registro de la plataforma y corta.
  info "La dev key vive 12 horas (--ttl 12h): cuando venza, el mismo comando te da otra."
  if [[ -n "$clave_ok" ]]; then
    info "Voy a correr:  sl registry sync && sl auth key --ttl 12h"
    if hay_terminal && confirmar "¿Lo corro ahora?"; then
      if sl registry sync <"$TTY_IN" && sl auth key --ttl 12h <"$TTY_IN"; then
        ok "Dev key lista."
      else
        aviso "No salió. Lo que dijo arriba es el porqué; cuando lo arregles, corré:"
        aviso "  sl registry sync && sl auth key --ttl 12h"
      fi
    else
      aviso "Saltado. Cuando quieras, corré:  sl registry sync && sl auth key --ttl 12h"
    fi
  else
    aviso "Con la clave en tu cuenta, corré:  sl registry sync && sl auth key --ttl 12h"
  fi
fi

# ── cierre ───────────────────────────────────────────────────────────────────

titulo "Listo."
if [[ "$ROL" == "operador" ]]; then
  info "Una vez que el registro te liste y CI haya re-cifrado —'sl doctor' te lo dice—,"
  info "cada repo se alista con un comando:"
else
  info "Con tu dev key —'sl auth key ls' te la muestra—, cada repo se alista con un comando:"
fi
info ""
info "    git clone git@github.com:skylabs-digital/<repo>.git"
info "    cd <repo> && sl setup"
info ""
info "Y si algo no cierra:  sl doctor"
if [[ "$PSQL_FALTA" == "true" ]]; then
  info ""
  aviso "Falta psql, y sin él 'sl setup' no puede crear la base. Instalalo vos:"
  info ""
  info "    $(comando_psql)"
fi
if [[ "$LINUX_BIN_EN_PATH" == "false" ]]; then
  info ""
  aviso "${LINUX_BIN_DIR} no está en tu PATH, y ahí quedó lo que instalé. Agregá"
  aviso "esta línea a tu ~/.bashrc o ~/.zshrc (este script no toca profiles):"
  info ""
  info "    export PATH=\"\$HOME/.local/bin:\$PATH\""
fi
printf '\n'
