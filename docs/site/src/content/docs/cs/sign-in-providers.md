---
title: Poskytovatelé přihlášení
description: Umožněte lidem přihlašovat se přes Google, GitHub nebo vlastního poskytovatele OpenID Connect, například Authelia, Keycloak nebo Authentik.
sourceHash: cc924ca80db02ecf900242020f8bd1952e548d79
---

Kromě e-mailu a hesla může Inventario nabízet přihlášení přes Google, přes
GitHub a přes jednoho vlastního poskytovatele OpenID Connect, například
Authelia, Keycloak nebo Authentik. Každý z nich je vypnutý, dokud ho
nenastavíte. Jakmile je poskytovatel zapnutý, jeho tlačítko se objeví na
přihlašovací a registrační stránce a lidé ho mohou propojit se svým
stávajícím účtem v nastavení
[Předvolby → Soukromí a zabezpečení](../settings-and-account/#connected-accounts).

Tato stránka je určena tomu, kdo server provozuje.

## Jak přihlášení najde svůj účet {#how-a-sign-in-finds-its-account}

Když se uživatel vrátí od poskytovatele, Inventario hledá jeho účet v tomto
pořadí:

1. **Účet u poskytovatele už zde byl použit.** Uživatel se přihlásí k účtu,
   se kterým je propojený.
2. **Některý účet má stejnou e-mailovou adresu.** Pokud tento účet není
   aktivní, například proto, že ještě čeká na potvrzení e-mailu nebo na
   správce, přihlášení se odmítne. Jinak, pokud poskytovatel uvádí, že je
   adresa ověřená, propojí se poskytovatel s tímto účtem a uživatel se
   přihlásí. Pokud to neuvádí, nic se nepropojí: uživatel je vyzván, aby se
   přihlásil heslem a poskytovatele propojil v Předvolbách.
3. **Žádný účet neodpovídá.** Pokud poskytovatel uvádí, že je adresa ověřená,
   vytvoří se nový účet, jestliže to režim registrace serveru dovoluje: v režimu
   `open` je aktivní okamžitě, v režimu `approval` čeká na správce a v režimu
   `closed` se přihlášení odmítne. Adresa, kterou poskytovatel neověřil,
   žádný účet nevytvoří. Nový účet převezme jméno od poskytovatele, přičemž
   tabulátory a zalomení řádků se nahradí mezerami a jméno se zkrátí na
   100 znaků; pokud poskytovatel jméno neposílá, použije se část adresy před
   `@`.
   Zprávy, které lidé uvidí, uvádí stránka
   [Řešení problémů](../troubleshooting/#signing-in-with-google-github-or-single-sign-on-brings-me-back-to-the-sign-in-page).

Na webu se lidé se zapnutým [dvoufaktorovým ověřením](../settings-and-account/#two-factor-authentication)
přihlašují heslem a kódem. Poskytovatel zůstane propojený.
V [aplikaci pro Android](../android/#sign-in-with-a-provider) se mohou přihlásit
přes poskytovatele a druhý faktor Inventaria potvrdit v aplikaci.
Android používá stejnou adresu zpětného volání serveru, která je u poskytovatele registrovaná.

Na iPhonu a iPadu vás první vydání serveru po v0.12.0, které podporuje
[automatický návrat](https://github.com/denisvmedia/inventario/issues/3509),
po přihlášení přes poskytovatele vrátí do aplikace. Na starších serverech
klepněte na **Otevřít Inventario**. Pokud máte zapnuté dvoufaktorové ověření,
zadejte kód v aplikaci.

## Nastavení, která potřebuje každý poskytovatel {#settings-every-provider-needs}

Nastavení jsou proměnné prostředí a každá z nich má stejnojmenný parametr
příkazové řádky (`INVENTARIO_RUN_OAUTH_REDIRECT_BASE_URL` odpovídá
`--oauth-redirect-base-url`). Pro Helm chart viz [Helm chart](#helm-chart)
níže.

| Proměnná | Co dělá |
| --- | --- |
| `INVENTARIO_RUN_OAUTH_REDIRECT_BASE_URL` | Veřejná adresa Inventaria, například `https://inventario.example.com`. Přesměrovací URI každého poskytovatele je tato adresa plus `/api/v1/auth/oauth/<provider>/callback`. Bez ní nefunguje žádný poskytovatel. |
| `INVENTARIO_RUN_OAUTH_STATE_KEY` | Podepisuje krátkodobý stav, který přihlášení nese k poskytovateli a zpět. Nejméně 32 znaků; vytvoříte ho příkazem `openssl rand -hex 32`. Bez něj si každý proces při spuštění vygeneruje vlastní: pokud API obsluhuje více než jeden proces, nastavte ho, jinak přihlášení, které se vrátí k jinému procesu, selže. |

## Google {#google}

1. V konzoli Google Cloud vytvořte klienta OAuth typu **Web application**.
2. Přidejte autorizované přesměrovací URI
   `https://inventario.example.com/api/v1/auth/oauth/google/callback`.
3. Nastavte `INVENTARIO_RUN_OAUTH_GOOGLE_CLIENT_ID`
   a `INVENTARIO_RUN_OAUTH_GOOGLE_CLIENT_SECRET`.

## GitHub {#github}

1. Na GitHubu otevřete **Settings → Developer settings → OAuth Apps**
   a vytvořte aplikaci.
2. Nastavte její autorizační callback URL na
   `https://inventario.example.com/api/v1/auth/oauth/github/callback`.
3. Nastavte `INVENTARIO_RUN_OAUTH_GITHUB_CLIENT_ID`
   a `INVENTARIO_RUN_OAUTH_GITHUB_CLIENT_SECRET`.

Inventario používá primární e-mailovou adresu účtu GitHub, a to jen tehdy,
když ji GitHub ověřil.

## Vlastní poskytovatel OpenID Connect {#your-own-openid-connect-provider}

| Proměnná | Co dělá |
| --- | --- |
| `INVENTARIO_RUN_OAUTH_OIDC_ISSUER_URL` | Vydavatel (issuer) poskytovatele, například `https://auth.example.com`. Inventario čte koncové body poskytovatele z `/.well-known/openid-configuration` pod touto adresou a vydavatel uvedený v tomto dokumentu se musí shodovat. |
| `INVENTARIO_RUN_OAUTH_OIDC_CLIENT_ID` | ID klienta, které zaregistrujete u poskytovatele. |
| `INVENTARIO_RUN_OAUTH_OIDC_CLIENT_SECRET` | Tajný klíč klienta jako prostý text. |
| `INVENTARIO_RUN_OAUTH_OIDC_DISPLAY_NAME` | Popisek přihlašovacího tlačítka, například `Authelia`. Bez něj má tlačítko text **Single sign-on**. |
| `INVENTARIO_RUN_OAUTH_OIDC_BACKCHANNEL_URL` | Nepovinné. Adresa, na které je vydavatel dostupný ze serveru Inventario, pro případ, že veřejná adresa funguje v prohlížeči, ale ne ze serveru, například uvnitř clusteru, který neumí přeložit veřejný název. Tam směřují vlastní požadavky Inventaria (dokument discovery, token, informace o uživateli). Prohlížeč dál přistupuje na adresu vydavatele. |

Poskytovatel je zapnutý, když je nastavený vydavatel, ID klienta i tajný klíč
klienta. Klienta u poskytovatele zaregistrujte takto:

- přesměrovací URI `https://inventario.example.com/api/v1/auth/oauth/oidc/callback`;
- tok autorizačního kódu (authorization code flow) s PKCE a metodou `S256`;
- rozsahy (scopes) `openid`, `email` a `profile`;
- ověření klienta `client_secret_basic` (Inventario použije
  `client_secret_post` jen tehdy, když poskytovatel nic jiného nenabízí);
- informace o uživateli (user info) vracené jako prostý JSON, ne jako
  podepsaný token.

Inventario čte z koncového bodu user info hodnoty `sub`, `email`,
`email_verified` a `name` (nebo `preferred_username`) uživatele.

Pokud poskytovatel není při spuštění Inventaria dostupný, Inventario se přesto
spustí a zkusí to znovu při dalším přihlášení, nejvýše jednou za 30 sekund.
Do té doby tlačítko vrací lidi na přihlašovací stránku se zprávou „Přihlášení
přes *název* se nezdařilo“ a důvod najdete v protokolu serveru.

### Příklad: Authelia {#example-authelia}

Vygenerujte tajný klíč klienta. Authelia si uchovává jen jeho hash
a Inventario dostane prostý text:

```bash
authelia crypto hash generate pbkdf2 --variant sha512 --random --random.length 72 --random.charset rfc3986
```

Přidejte klienta do konfigurace Authelie:

```yaml
identity_providers:
  oidc:
    clients:
      - client_id: 'inventario'
        client_name: 'Inventario'
        client_secret: '$pbkdf2-sha512$310000$...'  # hash z výše uvedeného příkazu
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

Pak nastavte Inventario:

```bash
INVENTARIO_RUN_OAUTH_REDIRECT_BASE_URL=https://inventario.example.com
INVENTARIO_RUN_OAUTH_OIDC_ISSUER_URL=https://auth.example.com
INVENTARIO_RUN_OAUTH_OIDC_CLIENT_ID=inventario
INVENTARIO_RUN_OAUTH_OIDC_CLIENT_SECRET=<the plain-text secret from the command above>
INVENTARIO_RUN_OAUTH_OIDC_DISPLAY_NAME=Authelia
```

Authelia hlásí každou e-mailovou adresu jako ověřenou, takže první přihlášení
člověka, který už má účet Inventario se stejnou adresou, oba účty propojí.

## Helm chart {#helm-chart}

Chart ukládá netajná nastavení do svého ConfigMapu a přihlašovací údaje do
svého Secretu:

- `oauth.redirectBaseUrl` (prázdná hodnota znamená stejnou adresu jako
  `app.publicUrl`), `oauth.oidc.issuerUrl`, `oauth.oidc.displayName`
  a `oauth.oidc.backchannelUrl`;
- `secrets.oauthStateKey` a `secrets.oauth<Provider>ClientId` /
  `secrets.oauth<Provider>ClientSecret` pro `Google`, `Github` a `Oidc`.

Pokud používáte `secrets.existingSecret`, vložte klíče
`INVENTARIO_RUN_OAUTH_*_CLIENT_ID`, `INVENTARIO_RUN_OAUTH_*_CLIENT_SECRET`
a `INVENTARIO_RUN_OAUTH_STATE_KEY` místo toho do tohoto Secretu.
