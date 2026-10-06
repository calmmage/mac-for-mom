#!/bin/bash
# Compatible with the Bash 3.2 shipped with macOS.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CATALOG="$SCRIPT_DIR/apps.tsv"
PROFILE=mom
WITH_IDS=""
SKIP_IDS=""
ONLY_IDS=""
DRY_RUN=0
LIST_ONLY=0
OPEN_APPS=0
BREW=""
MAS=""
LOG=""
INSTALLER_TMP=""
SELECTED=()
INSTALLED=()
EXISTING=()
FAILED=()

usage() {
  cat <<'EOF'
Mac for Mom — установка приложений для нового MacBook

  bash install.sh                              основной набор, 9 приложений
  bash install.sh --profile minimal            5 базовых утилит
  bash install.sh --with chatgpt,dropover       добавить приложения
  bash install.sh --skip whatsapp,zoom         исключить приложения
  bash install.sh --only shottr,rectangle      установить только указанные
  bash install.sh --profile full --dry-run     посмотреть полный набор
  bash install.sh --list                       весь каталог и идентификаторы
  bash install.sh --open                       после установки открыть базовые утилиты

Профили: minimal, mom (по умолчанию), full (весь каталог).
--dry-run: только план; без установки, обновлений, sudo и записи файлов.
--only заменяет профиль. --with добавляет; --skip имеет последний приоритет.
Входы в аккаунты, покупки и разрешения macOS выполняются вручную.
EOF
}

die() { printf 'Ошибка: %s\n' "$*" >&2; exit 1; }

note() {
  printf '%s\n' "$*"
  if [[ -n "$LOG" ]]; then printf '%s\n' "$*" >> "$LOG"; fi
}

contains_id() { [[ ",$1," == *",$2,"* ]]; }

validate_ids() {
  local input="$1" value
  local values=()
  [[ -n "$input" ]] || return 0
  [[ "$input" != ,* && "$input" != *, && "$input" != *,,* ]] || die "Пустой идентификатор в списке: $input"
  IFS=',' read -r -a values <<< "$input"
  for value in "${values[@]}"; do
    [[ "$value" =~ ^[a-z0-9-]+$ ]] || die "Неверный идентификатор: $value"
    awk -F '|' -v id="$value" '$1 == id { found=1 } END { exit !found }' "$CATALOG" || die "Неизвестное приложение: $value. Список: --list"
  done
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --profile|--with|--skip|--only)
        [[ $# -ge 2 && -n "$2" && "$2" != --* ]] || die "После $1 нужен аргумент"
        case "$1" in
          --profile) PROFILE="$2" ;;
          --with) WITH_IDS="${WITH_IDS:+$WITH_IDS,}$2" ;;
          --skip) SKIP_IDS="${SKIP_IDS:+$SKIP_IDS,}$2" ;;
          --only) ONLY_IDS="$2" ;;
        esac
        shift 2 ;;
      --dry-run) DRY_RUN=1; shift ;;
      --list) LIST_ONLY=1; shift ;;
      --open) OPEN_APPS=1; shift ;;
      -h|--help) usage; exit 0 ;;
      *) die "Неизвестный параметр: $1. Справка: --help" ;;
    esac
  done
  case "$PROFILE" in minimal|mom|full) ;; *) die "Неизвестный профиль: $PROFILE" ;; esac
  validate_ids "$WITH_IDS"
  validate_ids "$SKIP_IDS"
  validate_ids "$ONLY_IDS"
}

