# Mac for Mom

Установить полезные приложения на новый мамин MacBook одним запуском.
Основной набор — 9 приложений; в каталоге — 23, с выбором отдельных программ.

## Запуск на новом Mac

Открой **Terminal / Терминал**, вставь:

```bash
curl -fsSL https://raw.githubusercontent.com/calmmage/mac-for-mom/main/bootstrap.sh -o "$HOME/Downloads/mac-for-mom.sh" && /bin/bash "$HOME/Downloads/mac-for-mom.sh" --open
```

Git заранее не нужен. Скрипт скачает репозиторий, установит Homebrew, если его ещё
нет, и затем приложения. Если Homebrew понадобится инструментарий Apple, его
установит официальный установщик Homebrew. Для установки Homebrew нужен аккаунт
администратора и пароль Mac; при вводе пароля символы в Terminal не отображаются.
Интернет нужен на протяжении установки.

Основной сценарий — Apple Silicon и macOS 15 или новее. На Intel доступность
конкретных версий приложений определяется Homebrew; отдельные приложения могут
не установиться. Terminal на Apple Silicon нужно запускать без Rosetta.

`--open` в конце откроет Shottr, Rectangle, Raycast и Itsycal, чтобы выдать
разрешения и включить автозапуск. [Что настроить после установки](AFTER_INSTALL.md).

## Основной набор

| Приложение | Для чего |
|---|---|
| Shottr | Скриншоты, пометки, размытие и распознавание текста |
| Rectangle | Раскладывать окна мышью и горячими клавишами |
| Raycast | Запуск приложений, поиск, калькулятор, история буфера обмена |
| Itsycal | Календарь в строке меню |
| IINA | Видеоплеер |
| Google Chrome | Браузер и расширения |
| Telegram | Переписка и звонки |
| WhatsApp | Переписка и звонки |
| Zoom | Видеозвонки |

Набор выбран из приложений, которыми пользуется автор. В каталог вошли бытовые
утилиты; инструменты разработки, игры и серверные службы оставлены за пределами.

## Выбор приложений

При наличии Git:

```bash
git clone https://github.com/calmmage/mac-for-mom.git
cd mac-for-mom
bash install.sh --dry-run                 # посмотреть основной набор
bash install.sh                           # установить его
bash install.sh --profile minimal         # только первые 5 приложений
bash install.sh --with chatgpt,dropover    # основной набор + эти приложения
bash install.sh --skip whatsapp,zoom      # основной набор без этих приложений
bash install.sh --only shottr,rectangle,raycast
bash install.sh --profile full --dry-run  # посмотреть все 23
bash install.sh --list                    # каталог с подсказками
```

На Mac без Git те же параметры передаются скачанному скрипту:

```bash
/bin/bash "$HOME/Downloads/mac-for-mom.sh" --with chatgpt,handy --skip zoom
```

`minimal` — 5 утилит; `mom` — основной набор, по умолчанию; `full` — весь каталог.
`--only` заменяет профиль, `--with` добавляет, `--skip` исключает в последнюю очередь.
Списки разделяются запятыми без пробелов. `--with` и `--skip` можно повторять.
`install.sh --dry-run` и `--list` работают без Homebrew, ничего не записывают и не
меняют систему. `bootstrap.sh` даже для предварительного просмотра скачивает
архив во временную папку, затем удаляет её.

## Дополнительно из каталога

| Идентификатор для `--with` | Приложение | Когда нужно |
|---|---|---|
| `grandperspective` | GrandPerspective | Найти большие файлы |
| `chatgpt` | ChatGPT | Помощник для повседневных вопросов |
| `claude` | Claude | Помощник для текстов |
| `obsidian` | Obsidian | Локальные заметки |
| `notion` | Notion | Документы и списки |
| `google-drive` | Google Drive | Файлы в Google Drive |
| `handy` | Handy | Голосовой ввод; модель скачивается при настройке |
| `hazeover` | HazeOver | Приглушать фон; пробная версия / лицензия |
| `ice` | Ice | Скрывать лишние значки в строке меню |
| `betterdisplay` | BetterDisplay | Внешний монитор; часть функций платная |
| `paste` | Paste | Буфер обмена с подпиской; в Raycast есть своя история |
| `amneziavpn` | AmneziaVPN | VPN с отдельно подготовленной конфигурацией |
| `dropover` | Dropover | Полочка для перетаскивания файлов; App Store, Pro отдельно |
| `amphetamine` | Amphetamine | Временно не давать Mac засыпать; App Store |

Dropover и Amphetamine устанавливаются через `mas get`. Нужен вход в App Store
под **маминым Apple Account**; macOS может попросить подтвердить загрузку. Homebrew
установит `mas` только при выборе этих приложений. Если установка через App Store
не получится, скрипт покажет прямую ссылку и продолжит остальные программы.

## Повторный запуск и ошибки

Если приложение уже есть в `/Applications` или `~/Applications`, скрипт его
пропускает. Он не перезаписывает настройки и не обновляет уже установленные
приложения. Это позволяет повторять запуск после обрыва интернета или отказа
отдельного установщика.

Ошибка одной программы не останавливает остальные. В конце будет счётчик ошибок,
команда для повторной установки и путь к логу в `~/Library/Logs/mac-for-mom/`.
Код завершения: `0` — все выбранные приложения установлены или уже были; `1` —
есть ошибка. Отмена с клавиатуры прерывает установку.

Приложения скачиваются из источников, указанных в официальных рецептах Homebrew,
или из App Store; версии и контрольные суммы обслуживает Homebrew. При первом
добавлении Homebrew скрипт записывает его `shellenv` в `~/.zprofile`.
Аккаунты, лицензии, VPN-конфигурации и личные настройки автор не передаёт.
Покупки, вход в аккаунты и разрешения macOS остаются ручными шагами.

Редактировать набор: [apps.tsv](apps.tsv), строки разделены `|`. Поля:
`id|source|package|bundle|group|name|purpose|setup`.

Проверка без реальной установки:

```bash
bash -n install.sh bootstrap.sh
python3 -m unittest discover -s tests -v
```

Источники: [установка Homebrew](https://docs.brew.sh/Installation),
[Shottr](https://formulae.brew.sh/cask/shottr),
[Rectangle](https://formulae.brew.sh/cask/rectangle),
[Raycast](https://formulae.brew.sh/cask/raycast),
[mas](https://github.com/mas-cli/mas).
