---
title: Провайдеры входа
description: Разрешите входить через Google, GitHub или собственный провайдер OpenID Connect, например Authelia, Keycloak или Authentik.
sourceHash: cc924ca80db02ecf900242020f8bd1952e548d79
---

Кроме входа по адресу почты и паролю, Inventario может предлагать вход через
Google, через GitHub и через один собственный провайдер OpenID Connect,
например Authelia, Keycloak или Authentik. Каждый из них выключен, пока вы его
не настроите. Когда провайдер включён, его кнопка появляется на страницах входа
и регистрации, а пользователи могут привязать его к уже существующей учётной
записи в разделе
[Параметры → Конфиденциальность и безопасность](../settings-and-account/#connected-accounts).

Эта страница — для администратора сервера.

## Как Inventario находит учётную запись при входе {#how-a-sign-in-finds-its-account}

Когда человек возвращается от провайдера, Inventario ищет его учётную запись
в таком порядке:

1. **Учётная запись провайдера уже использовалась здесь.** Человек входит в
   учётную запись, к которой она привязана.
2. **Есть учётная запись с тем же адресом почты.** Если эта учётная запись не
   активна, например потому что ещё ждёт подтверждения адреса или решения
   администратора, вход отклоняется. Иначе, если провайдер
   сообщает, что адрес подтверждён, провайдер привязывается к этой учётной
   записи и человек входит. Если не сообщает, ничего не привязывается: человека
   просят войти с паролем и привязать провайдера в разделе «Параметры».
3. **Подходящей учётной записи нет.** Если провайдер сообщает, что адрес
   подтверждён, новая учётная запись создаётся, если это позволяет режим
   регистрации сервера: в режиме `open` она сразу активна, в режиме `approval`
   ждёт администратора, а в режиме `closed` вход отклоняется. Адрес, который
   провайдер не подтвердил, учётную запись не создаёт. Новая учётная запись
   получает имя от провайдера: табуляции и переводы строк заменяются пробелами,
   а само имя обрезается до 100 символов. Если провайдер не передаёт имя,
   используется часть адреса до `@`.
   На странице [Устранение неполадок](../troubleshooting/#signing-in-with-google-github-or-single-sign-on-brings-me-back-to-the-sign-in-page)
   перечислены сообщения, которые при этом видят пользователи.

В веб-версии пользователи с включённой [двухфакторной аутентификацией](../settings-and-account/#two-factor-authentication)
входят с паролем и кодом. Провайдер остаётся привязанным.
В [приложении для Android](../android/#sign-in-with-a-provider) можно войти
через провайдера и подтвердить второй фактор Inventario в приложении.
Android использует тот же адрес обратного вызова сервера, который зарегистрирован у провайдера.

На iPhone и iPad первая версия сервера после v0.12.0 с поддержкой
[автоматического возврата](https://github.com/denisvmedia/inventario/issues/3509)
вернёт вас в приложение после входа через провайдера. На более ранних
версиях нажмите **Открыть Inventario**. Если включена двухфакторная
аутентификация, введите код в приложении.

## Настройки, нужные каждому провайдеру {#settings-every-provider-needs}

Настройки задаются переменными окружения, и у каждой есть одноимённый флаг
командной строки (`INVENTARIO_RUN_OAUTH_REDIRECT_BASE_URL` соответствует
`--oauth-redirect-base-url`). Если вы используете Helm-чарт, см. раздел [Helm-чарт](#helm-chart) ниже.

| Переменная | Что делает |
| --- | --- |
| `INVENTARIO_RUN_OAUTH_REDIRECT_BASE_URL` | Публичный адрес Inventario, например `https://inventario.example.com`. URI перенаправления каждого провайдера — это тот же адрес с добавлением `/api/v1/auth/oauth/<provider>/callback`. Без него не работает ни один провайдер. |
| `INVENTARIO_RUN_OAUTH_STATE_KEY` | Подписывает кратковременное состояние (state), которое при входе уходит к провайдеру и возвращается обратно. Не короче 32 символов; сгенерировать его можно командой `openssl rand -hex 32`. Если ключ не задан, каждый процесс при запуске создаёт свой: задайте его, если API обслуживают несколько процессов, иначе вход, который вернётся в другой процесс, завершится ошибкой. |

## Google {#google}

1. В консоли Google Cloud создайте OAuth-клиент типа **Web
   application**.
2. Добавьте разрешённый URI перенаправления
   `https://inventario.example.com/api/v1/auth/oauth/google/callback`.
3. Задайте `INVENTARIO_RUN_OAUTH_GOOGLE_CLIENT_ID` и
   `INVENTARIO_RUN_OAUTH_GOOGLE_CLIENT_SECRET`.

## GitHub {#github}

1. В GitHub откройте **Settings → Developer settings → OAuth Apps** и создайте
   приложение.
2. Задайте для него authorization callback URL
   `https://inventario.example.com/api/v1/auth/oauth/github/callback`.
3. Задайте `INVENTARIO_RUN_OAUTH_GITHUB_CLIENT_ID` и
   `INVENTARIO_RUN_OAUTH_GITHUB_CLIENT_SECRET`.

Inventario берёт основной адрес почты из учётной записи GitHub, и только если
GitHub его подтвердил.

## Собственный провайдер OpenID Connect {#your-own-openid-connect-provider}

| Переменная | Что делает |
| --- | --- |
| `INVENTARIO_RUN_OAUTH_OIDC_ISSUER_URL` | Issuer провайдера, например `https://auth.example.com`. Inventario читает адреса эндпоинтов провайдера из `/.well-known/openid-configuration` по этому адресу, и issuer, указанный в этом документе, должен совпадать. |
| `INVENTARIO_RUN_OAUTH_OIDC_CLIENT_ID` | Идентификатор клиента, который вы регистрируете у провайдера. |
| `INVENTARIO_RUN_OAUTH_OIDC_CLIENT_SECRET` | Секрет клиента в открытом виде. |
| `INVENTARIO_RUN_OAUTH_OIDC_DISPLAY_NAME` | Подпись кнопки входа, например `Authelia`. Если не задана, на кнопке написано **Single sign-on**. |
| `INVENTARIO_RUN_OAUTH_OIDC_BACKCHANNEL_URL` | Необязательно. Адрес issuer, по которому к нему обращается сервер Inventario, если публичный адрес работает в браузере, но не с сервера, например внутри кластера, который не может разрешить публичное имя. Туда идут собственные запросы Inventario (документ обнаружения, токен, сведения о пользователе). Браузер по-прежнему обращается к issuer. |

Провайдер включён, когда заданы issuer, идентификатор клиента и секрет
клиента. Зарегистрируйте клиента у провайдера так:

- URI перенаправления `https://inventario.example.com/api/v1/auth/oauth/oidc/callback`;
- authorization code flow с PKCE и методом `S256`;
- области (scopes) `openid`, `email` и `profile`;
- аутентификация клиента `client_secret_basic` (Inventario использует
  `client_secret_post`, только если провайдер не предлагает ничего другого);
- ответ эндпоинта userinfo в виде обычного JSON, а не подписанного токена.

Inventario читает `sub`, `email`, `email_verified` и `name` (или
`preferred_username`) пользователя из эндпоинта userinfo.

Если при запуске Inventario провайдер недоступен, Inventario всё равно
запускается и пробует снова при следующем входе, но не чаще одного раза в 30 секунд.
До тех пор кнопка возвращает пользователей на страницу входа с сообщением
«Не удалось войти через *имя*», а в журнале указана причина.

### Пример: Authelia {#example-authelia}

Сгенерируйте секрет клиента. Authelia хранит только его хеш, а Inventario
получает секрет в открытом виде:

```bash
authelia crypto hash generate pbkdf2 --variant sha512 --random --random.length 72 --random.charset rfc3986
```

Добавьте клиента в конфигурацию Authelia:

```yaml
identity_providers:
  oidc:
    clients:
      - client_id: 'inventario'
        client_name: 'Inventario'
        client_secret: '$pbkdf2-sha512$310000$...'  # хеш из команды выше
        authorization_policy: 'two_factor'
        require_pkce: true
        pkce_challenge_method: 'S256'
        redirect_uris:
          - 'https://inventario.example.com/api/v1/auth/oauth/oidc/callback'
        scopes: ['openid', 'email', 'profile']
        response_types: ['code']
        grant_types: ['authorization_code']
        token_endpoint_auth_method: 'client_secret_basic'
        userinfo_signed_response_alg: 'none'
```

Затем настройте Inventario:

```bash
INVENTARIO_RUN_OAUTH_REDIRECT_BASE_URL=https://inventario.example.com
INVENTARIO_RUN_OAUTH_OIDC_ISSUER_URL=https://auth.example.com
INVENTARIO_RUN_OAUTH_OIDC_CLIENT_ID=inventario
INVENTARIO_RUN_OAUTH_OIDC_CLIENT_SECRET=<секрет в открытом виде из команды выше>
INVENTARIO_RUN_OAUTH_OIDC_DISPLAY_NAME=Authelia
```

Authelia помечает каждый адрес почты как подтверждённый, поэтому первый вход
человека, у которого уже есть учётная запись Inventario с тем же адресом,
связывает их между собой.

## Helm-чарт {#helm-chart}

Чарт помещает несекретные настройки в свой ConfigMap, а учётные данные — в свой
Secret:

- `oauth.redirectBaseUrl` (пустое значение означает тот же адрес, что и
  `app.publicUrl`), `oauth.oidc.issuerUrl`, `oauth.oidc.displayName` и
  `oauth.oidc.backchannelUrl`;
- `secrets.oauthStateKey`, а также `secrets.oauth<Provider>ClientId` /
  `secrets.oauth<Provider>ClientSecret` для `Google`, `Github` и `Oidc`.

Если вы используете `secrets.existingSecret`, поместите ключи
`INVENTARIO_RUN_OAUTH_*_CLIENT_ID`, `INVENTARIO_RUN_OAUTH_*_CLIENT_SECRET` и
`INVENTARIO_RUN_OAUTH_STATE_KEY` вместо этого в сам этот Secret.
