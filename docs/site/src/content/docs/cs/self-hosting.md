---
title: Vlastní hosting
description: Provozujte vlastní instanci Inventaria pomocí Docker Compose a najděte odkazy na příručky pro provozovatele.
sourceHash: "5c4b5ebd18fe6f31fafa253e57eb41f6630fa2f5"
---

Inventario je open source, takže ho můžete provozovat na vlastním počítači nebo serveru a mít svůj inventář zcela pod kontrolou. Tato stránka vám pomůže začít a odkáže vás na podrobnější příručky pro provozovatele.

:::note[Vyžaduje to trochu technické zručnosti]
Vlastní hosting znamená, že aplikaci provozujete a udržujete sami. Měli byste si poradit s terminálem, Dockerem a úpravou konfiguračního souboru. Pokud to není nic pro vás, instance, kterou provozuje někdo jiný, funguje po přihlášení úplně stejně; viz [Začínáme](../getting-started/).
:::

## Rychlý start s Docker Compose {#quick-start-with-docker-compose}

Nejrychlejší způsob, jak Inventario vyzkoušet na vlastním počítači, je Docker Compose. Budete potřebovat [Docker](https://docs.docker.com/get-docker/) s Docker Compose a Git ke klonování repozitáře.

:::caution[Zkušební instance je dostupná z jiných počítačů]
Soubor Compose zpřístupní aplikaci (port 3333), PostgreSQL (5432), Redis (6379)
a schránku Mailpit (8025) na všech síťových rozhraních, se známými výchozími
hesly správce a databáze. Redis nemá žádné heslo a kdokoli, kdo otevře Mailpit,
si přečte každý e-mail, který aplikace pošle, včetně odkazů pro obnovení hesla.
Na počítači, ke kterému se mohou připojit jiní, dejte před prvním spuštěním
tyto řádky do souboru `.env` vedle `docker-compose.yaml`, aby se mohl připojit
jen tento počítač:

```bash
INVENTARIO_PORT=127.0.0.1:3333
POSTGRES_PORT=127.0.0.1:5432
REDIS_PORT=127.0.0.1:6379
MAILPIT_UI_PORT=127.0.0.1:8025
```

Firewall jako ufw tu nepomůže: Docker vede provoz na porty, které zpřístupní,
mimo něj.
:::

1. Naklonujte repozitář:

   ```bash
   git clone https://github.com/denisvmedia/inventario.git
   cd inventario
   ```

2. Spusťte vše:

   ```bash
   docker-compose up -d
   ```

   První spuštění trvá několik minut: sestaví se obraz, připraví PostgreSQL, proběhnou migrace a vytvoří se výchozí uživatel s rolí správce.

3. Otevřete `http://localhost:3333` a přihlaste se výchozími přihlašovacími údaji (`admin@example.com` / `Change-Me-Admin-1`).

Úplný návod, včetně konfiguračních proměnných, umístění dat, upgradů a řešení problémů, najdete v souboru [QUICKSTART.md](https://github.com/denisvmedia/inventario/blob/master/QUICKSTART.md) v repozitáři.

:::caution[Před ostrým provozem změňte výchozí hodnoty]
Výchozí nastavení slouží jen k místnímu vyzkoušení. Než Inventario zpřístupníte v síti, nastavte vlastní `JWT_SECRET` a `FILE_SIGNING_KEY`, změňte heslo správce a zpřístupněte ho přes HTTPS. Rychlý start popisuje každý z těchto kroků. Nastavte také pevný [podpisový klíč záloh](#the-backup-signing-key).
:::

## Produkční provoz {#going-to-production}

Až vám rychlý start přestane stačit, vyberte příručku, která odpovídá tomu, jak chcete Inventario provozovat. Toto jsou směrodatné příručky pro provozovatele; tato stránka vás k nim jen nasměruje.

- **Docker Compose podrobně** – proměnné prostředí, trvalé uložení dat, externí PostgreSQL, cloudové úložiště a monitoring: [DOCKER.md](https://github.com/denisvmedia/inventario/blob/master/DOCKER.md).
- **Přímo na serveru / systemd** – spuštění binárního souboru přímo s vlastním PostgreSQL, tajnými klíči, e-mailem a Redisem: [DEPLOYMENT.md](https://github.com/denisvmedia/inventario/blob/master/DEPLOYMENT.md).
- **Příručka k vydání pro Kubernetes / Helm** – vytvoření vydání a nasazení do clusteru, včetně kroků pro upgrade a návrat k předchozí verzi: [PRODUCTION.md](https://github.com/denisvmedia/inventario/blob/master/PRODUCTION.md).
- **Doručitelnost e-mailů** – SPF, DKIM, DMARC a jak ověřit, že ověřovací e-maily a pozvánky skutečně dorazí do schránek: [devdocs/email-deliverability.md](https://github.com/denisvmedia/inventario/blob/master/devdocs/email-deliverability.md).
- **Poskytovatelé přihlášení** – přihlášení přes Google, GitHub nebo vlastního poskytovatele OpenID Connect, například Authelia: [Poskytovatelé přihlášení](../sign-in-providers/).
- **Administrace v telefonu** – tenanti, uživatelé a nedokončené úlohy v aplikaci pro provozovatele: [Inventario Admin pro Android](../android-admin/).

:::caution[Pošta, která skončí ve spamu, je chyba, kterou nevidíte]
Inventario posílá e-maily k ověření adresy, k obnovení hesla a s pozvánkami.
Uživatel, který je nikdy neuvidí, to obvykle vzdá, místo aby vám dal vědět.
Než kohokoli pozvete, vyplatí se udělat dvě věci: nahradit výchozího
poskytovatele e-mailu (je to atrapa, která potichu zahodí každou zprávu)
a publikovat SPF, DKIM a DMARC pro odesílající doménu. Výše odkázaná příručka
k doručitelnosti vás provede obojím, včetně toho, jak číst hlavičky testovací
zprávy.
:::

:::tip[Zálohujte svá data]
Ať zvolíte kteroukoli cestu, nastavte si včas pravidelné zálohy databáze a nahraných souborů. Inventario má také vlastní přenositelný formát exportu; jak se zálohuje přímo v aplikaci, popisuje stránka [Zálohování a obnovení](../backup-and-restore/).
:::

## Podpisový klíč záloh {#the-backup-signing-key}

Server každou [zálohu](../backup-and-restore/), kterou vytvoří, podepíše svým
podpisovým klíčem záloh a naimportuje jen zálohu, kterou tento klíč ověří. Když
klíč není nastavený, server si při každém spuštění vytvoří nový a zálohy, které
vytvořil dřív, pak odmítá. Nastavte pevný klíč dřív, než se někdo začne na
zálohy spoléhat, a uložte ho k ostatním tajným klíčům. Záloha vytvořená na
jiném serveru se naimportuje jen tehdy, když oba servery používají stejný klíč.

Při použití Docker Compose zapište klíč do souboru `.env` vedle
`docker-compose.yaml` a znovu spusťte `docker-compose up -d`:

```bash
# 64 hexadecimálních znaků, například z `openssl rand -hex 32`
BACKUP_SIGNING_KEY=<váš klíč>
```

V Helm chartu nastavte `secrets.backupSigningKey` nebo klíč
`INVENTARIO_RUN_BACKUP_SIGNING_KEY` v Secretu, na který odkazuje
`secrets.existingSecret`. Jinak nastavte proměnnou
`INVENTARIO_RUN_BACKUP_SIGNING_KEY`, `--backup-signing-key` u příkazu
`inventario run` nebo `backup_signing_key` v sekci `run` konfiguračního
souboru.

Server bez pevného klíče při každém spuštění vypíše klíč, který si vytvořil,
jako `INVENTARIO_RUN_BACKUP_SIGNING_KEY=...` do svého výstupu
(`docker-compose logs inventario`). Chcete-li zachovat zálohy vytvořené od
posledního spuštění, nastavte klíč, který server tehdy vypsal. Zálohu
podepsanou jiným klíčem naimportujete, když ji aktuálním klíčem znovu
podepíšete příkazem `inventario backup resign <soubor>`, který potřebuje jen
aktuální klíč; znovu podepisujte jen soubor, kterému důvěřujete.

## Odmítání dalších hesel {#refuse-more-passwords}

Inventario odmítá [běžná hesla](../getting-started/#create-your-account) podle
zabudovaného seznamu asi 144 000 hesel: 100 000 nejčastějších hesel z uniklého
souboru 10 milionů hesel, který shromáždil Mark Burnett, a 100 000 hesel, která
britské National Cyber Security Centre zveřejnilo z Have I Been Pwned. Chcete-li
odmítat další, třeba název vaší organizace a jejích produktů nebo větší
uniklý seznam, dejte serveru jejich soubor:

- proměnná `INVENTARIO_PASSWORD_BLOCKLIST_FILE`, `--password-blocklist-file`
  nebo klíč `password_blocklist_file` na nejvyšší úrovni konfiguračního
  souboru;
- text v UTF-8, jedno heslo na řádek. Prázdné řádky se přeskakují a na
  velikosti písmen nezáleží. Soubor, jehož název končí na `.gz`, se čte jako
  gzip.

Soubor doplňuje zabudovaný seznam a na jeho položky se vztahují stejné
varianty: položka `acme` odmítne i `Acme2024!` a `acme` napsané s klávesnicí
přepnutou na ruštinu. Položka kratší než čtyři znaky se neuplatní nikdy:
heslo má aspoň 8 znaků a číslice nebo symboly pravidlo pomine, jen když
zbudou aspoň čtyři. `inventario run` soubor načte při spuštění a do logu
zapíše, kolik hesel obsahuje; každé zabere 8 bajtů paměti, takže 10 milionů
zabere asi 80 MB. Soubor, který nejde přečíst, server zastaví. Stejné nastavení
berou i příkazy, které nastavují hesla: `inventario users create`,
`users update`, `backoffice bootstrap` a `db migrate data`.

S Docker Compose soubor připojte a proměnnou nastavte v
`docker-compose.override.yaml`:

```yaml
services:
  inventario:
    volumes:
      - ./password-blocklist.txt.gz:/etc/inventario/password-blocklist.txt.gz:ro
    environment:
      INVENTARIO_PASSWORD_BLOCKLIST_FILE: /etc/inventario/password-blocklist.txt.gz
```

S Helm chartem ho připojte přes `extraVolumes` a `extraVolumeMounts`
a proměnnou nastavte přes ConfigMap v `extraEnvFrom`.

`extraEnvFrom` dosáhne jen na Deploymenty serveru a výše uvedený override
jen na službu `inventario`. Kroky nastavení (setup Joby chartu,
`inventario-init-data` v Compose) běží bez doplňkového seznamu; jen vytvářejí
administrátora a operátora back office z hesel, která sami nastavíte,
a zabudovaný seznam se na ně dál vztahuje.

## Sledování instance {#monitoring-your-instance}

Když server nefunguje, vaši uživatelé to zjistí jako první a nepoznají, zda jde
o výpadek, nebo o problém na jejich straně. Externí monitoring to místo toho
oznámí vám a stavová stránka jim.

### Co hlásí kontroly stavu {#what-the-health-checks-report}

Server odpovídá na dvě kontroly stavu na stejné adrese a portu jako aplikace,
například `https://inventario.example.com/readyz`. Obsluhuje je také na portu
pro sondy, ve výchozím stavu `3334` (`--probe-addr`), který může zůstat mimo
veřejnou síť.

- `/healthz` odpovídá `200` s `{"status":"alive"}`, dokud proces obsluhuje
  HTTP. Nic dalšího nekontroluje.
- `/readyz` kontroluje databázi a spojení s Redisem, která server používá pro
  zneplatněné relace, limity počtu požadavků a tokeny CSRF, jedno po druhém,
  celkem do 5 sekund. Odpovídá `200` s `"status":"ready"`, když všechna
  odpovídají, a `503` s `"status":"not_ready"`, když některé neodpovídá. Objekt
  `checks` uvádí u `database` a `redis` hodnotu `ok` (s latencí), `error`, nebo
  `skipped`, když server Redis nepoužívá. Příčina selhání jde do protokolu
  serveru, ne do odpovědi.

Sledujte `/readyz`: selže, když je server nedostupný, a také když běží, ale
nemůže se spojit se svou databází, což je výpadek, kterého si uživatelé
všimnou.

### Sledujte ho zvenčí {#watch-it-from-outside}

Monitoring spusťte mimo síť, ve které server běží, aby zachytil i nefunkční
proxy, prošlý certifikát nebo ztracené připojení. Poslouží jakákoli služba,
která dotazuje adresu HTTP a upozorní na jinou odpověď než `200`; obě kontroly
odpovídají na `GET` i `HEAD`. Několik běžných možností:

- [Upptime](https://upptime.js.org/) kontroluje adresu z GitHub Actions ve
  vašem repozitáři, při výpadku tam založí issue a publikuje stavovou stránku
  na GitHub Pages.
- [UptimeRobot](https://uptimerobot.com/) a podobné hostované služby dotazují
  adresu každých několik minut, pošlou upozornění e-mailem nebo do chatu
  a mohou publikovat stavovou stránku.
- [Healthchecks.io](https://healthchecks.io/) upozorní, když přestane přicházet
  pravidelný ping. Spojte ho s úlohou cron na jiném počítači, která ho pingne
  jen tehdy, když uspěje `curl -fsS https://inventario.example.com/readyz`.
- V Kubernetes už Helm chart směruje sondu liveness na `/healthz` a sondu
  readiness na `/readyz`. Ty restartují pod nebo ho vyřadí z provozu, ale
  nikoho neupozorní a nevidí ingress ani síť mimo cluster. Upozornění zevnitř
  clusteru popisuje
  [PRODUCTION.md, „Monitoring & alerting“](https://github.com/denisvmedia/inventario/blob/master/PRODUCTION.md#b10-monitoring--alerting--required-go-live-gate).

### Ověřte, že upozornění dorazí {#make-sure-the-alert-reaches-you}

Posílejte upozornění do kanálu, který čtete každý den, například na e-mail, do
chatu nebo do telefonu. Pak ho jednou vyzkoušejte: v klidné hodině zastavte
server nebo nasměrujte monitoring na port, na kterém nic neposlouchá, a ověřte,
že upozornění dorazí. Neexistující cesta testem není: server na ni odpoví
úvodní stránkou aplikace a `200`.

### Ukažte uživatelům stavovou stránku {#show-your-users-the-status-page}

Když nastavíte adresu stavové stránky, přihlašovací obrazovky pod formulářem
ukážou odkaz **Stav služby**, který stránku otevře na nové kartě. Stavovou
stránku hostujte jinde než na serveru Inventaria, jinak přestane fungovat
spolu s ním.

- Docker Compose: `STATUS_PAGE_URL=https://status.example.com` v `.env`.
- Binární soubor nebo obraz: `--status-page-url` u příkazu `inventario run`,
  proměnná `INVENTARIO_RUN_STATUS_PAGE_URL` nebo `status_page_url` v sekci
  `run` konfiguračního souboru.
- Helm: `app.statusPageUrl`.

Adresa musí být absolutní URL `http` nebo `https` bez uživatelského jména
a hesla; s čímkoli jiným se server odmítne spustit. Když ji necháte prázdnou,
žádný odkaz se nezobrazí.

Odkaz obsluhuje samo Inventario, takže pomůže, když se přihlašovací stránka
načte, ale přihlášení selže. Když server neběží vůbec, nenačte se ani
přihlašovací stránka, proto uživatelům dejte adresu stavové stránky i přímo,
například ve zprávě, kterou posíláte s pozvánkou.

## Tarify předplatného {#subscription-plans}

Tarify předplatného jsou pozastavené, takže je server skrývá, dokud je provozovatel nezapne: uživatelé nevidí žádný odznak tarifu, žádný odkaz na upgrade ani stránku s tarify, karta v nastavení skupiny ukazuje jen to, co skupina obsahuje, a stránka tenanta v administraci nemá dlaždici Tarif. Zapnutí tyto obrazovky pouze znovu zobrazí. S Docker Compose nastavte v `.env` hodnotu `ENABLE_PLANS=true`; Compose ji předá serveru jako `INVENTARIO_RUN_ENABLE_PLANS`, což je proměnná, kterou nastavíte, když spouštíte binární soubor nebo obraz sami. Binární soubor přijímá také `--enable-plans` u příkazu `inventario run` a Helm chart má `features.plans`. Ani v jednom případě se neuplatňují žádné limity tarifů a kvóta úložiště skupiny ani e-maily s připomínkami k ní na tomto nastavení nezávisí.

## Kam dál {#where-to-next}

Když vaše instance běží, platí pro ni zbytek této příručky stejně jako pro hostovanou instanci:

- [Začínáme](../getting-started/): první přihlášení a prohlídka aplikace
- [Položky](../items/): přidávejte a uspořádávejte, co vlastníte
- [Nastavení a účet](../settings-and-account/): měna, profil a předvolby
- [Řešení problémů](../troubleshooting/): příznaky a řešení problémů, které se v praxi opravdu stávají

Našli jste chybu nebo máte otázku? Založte issue v [repozitáři na GitHubu](https://github.com/denisvmedia/inventario/issues).
