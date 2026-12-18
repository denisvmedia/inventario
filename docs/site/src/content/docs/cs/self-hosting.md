---
title: Vlastní hosting
description: Provozujte vlastní instanci Inventaria pomocí Docker Compose a najděte odkazy na příručky pro provozovatele.
sourceHash: "2e28660242eff068fb6171bd65420614c7dea009"
---

Inventario je open source, takže ho můžete provozovat na vlastním počítači nebo serveru a mít svůj inventář zcela pod kontrolou. Tato stránka vám pomůže začít a odkáže vás na podrobnější příručky pro provozovatele.

:::note[Vyžaduje to trochu technické zručnosti]
Vlastní hosting znamená, že aplikaci provozujete a udržujete sami. Měli byste si poradit s terminálem, Dockerem a úpravou konfiguračního souboru. Pokud to není nic pro vás, instance, kterou provozuje někdo jiný, funguje po přihlášení úplně stejně; viz [Začínáme](../getting-started/).
:::

## Rychlý start s Docker Compose {#quick-start-with-docker-compose}

Nejrychlejší způsob, jak Inventario vyzkoušet na vlastním počítači, je Docker Compose. Budete potřebovat [Docker](https://docs.docker.com/get-docker/) s Docker Compose a Git ke klonování repozitáře.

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

3. Otevřete `http://localhost:3333` a přihlaste se výchozími přihlašovacími údaji (`admin@example.com` / `Admin123`).

Úplný návod, včetně konfiguračních proměnných, umístění dat, upgradů a řešení problémů, najdete v souboru [QUICKSTART.md](https://github.com/denisvmedia/inventario/blob/master/QUICKSTART.md) v repozitáři.

:::caution[Před ostrým provozem změňte výchozí hodnoty]
Výchozí nastavení slouží jen k místnímu vyzkoušení. Než Inventario zpřístupníte v síti, nastavte vlastní `JWT_SECRET` a `FILE_SIGNING_KEY`, změňte heslo správce a zpřístupněte ho přes HTTPS. Rychlý start popisuje každý z těchto kroků.
:::

## Produkční provoz {#going-to-production}

Až vám rychlý start přestane stačit, vyberte příručku, která odpovídá tomu, jak chcete Inventario provozovat. Toto jsou směrodatné příručky pro provozovatele; tato stránka vás k nim jen nasměruje.

- **Docker Compose podrobně** – proměnné prostředí, trvalé uložení dat, externí PostgreSQL, cloudové úložiště a monitoring: [DOCKER.md](https://github.com/denisvmedia/inventario/blob/master/DOCKER.md).
- **Přímo na serveru / systemd** – spuštění binárního souboru přímo s vlastním PostgreSQL, tajnými klíči, e-mailem a Redisem: [DEPLOYMENT.md](https://github.com/denisvmedia/inventario/blob/master/DEPLOYMENT.md).
- **Příručka k vydání pro Kubernetes / Helm** – vytvoření vydání a nasazení do clusteru, včetně kroků pro upgrade a návrat k předchozí verzi: [PRODUCTION.md](https://github.com/denisvmedia/inventario/blob/master/PRODUCTION.md).
- **Doručitelnost e-mailů** – SPF, DKIM, DMARC a jak ověřit, že ověřovací e-maily a pozvánky skutečně dorazí do schránek: [devdocs/email-deliverability.md](https://github.com/denisvmedia/inventario/blob/master/devdocs/email-deliverability.md).
- **Poskytovatelé přihlášení** – přihlášení přes Google, GitHub nebo vlastního poskytovatele OpenID Connect, například Authelia: [Poskytovatelé přihlášení](../sign-in-providers/).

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

## Tarify předplatného {#subscription-plans}

Tarify předplatného jsou pozastavené, takže je server skrývá, dokud je provozovatel nezapne: uživatelé nevidí žádný odznak tarifu, žádný odkaz na upgrade ani stránku s tarify, karta v nastavení skupiny ukazuje jen to, co skupina obsahuje, a stránka tenanta v administraci nemá dlaždici Tarif. Zapnutí tyto obrazovky pouze znovu zobrazí. S Docker Compose nastavte v `.env` hodnotu `ENABLE_PLANS=true`; Compose ji předá serveru jako `INVENTARIO_RUN_ENABLE_PLANS`, což je proměnná, kterou nastavíte, když spouštíte binární soubor nebo obraz sami. Binární soubor přijímá také `--enable-plans` u příkazu `inventario run` a Helm chart má `features.plans`. Ani v jednom případě se neuplatňují žádné limity tarifů a kvóta úložiště skupiny ani e-maily s připomínkami k ní na tomto nastavení nezávisí.

## Kam dál {#where-to-next}

Když vaše instance běží, platí pro ni zbytek této příručky stejně jako pro hostovanou instanci:

- [Začínáme](../getting-started/): první přihlášení a prohlídka aplikace
- [Položky](../items/): přidávejte a uspořádávejte, co vlastníte
- [Nastavení a účet](../settings-and-account/): měna, profil a předvolby
- [Řešení problémů](../troubleshooting/): příznaky a řešení problémů, které se v praxi opravdu stávají

Našli jste chybu nebo máte otázku? Založte issue v [repozitáři na GitHubu](https://github.com/denisvmedia/inventario/issues).
