#!/usr/bin/env bash
# telas.sh - alterna a configuração de monitores no Ubuntu 26.04 (GNOME/Wayland)
# Usa o gdctl (pacote mutter-common-bin), que fala com o GNOME Shell.
#
# Uso:
#   telas.sh menu                     abre uma janela para escolher a configuração
#   telas.sh instalar                 copia para ~/.local/bin e cria o ícone "Telas"
#   telas.sh lista                    mostra monitores e conectores detectados
#   telas.sh so 1|2                   só a tela 1 (ou 2) ligada e como principal
#   telas.sh duas [PRINCIPAL]         duas telas; PRINCIPAL = 1 ou 2 (padrão 2, a Samsung)
#
# Zoom fixo por tela: tela 2 (Samsung) 125%, tela 1 (Dell) 100%.
# Exemplos:
#   telas.sh so 2
#   telas.sh duas 1
#
# Variáveis opcionais (ambiente ou edite aqui):
#   TELA1, TELA2   nomes dos conectores (ex.: eDP-1, HDMI-A-1). Se vazios,
#                  usa os dois primeiros monitores listados por "gdctl show".
#   NOME1, NOME2   nomes que aparecem no menu (padrão Dell e Samsung)
#   ESCALA1        zoom da tela 1 (padrão 1 = 100%)
#   ESCALA2        zoom da tela 2 (padrão 1.25 = 125%)
#   ORDEM          ordem das telas da esquerda para a direita (padrão "2 1":
#                  tela 2 à esquerda, tela 1 à direita), topos alinhados
#   PERSISTENTE=1  grava a configuração (-P) em vez de só aplicar

set -euo pipefail

TELA1="${TELA1:-}"
TELA2="${TELA2:-}"
NOME1="${NOME1:-Dell}"
NOME2="${NOME2:-Samsung}"
ESCALA1="${ESCALA1:-1}"
ESCALA2="${ESCALA2:-1.25}"
ORDEM="${ORDEM:-2 1}"
PERSISTENTE="${PERSISTENTE:-0}"

SELF="$(readlink -f "${BASH_SOURCE[0]}")"

die() { echo "erro: $*" >&2; exit 1; }

instalar() {
  local bin="$HOME/.local/bin" apps="$HOME/.local/share/applications"
  mkdir -p "$bin" "$apps"
  [[ "$SELF" == "$(readlink -f "$bin/telas.sh" 2>/dev/null || true)" ]] || install -m 755 "$SELF" "$bin/telas.sh"
  cat > "$apps/telas.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Telas
Comment=Alternar a configuração dos monitores
Exec=$bin/telas.sh menu
Icon=preferences-desktop-display
Terminal=false
Categories=Settings;
EOF
  echo "Instalado em $bin/telas.sh. Procure por 'Telas' no menu de aplicativos."
}

menu() {
  command -v zenity >/dev/null || die "zenity não encontrado. Instale: sudo apt install zenity"
  local escolha saida p1 p2
  p1="$(awk -v z="$ESCALA1" 'BEGIN{printf "%d", z*100}')"
  p2="$(awk -v z="$ESCALA2" 'BEGIN{printf "%d", z*100}')"
  escolha="$(zenity --list --title="Telas" --text="Escolha a configuração:" \
    --column=ID --column="Configuração" --hide-column=1 --print-column=1 \
    --width=440 --height=300 \
    so2 "Só a tela 2 ($NOME2, ${p2}%)" \
    so1 "Só a tela 1 ($NOME1, ${p1}%)" \
    d2  "Duas telas — $NOME2 principal ($NOME2 ${p2}%, $NOME1 ${p1}%)" \
    d1  "Duas telas — $NOME1 principal ($NOME2 ${p2}%, $NOME1 ${p1}%)")" || exit 0

  local cmd=()
  case "$escolha" in
    so1) cmd=(so 1) ;;
    so2) cmd=(so 2) ;;
    d1)  cmd=(duas 1) ;;
    d2)  cmd=(duas 2) ;;
    *) exit 0 ;;
  esac

  if ! saida="$("$SELF" "${cmd[@]}" 2>&1)"; then
    zenity --error --title="Telas" --width=420 --text="Não consegui aplicar:\n\n$saida" || true
    exit 1
  fi
}

# Estes dois não dependem do gdctl nem dos conectores.
case "${1:-}" in
  instalar) instalar; exit 0 ;;
  menu)     menu; exit 0 ;;
esac

command -v gdctl >/dev/null || die "gdctl não encontrado. Instale: sudo apt install mutter-common-bin"

detectar() {
  gdctl show | grep -oE 'Monitor [^ ]+' | awk '{print $2}' | awk '!vistos[$0]++'
}

if [[ -z "$TELA1" || -z "$TELA2" ]]; then
  mapfile -t MON < <(detectar)
  TELA1="${TELA1:-${MON[0]:-}}"
  TELA2="${TELA2:-${MON[1]:-}}"
fi
[[ -n "$TELA1" && -n "$TELA2" ]] || die "não achei 2 monitores. Rode '$0 lista' e defina TELA1/TELA2."

escala() { case "$1" in 1) echo "$ESCALA1" ;; 2) echo "$ESCALA2" ;; esac; }

conector() { case "$1" in 1) echo "$TELA1" ;; 2) echo "$TELA2" ;; *) die "tela deve ser 1 ou 2" ;; esac; }

aplicar() {
  local flags=()
  [[ "$PERSISTENTE" == 1 ]] && flags+=(--persistent)
  echo "+ gdctl set ${flags[*]:-} $*"
  gdctl set "${flags[@]}" "$@"
}

cmd="${1:-}"
case "$cmd" in
  lista)
    gdctl show
    echo
    echo "Detectado -> TELA1=$TELA1  TELA2=$TELA2"
    ;;

  so)
    alvo="$(conector "${2:-}")"
    # Só um logical-monitor na lista = os demais monitores ficam desligados.
    aplicar --logical-monitor --primary --monitor "$alvo" --scale "$(escala "${2:-}")"
    ;;

  duas)
    principal="${2:-2}"
    conector "$principal" >/dev/null
    read -r esq dir <<<"$ORDEM"
    c_esq="$(conector "$esq")"; c_dir="$(conector "$dir")"
    s_esq="$(escala "$esq")"; s_dir="$(escala "$dir")"

    # A tela da esquerda fica em 0,0; a da direita é encaixada ao lado dela.
    args=(--logical-monitor --monitor "$c_esq" --scale "$s_esq" --x 0 --y 0)
    [[ "$principal" == "$esq" ]] && args+=(--primary)
    args+=(--logical-monitor --monitor "$c_dir" --scale "$s_dir" --right-of "$c_esq")
    [[ "$principal" == "$dir" ]] && args+=(--primary)
    aplicar "${args[@]}"
    ;;

  *)
    sed -n '2,/^$/p' "$0" | sed 's/^# \{0,1\}//'
    exit 1
    ;;
esac
