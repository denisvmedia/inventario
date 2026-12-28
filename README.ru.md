<!-- sourceHash: b7d72f0a85bac4216b1d4e8aed4fff065add645c -->
<h1 align="center">
  <img src=".github/readme/logo.svg" alt="" width="72"><br>
  Inventario
</h1>

<p align="center">Учёт всего, что у вас есть, на своём сервере: с фотографиями, чеками, гарантиями и тем, где что лежит.</p>

<p align="center"><a href="README.md">English</a> · <a href="README.cs.md">Čeština</a> · <b>Русский</b></p>

<p align="center">
  <a href="https://denisvmedia.github.io/inventario/ru/">Руководство пользователя</a> ·
  <a href="#быстрый-старт">Быстрый старт</a> ·
  <a href="https://github.com/denisvmedia/inventario/releases">Релизы</a> ·
  <a href="CHANGELOG.md">Список изменений (на английском)</a>
</p>

<p align="center">
  <a href="https://github.com/denisvmedia/inventario/releases/latest"><img src="https://img.shields.io/github/v/release/denisvmedia/inventario?sort=semver" alt="Последний релиз"></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/denisvmedia/inventario" alt="Лицензия MIT для сервера и веб-приложения"></a>
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/readme/items-dark.png">
  <img src=".github/readme/items-light.png" alt="Снимок экрана «Все предметы»: карточки предметов с фотографиями, тегами, состоянием гарантии и ценами, сверху фильтры, слева боковая панель.">
</picture>

