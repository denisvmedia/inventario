<!-- sourceHash: b7d72f0a85bac4216b1d4e8aed4fff065add645c -->
<h1 align="center">
  <img src=".github/readme/logo.svg" alt="" width="72"><br>
  Inventario
</h1>

<p align="center">Inventář všeho, co vlastníte, na vlastním serveru: s fotkami, účtenkami, zárukami a s tím, kde která věc je.</p>

<p align="center"><a href="README.md">English</a> · <b>Čeština</b> · <a href="README.ru.md">Русский</a></p>

<p align="center">
  <a href="https://denisvmedia.github.io/inventario/cs/">Uživatelská příručka</a> ·
  <a href="#rychlý-start">Rychlý start</a> ·
  <a href="https://github.com/denisvmedia/inventario/releases">Vydání</a> ·
  <a href="CHANGELOG.md">Seznam změn (anglicky)</a>
</p>

<p align="center">
  <a href="https://github.com/denisvmedia/inventario/releases/latest"><img src="https://img.shields.io/github/v/release/denisvmedia/inventario?sort=semver" alt="Poslední vydání"></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/denisvmedia/inventario" alt="Licence MIT pro server a webovou aplikaci"></a>
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/readme/items-dark.png">
  <img src=".github/readme/items-light.png" alt="Snímek obrazovky Všechny položky: karty položek s fotkami, štítky, stavem záruky a cenami, nad nimi filtry a vlevo postranní panel.">
</picture>

