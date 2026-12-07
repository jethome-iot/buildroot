# Changelog

Формат — [Keep a Changelog](https://keepachangelog.com/ru/1.1.0/).

## [Unreleased]

### Added

- План 0001: сопровождение форка — схема веток `<тег>-jethome`, перенос серии JetHome на новые
  upstream-теги, регулярная проверка upstream, перевод `buildroot-recovery-build` на форк.
- `CLAUDE.md` и `AGENTS.md`: правила репозитория для агентов.
- `scripts/br-rebase.sh`: проверка upstream-тега (точный ref, объект, имя, подпись во временной
  связке `keys/`, выдержка 7 дней и от метки первого обнаружения `upstream-seen/<тег>`), выбор
  источника серии, перенос манифеста серии, `pin` неподвижных тегов `<тег>-jethome-<N>`.
- `scripts/upstream-check.sh` и workflow `upstream-check`: суточная сверка тегов и перенос серии
  на новые upstream-теги с PR или issue.
- `tracking.conf`, `keys/` (ключи Arnout Vandecappelle и Peter Korsgaard), CI `ci.yml` с
  `make check`, тесты на фикстуре.
