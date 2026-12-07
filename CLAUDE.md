# CLAUDE.md

Инструкции для Claude Code и других агентов в этом репозитории. `AGENTS.md` — краткая копия
красных линий.

## Что это

`jethome-iot/buildroot` — Buildroot с коммитами JetHome для устройств JetHub. Не GitHub-форк:
upstream — `https://gitlab.com/buildroot.org/buildroot.git` (зеркало
`https://github.com/buildroot/buildroot`). Схема веток, перенос коммитов и регулярная проверка
upstream — план `docs/plans/0001-fork-maintenance.md`.

## Ветки и теги

- `jethome` — ветка по умолчанию, без общей истории с Buildroot: инструменты (`scripts/`,
  `.github/workflows/`), `docs/`, эти правила. Workflow по расписанию GitHub берёт только отсюда.
- `<тег>-jethome` (`2026.02.3-jethome`) — upstream-тег и коммиты JetHome линейно поверх; серия
  JetHome — `<тег>..<тег>-jethome`. Новый upstream-тег — новая ветка, существующая ветка на
  другой тег не переносится.
- Серия JetHome ведётся как очередь патчей: правка коммита серии — переписывание ветки и
  `git push --force-with-lease`; fix-up-коммиты поверх серии не добавляются.
- `<тег>-jethome-<N>` — аннотированный тег на вершине `<тег>-jethome` после каждого слияния PR и
  каждой правки серии, `N` растёт с 1. Эти теги не переносятся и не удаляются: потребители
  закрепляют их коммиты.
- `upstream-seen/<тег>` — метка первого обнаружения upstream-тега ботом, со своей датой; от неё
  считается выдержка 7 дней. Метки не переносятся и не удаляются.
- Старые ветки `2022.08.x-jethome` … `2026.02.x-jethome`, копии upstream `2022.08.x`, `2023.05.x`,
  `2023.11.x` и `task/57-…` не меняются и не удаляются.

## Устройство и команды

- `scripts/br-rebase.sh` — перенос серии, запускается в рабочем репозитории Buildroot с remote
  `origin` (форк) и `upstream`: `verify-tag <тег>`, `mark-seen <тег>`, `rebase <тег>`,
  `pin <тег> [--draft <файл>] [--push]`, `source`, `manifest`, `fetch-pins`,
  `check-gpg-status`. Ручная правка серии принимается так: `verify-tag <тег>`, затем
  `pin <тег> --push` (с `--draft`, если менялись и содержимое, и тема патча или патч снят как
  `superseded`).
- `scripts/upstream-check.sh` — суточная проверка: сверка тегов, кандидаты, перенос, PR и issue;
  `BR_DRY_RUN=1` — без push и записи в GitHub. Запускает workflow `upstream-check`
  (`workflow_dispatch`: тег и `dry_run`).
- `tracking.conf` — `known_tags` (снимок `known-tags`: финальные теги upstream на 2026-12-06,
  они не отслеживаются), `extra_tags` (отслеживаются всё равно), `existing_tags` (теги,
  существовавшие на 2026-12-06, с OID: подпись не обязательна), источник bootstrap. Снимок
  `known-tags` не дополняется.
- `keys/*.asc` и `keys/fingerprints` — ключи релиз-менеджеров upstream; новый ключ — отдельным PR
  с источником и тегом upstream, чей `VALIDSIG` он даёт.
- `make check` — shellcheck, actionlint и тесты `tests/*.test.sh` на фикстуре; то же гоняет CI
  (`ci.yml`). Инструменты для CI — `scripts/install-tools.sh` (версии и SHA256 закреплены).
- Метки `upstream-rebase` и `security` должны быть в репозитории: без них
  `upstream-check.sh` останавливается.

## Потребители

- `jethome-iot/buildroot-jhos` — сабмодуль `buildroot`.
- `jethome-iot/tst-firmware-linux` — среда платы JetHub D1+, закрепляет коммит.
- `jethome-iot/buildroot-recovery-build` — сабмодуль `buildroot`, переводится на форк (план 0001).
- `jethome-iot/jethub-buildroot-firmware-skeleton` — сабмодуль на `2023.08.x-jethome`.

Новая ветка или тег для потребителя — сообщение его сессии или владельцу с коммитом и тегом.

## Правила

- **Не угадывать.** Версии, даты релизов, политика LTS upstream — по `git` и
  `docs/manual/release-engineering.adoc` upstream. Нет источника — спросить владельца.
- **Коммиты серии JetHome** — в стиле Buildroot: `package/<имя>: <что сделано>`, английский,
  `Signed-off-by`. Каждый коммит серии — одно изменение, которое можно отбросить отдельно, когда
  оно появится в upstream.
- **Supply chain.** Upstream-тег берётся в работу не раньше чем через 7 дней после даты тега.
  Подпись проверяется по ключам из `keys/`: теги из `existing_tags` принимаются как есть, новый
  тег с плохой подписью уходит в PR или issue с меткой `security` и без запуска кода upstream.
  Обход 7 дней — только под CVE, с причиной в коммите.
- **Секреты** в репозиторий, планы, журналы CI и чат не попадают; только env и секреты GitHub.
- **Self-hosted runner'ы и fork-PR.** Workflow fork-PR берутся из самого PR. Запуск fork-PR
  одобряется только после чтения изменений в `.github/` и `scripts/`; правка `.github/` внешним
  автором не одобряется.
- **Язык.** Документация и описания PR — по-русски; код, комментарии в коде, коммиты —
  по-английски.
- **Git на `jethome`.** Conventional commits со scope `ci`, `scripts`, `docs`, `repo`
  (`feat(scripts): …`). `jethome` — только через PR из ветки `feature/…`, `bugfix/…`, `plan/…`;
  force-push в `jethome` запрещён.
- **PR.** Работа начинается с issue; PR ссылается на неё (`Closes #N`). Ревью — круг ракурсов
  extagent до сходимости, затем ревью Copilot на последнем HEAD. PR в `jethome` сливается
  merge-коммитом, когда CI зелёный, ревьюеры без новых находок и открытых тредов нет. PR переноса
  `rebase/<тег>-jethome` → `<тег>-jethome` сливается rebase-merge.
- **Учёт.** `CHANGELOG.md` (Keep a Changelog, `[Unreleased]`) и `DEVHISTORY.md` (гипотезы,
  решения, что не вышло) обновляются в том же PR, что и код.