> [!NOTE]
> Inventario zatím nedosáhlo verze 1.0; co k ní chybí, sleduje [#2458](https://github.com/denisvmedia/inventario/issues/2458). Nové vydání může změnit databázi, proto si před aktualizací udělejte zálohu a přečtěte [seznam změn (anglicky)](CHANGELOG.md): návrat ke starší verzi může tuto zálohu potřebovat.

## Co umí

- **[Položky](https://denisvmedia.github.io/inventario/edge/cs/items/).** Každá položka má fotky, [umístění a oblast](https://denisvmedia.github.io/inventario/edge/cs/locations-and-areas/), [štítky](https://denisvmedia.github.io/inventario/edge/cs/tags/), [typ položky](https://denisvmedia.github.io/inventario/edge/cs/item-types/) s [vlastními poli](https://denisvmedia.github.io/inventario/edge/cs/custom-fields/), [prodejce](https://denisvmedia.github.io/inventario/edge/cs/sellers/) a ceny v několika měnách a dá se vytisknout jako stránka nebo jako QR štítek.
- **[Přidání z fotek a účtenek](https://denisvmedia.github.io/inventario/edge/cs/getting-started/#fill-with-ai).** Když má server nastaveného poskytovatele AI, vyplní novou položku podle fotky nebo účtenky; můžete také [přidat více položek ze souborů](https://denisvmedia.github.io/inventario/edge/cs/items/#add-items-from-files) a koncepty dokončit ve [Schránce](https://denisvmedia.github.io/inventario/edge/cs/inbox/).
- **[Dokumenty](https://denisvmedia.github.io/inventario/edge/cs/files-and-photos/).** Účtenky, faktury a návody zůstávají u své položky a [Paperless-ngx nebo jiný systém může dokumenty posílat](https://denisvmedia.github.io/inventario/edge/cs/documents-from-other-systems/) přímo do Inventaria.
- **[Záruky, zápůjčky a údržba](https://denisvmedia.github.io/inventario/edge/cs/warranties-loans-maintenance/).** Vidíte, kterým položkám končí záruka, co jste zapůjčili a co potřebuje servis, a před každým termínem vám přijde připomínka e-mailem.
- **[Sestavy a analýzy](https://denisvmedia.github.io/inventario/edge/cs/reports/).** Součty skupiny podle typu a hodnoty a pojistná zpráva k tisku pro jednu položku nebo celé umístění.
- **[Sdílení](https://denisvmedia.github.io/inventario/edge/cs/groups-and-sharing/).** Oddělené inventáře ve skupinách, každá s vlastní měnou, a pozvánky pro další lidi s rolí, která určuje, co smějí dělat.
- **Vaše data.** Stáhněte si podepsanou [zálohu](https://denisvmedia.github.io/inventario/edge/cs/backup-and-restore/) a obnovte ji; smazané položky a soubory vrátíte z [koše](https://denisvmedia.github.io/inventario/edge/cs/trash/).
- **[Účet](https://denisvmedia.github.io/inventario/edge/cs/settings-and-account/).** Dvoufaktorové ověření, přehled přihlášených relací, [přihlášení přes Google, GitHub nebo OpenID Connect](https://denisvmedia.github.io/inventario/edge/cs/sign-in-providers/) a [API tokeny](https://denisvmedia.github.io/inventario/edge/cs/api-tokens/) pro skripty.
- **[Jazyky a zařízení](https://denisvmedia.github.io/inventario/edge/cs/settings-and-account/#appearance-and-preferences).** Aplikace je v angličtině, češtině a ruštině, má světlý a tmavý motiv a funguje i v telefonu.
- **Pro provozovatele.** Binární soubory pro Linux, macOS a Windows, kontejnerový obraz pro amd64 a arm64, Helm chart, PostgreSQL, soubory na disku nebo v S3, Azure Blob Storage či Google Cloud Storage, kontroly stavu, metriky pro Prometheus a více tenantů spravovaných z administrace. Viz [Vlastní hosting](https://denisvmedia.github.io/inventario/edge/cs/self-hosting/), [PRODUCTION.md (anglicky)](PRODUCTION.md) a [DEPLOYMENT.md (anglicky)](DEPLOYMENT.md).

<table>
  <tr>
    <td width="50%">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset=".github/readme/item-dark.png">
        <img src=".github/readme/item-light.png" alt="Snímek obrazovky položky Desktop PC: fotka, stav a počet dní do konce záruky, pod tím oblast, datum nákupu, ceny ve dvou měnách, sériové číslo a štítky.">
      </picture>
    </td>
    <td width="50%">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset=".github/readme/add-item-ai-dark.png">
        <img src=".github/readme/add-item-ai-light.png" alt="Snímek obrazovky dialogu Vyplnit pomocí AI s připravenou fotkou sluchátek a tlačítkem pro naskenování souborů.">
      </picture>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset=".github/readme/reports-dark.png">
        <img src=".github/readme/reports-light.png" alt="Snímek obrazovky Analýzy: co vyžaduje pozornost, součty položek, krytí zárukou, prošlých záruk a odhadované hodnoty a položky podle typu.">
      </picture>
    </td>
    <td width="50%">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset=".github/readme/phone-dark.png">
        <img src=".github/readme/phone-light.png" alt="Tři snímky obrazovky z telefonu: Všechny položky jako karty, položka Desktop PC a otevřená navigační nabídka.">
      </picture>
    </td>
  </tr>
</table>

## Rychlý start

Potřebujete Git a Docker s Docker Compose v2. Tyto příkazy spustí poslední vydání s ukázkovými daty na portu 3333:

```sh
git clone https://github.com/denisvmedia/inventario.git
cd inventario/example
./setup.sh --mode image --image-tag latest -y --seed
```

První spuštění stáhne obrazy a trvá zhruba minutu. Na konci skript vypíše e-mail správce a vygenerované heslo, které také uloží do `example/.env`. Otevřete <http://localhost:3333>, zvolte **Už mám účet** (v anglickém rozhraní **I already have an account**) a přihlaste se jimi.

Zastavíte ho příkazem `docker compose down` v adresáři `example/`; s volbou `-v` smažete i data. `./setup.sh --help` vypíše další volby, například vlastní e-mail, jiný port nebo sestavení ze zdrojového kódu. Soubor `docker-compose.yaml` v kořeni repozitáře je vývojové prostředí, které popisuje [DOCKER.md (anglicky)](DOCKER.md).

## Nasazení do provozu

| Způsob | Návod |
| --- | --- |
| Docker Compose na jednom stroji, z hotového obrazu nebo ze zdrojového kódu | [example/README.md (anglicky)](example/README.md) |
| Kubernetes s Helm chartem `oci://ghcr.io/denisvmedia/charts/inventario` | [PRODUCTION.md (anglicky)](PRODUCTION.md) |
| Binární soubor z vydání spouštěný přes systemd | [DEPLOYMENT.md (anglicky)](DEPLOYMENT.md) |
| Ze zdrojového kódu | [CONTRIBUTING.md (anglicky)](CONTRIBUTING.md#building) |

Nasazení potřebuje PostgreSQL, adresář nebo objektové úložiště pro soubory a poštovní službu pro e-maily k registraci, obnovení hesla a pozvánkám; doporučuje se Redis. Zbytek popisuje stránka [Vlastní hosting](https://denisvmedia.github.io/inventario/edge/cs/self-hosting/).

## Dokumentace

- [Uživatelská příručka](https://denisvmedia.github.io/inventario/cs/): práce s aplikací od první položky po zálohy, také v [angličtině](https://denisvmedia.github.io/inventario/) a [ruštině](https://denisvmedia.github.io/inventario/ru/).
- [Reference API](https://denisvmedia.github.io/inventario/edge/cs/api/): HTTP API, generované ze specifikace OpenAPI, která je součástí vydání.
- [Reference CLI (anglicky)](devdocs/cli.md): příkazy `inventario` pro tenanty, uživatele, systémové správce, workery a neúspěšné úlohy.
- [Provozní příručka pro produkci (anglicky)](PRODUCTION.md): vydání a nasazení do Kubernetes.
- [Nasazení na jeden server (anglicky)](DEPLOYMENT.md): instalace binárního souboru z vydání bez Kubernetes.
- [Obnova po havárii (anglicky)](devdocs/disaster-recovery.md): cíle obnovy, nácvik obnovy ze zálohy a postup v den výpadku.
- [Doručitelnost e-mailů (anglicky)](devdocs/email-deliverability.md): SPF, DKIM a DMARC pro odesílací doménu.
- [Provoz systémových správců (anglicky)](devdocs/admin-runbook.md): systémoví správci, auditní log a obnovení přístupu po zablokování.
- [Model hrozeb administrace (anglicky)](devdocs/security/admin-threat-model.md): bezpečnostní model administrace napříč tenanty.
- [Zásady logování (anglicky)](devdocs/logging.md): úrovně logů, názvy polí a co do logu nikdy nepatří.
- [Seznam změn (anglicky)](CHANGELOG.md): co se změnilo v jednotlivých vydáních, od nejnovějšího.

## Jazyky

Aplikace i uživatelská příručka jsou v angličtině, češtině a ruštině. Chcete-li pomoci s překladem příručky, přečtěte si oddíl [Translating a page v CONTRIBUTING.md (anglicky)](CONTRIBUTING.md#translating-a-page); texty aplikace jsou v [`frontend/src/i18n/locales/`](frontend/src/i18n/locales/).

## Přispívání

Příspěvky jsou vítány. [CONTRIBUTING.md (anglicky)](CONTRIBUTING.md) popisuje přípravu prostředí, kontroly a postup u pull requestů. Všichni zúčastnění dodržují [Kodex chování (anglicky)](CODE_OF_CONDUCT.md).

## Podpora

[SUPPORT.md (anglicky)](SUPPORT.md) uvádí, kde se ptát a co do dotazu napsat, aby odpověď pomohla.

## Bezpečnost

Zranitelnost nahlaste neveřejně podle [SECURITY.md (anglicky)](SECURITY.md), nikdy ne ve veřejném issue.

## Licence

Server a webová aplikace Inventario od [Denise Voytyuka](https://github.com/denisvmedia)
jsou šířeny pod [licencí MIT (anglicky)](LICENSE). Aplikace pro Android je šířena pod
[licencí PolyForm Strict 1.0.0 (anglicky)](apps/android/LICENSE).
[Vydání Android v0.1.0](https://github.com/denisvmedia/inventario/releases/tag/android/v0.1.0)
bylo zveřejněno pod licencí MIT.

Aplikace [Inventario](https://denisvmedia.github.io/inventario/edge/cs/ios/) a
[Inventario Admin](https://denisvmedia.github.io/inventario/edge/cs/ios-admin/)
pro iPhone a iPad jsou šířeny pod [licencí PolyForm Strict 1.0.0 (anglicky)](apps/apple/LICENSE).