> [!NOTE]
> Inventario ещё не дошло до версии 1.0; что для неё нужно, отслеживается в [#2458](https://github.com/denisvmedia/inventario/issues/2458). Новый релиз может изменить базу данных, поэтому перед обновлением сделайте резервную копию и прочитайте [список изменений (на английском)](CHANGELOG.md): чтобы вернуться на старую версию, может понадобиться эта копия.

## Что умеет

- **[Предметы](https://denisvmedia.github.io/inventario/edge/ru/items/).** У каждого предмета есть фотографии, [локация и зона](https://denisvmedia.github.io/inventario/edge/ru/locations-and-areas/), [теги](https://denisvmedia.github.io/inventario/edge/ru/tags/), [тип предмета](https://denisvmedia.github.io/inventario/edge/ru/item-types/) со [своими полями](https://denisvmedia.github.io/inventario/edge/ru/custom-fields/), [продавец](https://denisvmedia.github.io/inventario/edge/ru/sellers/) и цены в нескольких валютах; предмет можно напечатать страницей или QR-этикеткой.
- **[Добавление по фото и чекам](https://denisvmedia.github.io/inventario/edge/ru/getting-started/#fill-with-ai).** Если на сервере подключён ИИ-провайдер, новый предмет заполняется по фотографии или чеку; можно также [добавить сразу много предметов из файлов](https://denisvmedia.github.io/inventario/edge/ru/items/#add-items-from-files) и закончить черновики во [«Входящих»](https://denisvmedia.github.io/inventario/edge/ru/inbox/).
- **[Документы](https://denisvmedia.github.io/inventario/edge/ru/files-and-photos/).** Чеки, счета и инструкции хранятся вместе с предметом, а [Paperless-ngx или другая система может отправлять документы](https://denisvmedia.github.io/inventario/edge/ru/documents-from-other-systems/) прямо в Inventario.
- **[Гарантии, выдача и обслуживание](https://denisvmedia.github.io/inventario/edge/ru/warranties-loans-maintenance/).** Видно, у каких предметов заканчивается гарантия, что вы кому-то выдали и что пора обслужить, а перед каждой датой приходит напоминание по почте.
- **[Отчёты и аналитика](https://denisvmedia.github.io/inventario/edge/ru/reports/).** Итоги группы по типам и стоимости и страховой отчёт для печати по одному предмету или целой локации.
- **[Совместный доступ](https://denisvmedia.github.io/inventario/edge/ru/groups-and-sharing/).** Отдельные инвентари в группах, у каждой своя валюта, и приглашения для других людей с ролью, которая определяет, что им можно делать.
- **Ваши данные.** Скачайте подписанную [резервную копию](https://denisvmedia.github.io/inventario/edge/ru/backup-and-restore/) и восстановите её; удалённые предметы и файлы можно вернуть из [корзины](https://denisvmedia.github.io/inventario/edge/ru/trash/).
- **[Учётная запись](https://denisvmedia.github.io/inventario/edge/ru/settings-and-account/).** Двухфакторная аутентификация, список ваших сеансов, [вход через Google, GitHub или OpenID Connect](https://denisvmedia.github.io/inventario/edge/ru/sign-in-providers/) и [API-токены](https://denisvmedia.github.io/inventario/edge/ru/api-tokens/) для скриптов.
- **[Языки и устройства](https://denisvmedia.github.io/inventario/edge/ru/settings-and-account/#appearance-and-preferences).** Приложение работает на английском, чешском и русском, у него есть светлая и тёмная темы, и им удобно пользоваться с телефона.
- **Для администраторов сервера.** Исполняемые файлы для Linux, macOS и Windows, образ контейнера для amd64 и arm64, Helm-чарт, PostgreSQL, файлы на диске или в S3, Azure Blob Storage или Google Cloud Storage, проверки состояния, метрики для Prometheus и несколько тенантов под управлением бэк-офиса. См. [Собственный сервер](https://denisvmedia.github.io/inventario/edge/ru/self-hosting/), [PRODUCTION.md (на английском)](PRODUCTION.md) и [DEPLOYMENT.md (на английском)](DEPLOYMENT.md).

<table>
  <tr>
    <td width="50%">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset=".github/readme/item-dark.png">
        <img src=".github/readme/item-light.png" alt="Снимок экрана предмета Desktop PC: фотография, статус и сколько дней осталось до конца гарантии, ниже зона, дата покупки, цены в двух валютах, серийный номер и теги.">
      </picture>
    </td>
    <td width="50%">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset=".github/readme/add-item-ai-dark.png">
        <img src=".github/readme/add-item-ai-light.png" alt="Снимок экрана окна «Заполнить с ИИ» с загруженной фотографией наушников и кнопкой сканирования файлов.">
      </picture>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset=".github/readme/reports-dark.png">
        <img src=".github/readme/reports-light.png" alt="Снимок экрана «Аналитика»: что требует внимания, итоги по числу предметов, гарантийному покрытию, истёкшим гарантиям и оценочной стоимости, предметы по типам.">
      </picture>
    </td>
    <td width="50%">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset=".github/readme/phone-dark.png">
        <img src=".github/readme/phone-light.png" alt="Три снимка экрана телефона: «Все предметы» карточками, предмет Desktop PC и открытое меню навигации.">
      </picture>
    </td>
  </tr>
</table>

## Быстрый старт

Нужны Git и Docker с Docker Compose v2. Эти команды запускают последний релиз с демонстрационными данными на порту 3333:

```sh
git clone https://github.com/denisvmedia/inventario.git
cd inventario/example
./setup.sh --mode image --image-tag latest -y --seed
```

При первом запуске скачиваются образы, это занимает около минуты. В конце скрипт выводит адрес почты администратора и сгенерированный пароль, который также сохраняет в `example/.env`. Откройте <http://localhost:3333>, выберите **У меня уже есть аккаунт** (в английском интерфейсе **I already have an account**) и войдите с этими данными.

Остановить его можно командой `docker compose down` в каталоге `example/`; с флагом `-v` удаляются и данные. `./setup.sh --help` показывает остальные параметры, например свою почту, другой порт или сборку из исходного кода. Файл `docker-compose.yaml` в корне репозитория — окружение для разработки, оно описано в [DOCKER.md (на английском)](DOCKER.md).

## Развёртывание для постоянной работы

| Способ | Инструкция |
| --- | --- |
| Docker Compose на одном сервере, из готового образа или из исходного кода | [example/README.md (на английском)](example/README.md) |
| Kubernetes с Helm-чартом `oci://ghcr.io/denisvmedia/charts/inventario` | [PRODUCTION.md (на английском)](PRODUCTION.md) |
| Исполняемый файл из релиза под управлением systemd | [DEPLOYMENT.md (на английском)](DEPLOYMENT.md) |
| Из исходного кода | [CONTRIBUTING.md (на английском)](CONTRIBUTING.md#building) |

Для развёртывания нужны PostgreSQL, каталог или объектное хранилище для файлов и почтовый сервис для писем о регистрации, сбросе пароля и приглашениях; Redis рекомендуется. Остальное описано на странице [Собственный сервер](https://denisvmedia.github.io/inventario/edge/ru/self-hosting/).

## Документация

- [Руководство пользователя](https://denisvmedia.github.io/inventario/ru/): работа с приложением от первого предмета до резервных копий, также на [английском](https://denisvmedia.github.io/inventario/) и [чешском](https://denisvmedia.github.io/inventario/cs/).
- [Справочник API](https://denisvmedia.github.io/inventario/edge/ru/api/): HTTP API, сгенерированный из спецификации OpenAPI, которая входит в релиз.
- [Справочник CLI (на английском)](devdocs/cli.md): команды `inventario` для тенантов, пользователей, системных администраторов, воркеров и неудавшихся задач.
- [Руководство по продакшену (на английском)](PRODUCTION.md): выпуск релиза и развёртывание в Kubernetes.
- [Развёртывание на одном сервере (на английском)](DEPLOYMENT.md): установка исполняемого файла из релиза без Kubernetes.
- [Восстановление после сбоя (на английском)](devdocs/disaster-recovery.md): цели восстановления, учебное восстановление из копии и что делать в день сбоя.
- [Доставляемость почты (на английском)](devdocs/email-deliverability.md): SPF, DKIM и DMARC для домена отправителя.
- [Работа системных администраторов (на английском)](devdocs/admin-runbook.md): системные администраторы, журнал аудита и восстановление доступа.
- [Модель угроз администрирования (на английском)](devdocs/security/admin-threat-model.md): модель безопасности администрирования поверх всех тенантов.
- [Правила логирования (на английском)](devdocs/logging.md): уровни логов, имена полей и что никогда не попадает в лог.
- [Список изменений (на английском)](CHANGELOG.md): что изменилось в каждом релизе, начиная с последнего.

## Языки

Приложение и руководство пользователя доступны на английском, чешском и русском. Чтобы помочь с переводом руководства, прочитайте раздел [Translating a page в CONTRIBUTING.md (на английском)](CONTRIBUTING.md#translating-a-page); строки приложения лежат в [`frontend/src/i18n/locales/`](frontend/src/i18n/locales/).

## Участие в разработке

Мы рады вкладу в проект. [CONTRIBUTING.md (на английском)](CONTRIBUTING.md) описывает подготовку окружения, проверки и порядок работы с pull request. Все участники соблюдают [Кодекс поведения (на английском)](CODE_OF_CONDUCT.md).

## Поддержка

[SUPPORT.md (на английском)](SUPPORT.md) объясняет, где задать вопрос и что в нём указать, чтобы ответ помог.

## Безопасность

Сообщайте об уязвимостях закрыто, как описано в [SECURITY.md (на английском)](SECURITY.md), и никогда в публичном issue.

## Лицензия

Сервер и веб-приложение Inventario от [Denis Voytyuk](https://github.com/denisvmedia)
распространяются по [лицензии MIT (на английском)](LICENSE). Приложение для Android
распространяется по [лицензии PolyForm Strict 1.0.0 (на английском)](apps/android/LICENSE).
[Версия Android v0.1.0](https://github.com/denisvmedia/inventario/releases/tag/android/v0.1.0)
была выпущена по MIT.

Приложения [Inventario](https://denisvmedia.github.io/inventario/edge/ru/ios/) и
[Inventario Admin](https://denisvmedia.github.io/inventario/edge/ru/ios-admin/)
для iPhone и iPad распространяются по [лицензии PolyForm Strict 1.0.0 (на английском)](apps/apple/LICENSE).
