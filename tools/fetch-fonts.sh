#!/usr/bin/env bash
#
# Переносит шрифты Unbounded и Manrope с Google Fonts в репозиторий.
#
# Зачем: пока шрифты живут на CDN, браузеру нужно установить соединение
# с двумя чужими доменами (fonts.googleapis.com и fonts.gstatic.com),
# получить CSS и только потом — сами файлы. Это заметная задержка,
# особенно на мобильном интернете. Локальные файлы отдаются с того же
# хоста, что и страница, вместе с остальной статикой.
#
# Запускать один раз из корня репозитория:
#     bash tools/fetch-fonts.sh
#
# Скрипт скачает шрифты в fonts/, соберёт fonts/fonts.css
# и заменит ссылки на Google в index.html на локальные.

set -euo pipefail

cd "$(dirname "$0")/.."

FONTS_URL="https://fonts.googleapis.com/css2?family=Unbounded:wght@700;800;900&family=Manrope:wght@400;600;700;800&display=swap"

# Современный User-Agent обязателен: старым Google отдаёт тяжёлый TTF
# без разбивки на языковые поднаборы, новым — компактный woff2.
UA="Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0 Safari/537.36"

mkdir -p fonts

echo "1/4 Забираю описание шрифтов…"
css=$(curl -sS --fail -A "$UA" "$FONTS_URL")

# Оставляем латиницу и кириллицу. Вьетнамский, греческий и прочие
# поднаборы этому сайту не нужны — это лишние файлы на ровном месте.
echo "2/4 Скачиваю файлы (латиница и кириллица)…"
printf '%s\n' "$css" \
  | awk '/^\/\* /{sub(/^\/\* /,"");sub(/ \*\/$/,"");subset=$0} /src: url\(/{print subset" "$0}' \
  | grep -E '^(latin|latin-ext|cyrillic|cyrillic-ext) ' \
  > /tmp/mospuf-fonts.list

count=0
: > fonts/fonts.css
{
  echo "/* Unbounded и Manrope, скачаны с Google Fonts скриптом tools/fetch-fonts.sh."
  echo "   Лицензия SIL Open Font License 1.1. Не редактируйте вручную. */"
} >> fonts/fonts.css

current_family=""; current_weight=""
while IFS= read -r line; do
  url=$(printf '%s' "$line" | grep -oE 'https://[^)]+\.woff2')
  [ -z "$url" ] && continue
  file="fonts/$(basename "$url")"
  [ -f "$file" ] || curl -sS --fail -A "$UA" -o "$file" "$url"
  count=$((count+1))
done < /tmp/mospuf-fonts.list

# Переписываем CSS: абсолютные ссылки на gstatic меняем на имена локальных файлов.
printf '%s\n' "$css" \
  | grep -vE '^\/\* (vietnamese|greek|greek-ext|hebrew|arabic|thai|devanagari)' \
  | sed -E 's#https://fonts\.gstatic\.com/[^)]*/([^/)]+\.woff2)#\1#g' \
  >> fonts/fonts.css

echo "3/4 Скачано файлов: $count. Собран fonts/fonts.css"

echo "4/4 Переключаю index.html на локальные шрифты…"
python3 - <<'PY'
import re, pathlib
p = pathlib.Path('index.html')
h = p.read_text(encoding='utf-8')

block = re.compile(
    r'<!-- Шрифты\..*?</noscript>',
    re.S)
local = ('<!-- Шрифты лежат в репозитории (fonts/). Обновить: bash tools/fetch-fonts.sh -->\n'
         '<link rel="stylesheet" href="fonts/fonts.css">')

h, n = block.subn(local, h)
if n == 0 and 'fonts/fonts.css' not in h:
    raise SystemExit('Не нашёл блок со шрифтами в index.html — замените ссылку вручную.')
p.write_text(h, encoding='utf-8')
print('index.html обновлён' if n else 'index.html уже использует локальные шрифты')
PY

echo
echo "Готово. Проверьте страницу и закоммитьте папку fonts/."