select_apps() {
  local row app_id source package bundle group name purpose setup include
  while IFS= read -r row || [[ -n "$row" ]]; do
    [[ -n "$row" && "$row" != \#* ]] || continue
    IFS='|' read -r app_id source package bundle group name purpose setup <<< "$row"
    include=0
    if [[ -n "$ONLY_IDS" ]]; then
      if contains_id "$ONLY_IDS" "$app_id"; then include=1; fi
    else
      case "$PROFILE:$group" in
        minimal:core|mom:core|mom:everyday|full:*) include=1 ;;
      esac
    fi
    if contains_id "$WITH_IDS" "$app_id"; then include=1; fi
    if contains_id "$SKIP_IDS" "$app_id"; then include=0; fi
    if [[ "$include" == 1 ]]; then SELECTED+=("$row"); fi
  done < "$CATALOG"
}

list_apps() {
  local app_id source package bundle group name purpose setup
  while IFS='|' read -r app_id source package bundle group name purpose setup; do
    [[ -n "$app_id" && "$app_id" != \#* ]] || continue
    printf '%-18s %-17s %s [%s]\n' "$app_id" "$name" "$purpose" "$group"
    printf '  %s\n' "$setup"
  done < "$CATALOG"
}

print_plan() {
  local row app_id source package bundle group name purpose setup
  printf '\nВыбрано приложений: %s\n' "${#SELECTED[@]}"
  for row in "${SELECTED[@]}"; do
    IFS='|' read -r app_id source package bundle group name purpose setup <<< "$row"
    printf '  %-17s %s\n' "$name" "$purpose"
    printf '    %s\n' "$setup"
    if [[ "$DRY_RUN" == 1 ]]; then
      if [[ "$source" == cask ]]; then
        printf '    brew install --cask %s\n' "$package"
      else
        printf '    mas get %s (потребуется вход в App Store)\n' "$package"
      fi
    fi
  done
}

check_platform() {
  [[ "$(uname -s)" == Darwin ]] || die "Установка работает только на macOS; --dry-run доступен на любой системе"
  [[ "$EUID" -ne 0 ]] || die "Запускай скрипт от обычного пользователя, без sudo"
  local version
  version="$(sw_vers -productVersion)"
  [[ "${version%%.*}" -ge 15 ]] || die "Для этого набора нужна macOS 15 или новее. Обнови систему и запусти снова"
  if [[ "$(sysctl -n sysctl.proc_translated 2>/dev/null || true)" == 1 ]]; then
    die "Terminal запущен через Rosetta. Отключи Открывать с помощью Rosetta в свойствах Terminal и запусти снова"
  fi
}

find_brew() {
  BREW="$(command -v brew || true)"
  if [[ -z "$BREW" && -x /opt/homebrew/bin/brew ]]; then BREW=/opt/homebrew/bin/brew; fi
  if [[ -z "$BREW" && -x /usr/local/bin/brew ]]; then BREW=/usr/local/bin/brew; fi
  [[ -n "$BREW" ]]
}

cleanup() {
  if [[ -n "$INSTALLER_TMP" ]]; then rm -f "$INSTALLER_TMP"; fi
}

ensure_homebrew() {
  if ! find_brew; then
    note 'Устанавливаю Homebrew. Понадобится пароль администратора Mac.'
    if ! sudo -v; then die "Не удалось получить права для установки Homebrew"; fi
    INSTALLER_TMP="$(mktemp "${TMPDIR:-/tmp}/mac-for-mom-homebrew.XXXXXX")"
    trap cleanup EXIT
    curl --fail --silent --show-error --location --proto '=https' --tlsv1.2 --retry 2 \
      https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh -o "$INSTALLER_TMP"
    # sudo above allows Homebrew to run without its initial confirmation prompt.
    # The official installer handles any required Command Line Tools itself.
    if ! (unset INTERACTIVE; NONINTERACTIVE=1 /bin/bash "$INSTALLER_TMP") 2>&1 | tee -a "$LOG"; then
      die "Homebrew не установился. Лог: $LOG. Исправь причину и запусти скрипт повторно"
    fi
    find_brew || die "Не найден brew после установки"
    local shell_line
    shell_line="eval \"\$(\"$BREW\" shellenv)\""
    if ! grep -Fq "$shell_line" "$HOME/.zprofile" 2>/dev/null; then
      printf '\n# Homebrew (mac-for-mom)\n%s\n' "$shell_line" >> "$HOME/.zprofile"
    fi
  fi
  eval "$("$BREW" shellenv)"
  # Update the catalogue once, rather than before every individual app.
  if ! "$BREW" update 2>&1 | tee -a "$LOG"; then
    note 'Не удалось обновить каталог Homebrew. Пробую установку с доступным каталогом.'
  fi
  export HOMEBREW_NO_AUTO_UPDATE=1
}

app_exists() {
  [[ -d "/Applications/$1" || -d "$HOME/Applications/$1" ]]
}

ensure_mas() {
  if [[ -n "$MAS" ]]; then return 0; fi
  MAS="$(command -v mas || true)"
  if [[ -z "$MAS" ]]; then
    if ! "$BREW" install mas 2>&1 | tee -a "$LOG"; then return 1; fi
    MAS="$(command -v mas || true)"
  fi
  [[ -n "$MAS" ]]
}

install_app() {
  local source="$1" package="$2"
  if [[ "$source" == cask ]]; then
    "$BREW" install --cask "$package" 2>&1 | tee -a "$LOG"
  else
    ensure_mas || return 1
    note 'App Store: при необходимости подтверди вход или загрузку в системном окне.'
    "$MAS" get "$package" 2>&1 | tee -a "$LOG"
  fi
}

install_selected() {
  local row app_id source package bundle group name purpose setup
  for row in "${SELECTED[@]}"; do
    IFS='|' read -r app_id source package bundle group name purpose setup <<< "$row"
    if app_exists "$bundle"; then
      note "Уже установлено: $name"
      EXISTING+=("$name")
    else
      note "Устанавливаю: $name"
      if install_app "$source" "$package"; then
        INSTALLED+=("$name")
      else
        FAILED+=("$app_id")
        note "Не удалось установить: $name. Продолжаю остальные приложения."
        if [[ "$source" == mas ]]; then
          note "Страница App Store: https://apps.apple.com/app/id$package"
        fi
      fi
    fi
  done
}

open_core_apps() {
  local row app_id source package bundle group name purpose setup path
  for row in "${SELECTED[@]}"; do
    IFS='|' read -r app_id source package bundle group name purpose setup <<< "$row"
    case "$app_id" in shottr|rectangle|raycast|itsycal) ;; *) continue ;; esac
    if app_exists "$bundle"; then
      path="/Applications/$bundle"
      if [[ ! -d "$path" ]]; then path="$HOME/Applications/$bundle"; fi
      open "$path" || note "Открой $name вручную из папки Программы."
    fi
  done
}

main() {
  [[ -r "$CATALOG" ]] || die "Не найден apps.tsv рядом со скриптом. Скачай весь репозиторий или используй bootstrap.sh"
  parse_args "$@"
  if [[ "$LIST_ONLY" == 1 ]]; then list_apps; return 0; fi
  select_apps
  if [[ ${#SELECTED[@]} -eq 0 ]]; then printf 'Не выбрано ни одного приложения.\n'; return 0; fi
  print_plan
  if [[ "$DRY_RUN" == 1 ]]; then printf '\nЭто план. Ничего не установлено и не изменено.\n'; return 0; fi
  check_platform
  trap 'exit 130' INT
  trap 'exit 143' TERM
  mkdir -p "$HOME/Library/Logs/mac-for-mom"
  LOG="$(mktemp "$HOME/Library/Logs/mac-for-mom/install-$(date +%Y%m%d-%H%M%S).XXXXXX")"
  note "Лог: $LOG"
  ensure_homebrew
  install_selected
  note "Установлено: ${#INSTALLED[@]}. Уже было: ${#EXISTING[@]}. Ошибок: ${#FAILED[@]}."
  note 'Дальше: https://github.com/calmmage/mac-for-mom/blob/main/AFTER_INSTALL.md'
  if [[ "$OPEN_APPS" == 1 ]]; then open_core_apps; fi
  if [[ ${#FAILED[@]} -gt 0 ]]; then
    local failed_ids
    failed_ids="$(IFS=,; printf '%s' "${FAILED[*]}")"
    note "Повторить неудачные установки: bash install.sh --only $failed_ids"
    note "Подробности: $LOG"
    return 1
  fi
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then main "$@"; fi
