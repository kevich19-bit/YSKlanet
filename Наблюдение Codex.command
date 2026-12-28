#!/bin/zsh -f
# Optional, interactive export of local Codex metadata. Cancel unless explicitly confirmed.
set -eu
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
umask 077
cd -P -- "${0:A:h}"
[[ -t 0 && -t 1 && -f Tools/codex_status.py && ! -L Tools/codex_status.py ]] || exit 1
printf '%s\n' \
'YSKlanet  /  Codex' \
'Обновление каждые 4 секунды. Для остановки нажмите Control+C.' \
'Локально будут прочитаны названия чатов и проектов, время и состояния.' \
'Будет создан или обновлён файл ../YSK Status/codex.json.' \
'Названия могут быть личными. Если папка синхронизируется с облаком, отмените.' \
'Не запускайте эту команду, если вам нужна только панель или первое знакомство.' \
'' \
'Refreshes every 4 seconds. Press Control+C to stop.' \
'This reads local chat and project names, timestamps and status.' \
'It creates or updates ../YSK Status/codex.json.' \
'Names may be private. Cancel if this folder is synced to the cloud.' \
'Skip this tool for first use or if you only need the menu bar app.' \
'' \
'Введите YES для экспорта. Return без текста отменит действие.' \
'Type YES to export. Press Return without typing to cancel.'
IFS= read -r answer || exit 1
[[ "$answer" == YES ]] || exit 0
exec /usr/bin/python3 -I -B Tools/codex_status.py --watch
