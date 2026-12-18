---
title: Řešení problémů
description: Příznaky a řešení problémů, které skutečně nastávají, ať na vlastním serveru, nebo na cizím.
sourceHash: "c12cff9a12366858bda4025c974be60d926da200"
---

Níže najdete problémy, na které lidé narazí jako první. Každý začíná tím, co vidíte,
ne tím, co je špatně, protože když sem přicházíte, znáte jen příznak.

Pokud server provozujete sami, vyplatí se nejdřív přečíst protokol: chyby
v konfiguraci téměř vždy jmenují nastavení, kterého se týkají.

```bash
docker compose logs inventario                       # Docker Compose
kubectl -n <namespace> logs deploy/<release>-inventario   # Kubernetes
```

Řádky jednoho neúspěšného požadavku najdete takto: otevřete vývojářské
nástroje prohlížeče, na kartě Network (Síť) najděte požadavek a zkopírujte
hlavičku jeho odpovědi `X-Request-ID`. Řádky, které server k tomuto požadavku
zapsal do protokolu, nesou stejnou hodnotu jako `request_id`, takže je
najdete, když ji v protokolu vyhledáte.

## Přihlášení a e-mail {#sign-in-and-email}

### Ověřovací e-mail nikdy nepřišel {#the-verification-email-never-arrived}

Příčiny seřazené podle toho, jak často se vyskytují:

1. **Server vůbec neposílá poštu.** Výchozí poskytovatel e-mailu je atrapa,
   která přijme každou zprávu a žádnou nedoručí. Existuje proto, aby vývojová
   instance nepotřebovala poštovní server, a je to nejčastější důvod, proč
   pošta na nové instalaci „nepřichází“. Zeptejte se toho, kdo server
   provozuje, zda je nastavený skutečný poskytovatel.
2. **Zpráva skončila ve spamu.** Než usoudíte, že vůbec nebyla odeslána,
   zkontrolujte složku se spamem. A kontrolujte ji i u další zprávy, nejde
   o ojedinělý případ.
3. **Odesílající doména není ověřená.** Provozovatelé: publikujte SPF, DKIM
   a DMARC pro doménu `email.from`.
   [Příručka k doručitelnosti](https://github.com/denisvmedia/inventario/blob/master/devdocs/email-deliverability.md)
   vás tím provede a ukáže, jak číst hlavičky testovací zprávy.

E-mail pro obnovení hesla nebo pozvánka, které nepřijdou, mají stejné tři
příčiny ve stejném pořadí.

Nový ověřovací odkaz získáte tak, že se přihlásíte e-mailem a heslem.
Přihlašovací stránka uvede, že účet není aktivní, a nabídne **Poslat nový
ověřovací odkaz**; stránka, kterou otevře, má vaši adresu už vyplněnou
a tlačítkem **Odeslat odkaz** nový odkaz pošlete. Stránka odpovídá stejně pro
každou adresu, takže neprozradí, zda nějaký účet čeká na potvrzení.
Registrace a žádosti o nový odkaz sdílejí limit tří požadavků za hodinu
z jedné IP adresy (u IPv6 z jedné sítě); poté vás stránka požádá, abyste to
zkusili znovu za hodinu.

### Ověřovací odkaz hlásí, že je neplatný nebo vypršel {#the-verification-link-says-it-is-invalid-or-expired}

Ověřovací odkaz platí 24 hodin a nový odkaz nahrazuje všechny dříve odeslané.
Během těchto 24 hodin odkaz, který už vaši adresu potvrdil, to při dalším
otevření uvede; potom hlásí neplatný odkaz jako každý jiný starý odkaz. Zkuste
se proto nejdřív přihlásit.

Pokud přihlášení uvede, že účet není aktivní, zvolte na stránce, kterou odkaz
otevřel, **Požádat o nový odkaz**, zadejte adresu, se kterou jste se
registrovali, a zvolte **Odeslat odkaz**. Otevřete odkaz z nejnovějšího
e-mailu.

### Odkaz potvrdil mou adresu, ale nemohu se přihlásit {#the-link-confirmed-my-address-but-i-cannot-sign-in}

Potvrzení adresy aktivuje účet jen tehdy, když to byl poslední krok. Pokud
správce váš účet deaktivoval nebo server schvaluje nové účty ručně, stránka
adresu potvrdí a uvede, že účet musí aktivovat správce. Obraťte se na správce
serveru.

### Nový účet nikdy nepotvrdil svou e-mailovou adresu {#a-new-account-never-confirmed-its-email-address}

Provozovatelé: na serveru, který přijímá registrace bez schválení, zůstává nový
účet neaktivní, dokud jeho vlastník neotevře odkaz v ověřovacím e-mailu.
V back office karta **Uživatelé** tenanta i stránka uživatele zobrazují takový
účet jako **Čeká na potvrzení e-mailu**, nikoli **Zablokovaný**, a filtr
**Pouze neaktivní** vypíše oba stavy. Na stránce uživatele
**Aktivovat bez potvrzení** umožní dotyčnému přihlásit se bez odkazu
a **Zablokovat uživatele** ponechá účet neaktivní, i když odkaz později otevře.
`inventario users get` a `inventario users list` ukazují stejný stav jako
**Awaits Email Confirmation**.

### Přihlášení funguje, ale hned mě odhlásí {#sign-in-works-then-immediately-signs-me-out}

Server je obvykle za proxy, která nepředává `X-Forwarded-Proto: https`.
Soubory cookie relace jsou označené jako `Secure`, prohlížeč je přes spojení,
které vypadá jako prosté HTTP, odmítne uložit a další požadavek pak přijde
bez přihlášení. Provozovatelé: zapněte tuto hlavičku na ingress controlleru nebo
reverzní proxy.

### Přihlášení mě po jednom či dvou pokusech odmítne s hláškou o omezení četnosti {#sign-in-refuses-me-with-a-rate-limit-message-after-one-or-two-tries}

Přihlášení povoluje 5 pokusů za 15 minut z jedné adresy a počítají se
i úspěšná přihlášení. U IPv6 platí limit pro celou síť, do které vaše adresa
patří (jejích prvních 64 bitů, obvykle jedna domácnost nebo kancelář), takže
ho sdílí více zařízení v ní. Když server neví, která proxy před ním stojí,
považuje každý požadavek za požadavek z proxy, takže všichni uživatelé sdílejí
těch 5 pokusů a několik lidí, kteří se přihlásí krátce po sobě, je vyčerpá za
všechny. **Aktivní relace** pak ukazují u každého zařízení stejnou IP adresu.
Počkejte 15 minut a přihlaste se znovu.

Provozovatelé: nastavte `app.trustedProxies` v Helm chartu, nebo
`INVENTARIO_RUN_TRUSTED_PROXIES`, na rozsah adres vašeho ingress controlleru
nebo reverzní proxy.
[Příručka pro produkční nasazení](https://github.com/denisvmedia/inventario/blob/master/PRODUCTION.md#b8-ingress--tls)
uvádí, co nastavit pro k3s a jiné ingress controllery a jak to ověřit.

### Odhlásilo mě to a přihlášení hlásí, že můj web Inventario je pozastavený {#i-was-signed-out-and-sign-in-says-my-inventario-site-is-suspended}

Přihlašovací stránka uvádí „Web Inventario, ke kterému tento účet patří, je
pozastavený“. Provozovatel serveru pozastavil tenanta, ke kterému váš účet
patří. Dokud je pozastavený, jsou všichni jeho uživatelé odhlášeni a nikdo se
nemůže přihlásit, použít API token ani stáhnout export osobních dat. Inventario
během pozastavení neposílá e-maily s připomínkami, o úložišti, týdenní souhrny
ani e-maily o exportech. Vaše položky a soubory zůstanou zachovány. Obraťte se
na správce serveru; jakmile tenanta znovu aktivuje, přihlaste se znovu
a vytvořte nové API tokeny, protože pozastavení ty staré zrušilo. Připomínky,
které jsou stále aktuální, se odešlou po opětovné aktivaci.

Provozovatel tenanta pozastaví také tehdy, když ho maže: tenant zůstane
pozastavený, dokud mazání neskončí, a pak účty v něm zmizí.

Provozovatelé: tenanty pozastavujete, znovu aktivujete a mažete v back office
na stránce tenanta;
[příručka pro správce](https://github.com/denisvmedia/inventario/blob/master/devdocs/admin-runbook.md)
popisuje pravidla.

### Přihlášení přes Google, GitHub nebo jednotné přihlášení mě vrátí na přihlašovací stránku {#signing-in-with-google-github-or-single-sign-on-brings-me-back-to-the-sign-in-page}

Přihlašovací stránka pak zobrazí zprávu s důvodem:

- **„Tento server nepřijímá nové účty.“** Tento účet u poskytovatele ani jeho
  e-mailovou adresu zatím žádný účet Inventario nepoužívá, takže by přihlášení
  účet vytvořilo, a tento server nové registrace nepřijímá. Přihlášení přes
  poskytovatele funguje pro účty, které už existují. Pokud jste dostali
  pozvánku, otevřete odkaz z ní a zaregistrujte se pomocí e-mailu a hesla;
  poskytovatele můžete propojit později v nastavení
  [Předvolby → Soukromí a zabezpečení](../settings-and-account/#connected-accounts).
- **„Účet byl vytvořen. Přihlásit se budete moci, až ho schválí správce.“**
  Tento server schvaluje nové účty ručně. Váš účet i propojení s poskytovatelem
  už existují. Jakmile správce účet aktivuje, stejné tlačítko vás přihlásí.
- **„Tento účet je deaktivovaný nebo ještě čeká na schválení správcem.“**
  Obraťte se na správce serveru.
- **„Poskytovatel přihlášení tuto e-mailovou adresu neověřil.“** Ověřte adresu
  v nastavení svého účtu u poskytovatele a zkuste to znovu.
- **„Poskytovatel přihlášení vrátil profil, který Inventario nemůže použít.“**
  Zaregistrujte se místo toho pomocí e-mailu a hesla.
- **„Tento účet patří k jinému webu Inventario.“** Otevřete adresu, na které
  jste se registrovali, a přihlaste se tam.
- **„Přihlášení přes *název* se nezdařilo.“** Inventario se nemohlo spojit
  s poskytovatelem jednotného přihlášení. Provozovatelé: důvod je
  v protokolu; viz
  [Poskytovatelé přihlášení](../sign-in-providers/#your-own-openid-connect-provider).

Provozovatelé: registrace přes Google, GitHub nebo jednotné přihlášení se řídí
stejným režimem registrace jako registrační formulář. V režimu `closed` jsou
odmítnuty, v režimu `approval` zůstane nový účet neaktivní, dokud jej správce
neaktivuje, a v režimu `open` je aktivní okamžitě (poskytovatel už e-mailovou
adresu ověřil). Režim nastavíte příkazem `inventario tenants update <tenant>
--registration-mode=open|approval|closed`.

### Aplikace se nenačte nebo přihlášení selže, ačkoli zadáváte správné údaje {#the-app-does-not-load-or-sign-in-fails-although-your-details-are-right}

Problém může být v tom, že server neběží, a ne na vaší straně. Pokud
přihlašovací stránka pod formulářem ukazuje odkaz **Stav služby**, otevřete
ho: vede na stránku, kde provozovatel serveru uvádí, zda server běží. Ne každý
server ji má; pokud ji nemá, zeptejte se správce serveru. Když se nenačte ani
samotná přihlašovací stránka, neběží server nebo síť před ním, a opravit to
může jen jeho správce.

Provozovatelé: [Vlastní hosting, „Sledování instance“](../self-hosting/#monitoring-your-instance)
ukazuje, jak dostat upozornění, když server neběží, a jak přidat odkaz
**Stav služby**.

## Přidávání a úprava položek {#adding-and-editing-items}

### „Vyplnit pomocí AI“ se nenabízí nebo hlásí, že skenování pomocí AI není k dispozici {#fill-with-ai-is-not-offered-or-says-ai-scanning-is-not-available}

Skenování pomocí AI funguje, jen když má vaše skupina poskytovatele AI: vlastního
poskytovatele skupiny, organizace nebo serveru. Každý sken stojí peníze,
takže ve výchozím stavu žádný nastavený není, a správce skupiny může skenování
pro skupinu také vypnout. Bez poskytovatele se formulář položky otevře rovnou
na polích k ručnímu vyplnění a uvede, že skenování pomocí AI není k dispozici.

Když organizace skupinám volbu dovoluje, může správce nebo vlastník skupiny
přidat vlastního poskytovatele skupiny (viz
[Volba skenování pomocí AI pro skupinu](../groups-and-sharing/#choose-the-groups-ai-scanning)).
Jinak se obraťte na správce serveru.

Provozovatelé: nastavte `aivision.provider` na `anthropic` nebo `openai`
a zadejte odpovídající klíč, nebo dejte organizaci vlastní poskytovatele na
její kartě **AI** v back office. `mock` vrací deterministický připravený
výsledek bez síťového volání, což se hodí k vyzkoušení celého postupu.

### Skenování pomocí AI hlásí překročení limitu četnosti {#the-ai-scan-says-i-have-been-rate-limited}

Počet skenů na uživatele a hodinu je omezený, aby byly náklady pod
kontrolou. Limit počítá skeny za poslední hodinu, takže se postupně
uvolňuje, jak starší skeny z této hodiny vypadávají; mezitím vyplňte
formulář ručně. Nic se neztratí: ruční
formulář má všechna pole, která by sken vyplnil.

### Nahrání souboru selže {#a-file-upload-fails}

Velikost nahrávaných souborů je omezená (ve výchozím stavu 1 GB a váš
provozovatel může limit snížit). Soubor nad limitem je odmítnut, nikoli
oříznut.

Pokud je soubor s dostatečnou rezervou pod limitem a nahrání přesto selže,
obvyklou příčinou je proxy před serverem s vlastním, menším limitem; nginx má
výchozí limit 1 MB. Provozovatelé: zvyšte
`nginx.ingress.kubernetes.io/proxy-body-size` nebo odpovídající nastavení
vaší proxy na limit aplikace.

## Zálohy a obnovení {#backups-and-restore}

### Obnovení nedopadlo podle očekávání {#the-restore-did-not-do-what-i-expected}

Obnovení má tři strategie a liší se právě v tom podstatném:

- **Sloučit a přidat** přidá, co je nové, a existující záznamy ponechá, jak
  jsou.
- **Sloučit a aktualizovat** přidá, co je nové, a existující záznamy na místě
  aktualizuje.
  Obě ponechají vše ostatní beze změny.
- **Úplné nahrazení** nejprve vymaže cílový rozsah. Úplně všechno: položky bez
  oblasti, soubory připojené k umístění nebo oblasti, samostatné soubory
  i Koš. Potom obnoví data ze zálohy.

Úplné nahrazení je správná volba, když chcete, aby záloha platila jako jediný
skutečný stav, a nesprávná, když jste chtěli k existujícím datům něco přidat.

**Zkušební běh je ve výchozím stavu zapnutý; poprvé ho nechte zapnutý.**
Vytvoří stejnou podrobnou zprávu po krocích jako skutečný běh, nic nezmění
a je jediným způsobem, jak zjistit, co „úplné nahrazení“ pro vaše data znamená,
dřív než se to skutečně stane. Přečtěte si zprávu a pak zkušební běh vypněte.

Celý postup popisuje stránka [Zálohování a obnovení](../backup-and-restore/).

### Obnovený soubor nejde stáhnout {#a-restored-file-will-not-download}

Archiv nese metadata souborů a jejich obsah odděleně. Pokud obsah v původním
úložišti v době vytvoření zálohy chyběl, obnovení vytvoří záznam, který
neodkazuje na nic. Protokol obnovení takové případy označí; vyplatí se ho
přečíst pozorně, ne jen přelétnout.

## Provoz vlastního serveru {#running-your-own-server}

### Pody se nespustí: ImagePullBackOff {#pods-will-not-start-imagepullbackoff}

Značka obrazu, kterou chart vyhodnotí, neexistuje. Porovnejte `appVersion`
chartu s [publikovanými vydáními](https://github.com/denisvmedia/inventario/releases),
nebo značku zadejte explicitně:

```bash
helm upgrade --install inventario ./helm/inventario \
  -n inventario -f values-prod.yaml --set image.tag=vX.Y.Z
```

### Kontejner se spustí a skončí s chybou kvůli heslu správce {#the-container-starts-and-exits-complaining-about-the-admin-password}

Když nastavení zakládá správce, prochází jeho počáteční heslo stejnými
[pravidly](../getting-started/#create-your-account) jako každé jiné: 8 až 256
znaků, a nesmí to být běžné heslo, slovo „inventario“, e-mail nebo jméno
správce ani jednoduchý vzor. Heslo, které pravidly neprojde, zastaví nastavení
dřív, než vznikne první uživatel, a to vypadá jako kontejner, který nenaběhne;
pravidlo je uvedené v logu. Jakmile správce existuje, nastavení jeho heslo
nemění a u nastaveného hesla kontroluje jen délku.

### Server se při spuštění zastaví: „cannot read the password blocklist file“ {#the-server-stops-at-start-cannot-read-the-password-blocklist-file}

Je nastavený [další seznam odmítaných hesel](../self-hosting/#refuse-more-passwords)
a server nemůže otevřít nebo přečíst soubor, který uvádí. Zkontrolujte cestu
uvnitř kontejneru, že je soubor připojený a čitelný, a u názvu končícího na
`.gz`, že jde o soubor gzip. Když nastavení odeberete, server poběží jen se
zabudovaným seznamem.

### Server odmítá URL databáze: „has an @ after the host“ {#the-server-refuses-the-database-url-has-an--after-the-host}

Pokud heslo k databázi obsahuje znak, který má v URL zvláštní význam, URL
na něm předčasně skončí. V `postgres://app:12/secret@db/inventario` ukončí znak `/` část
s hostitelem a zbytek hesla se stane názvem databáze. Server i každý příkaz
`inventario db` takovou URL odmítnou dřív, než se připojí.

V hesle v `--db-dsn` (`INVENTARIO_DB_DSN`) zakódujte `/`, `?` a `#` procentovým
kódováním jako `%2F`, `%3F` a `%23`. Z výše uvedené URL se stane
`postgres://app:12%2Fsecret@db/inventario`. Zakódovat jen `@` nepomůže: část
s hostitelem stále končí u `/`. Doslovný znak `@` v názvu databáze nebo
v hodnotě parametru dotazu se zapisuje jako `%40`.

### Vše funguje, ale po každém restartu jsou data pryč {#everything-works-then-every-restart-loses-the-data}

Server přešel na databázi v paměti. Tento backend slouží k vyzkoušení a po
zastavení procesu všechno zapomene.

Stává se to, když adresa databáze není nastavená pod názvem, který program
čte: `--db-dsn` nebo `INVENTARIO_DB_DSN`, bez `RUN_` v názvu, na rozdíl od
většiny nastavení serveru. Bez nich server použije `memory://`. Protokol při
spuštění ukazuje `db_dsn`, který server otevřel. S Docker Compose ji sami
nenastavujete:
[`docker-compose.yaml`](https://github.com/denisvmedia/inventario/blob/master/docker-compose.yaml)
sestaví `INVENTARIO_DB_DSN` z hodnot `POSTGRES_*` v `.env`.

### Migrace selhala a nasazení se zaseklo {#a-migration-failed-and-the-deploy-is-stuck}

Nejdřív si přečtěte protokol migrace: chyba obvykle uvádí příkaz SQL. Čtyři
konkrétní případy:

- **Chybějící rozšíření PostgreSQL.** Na `pg_trgm` stojí vyhledávací indexy
  a vytváří ho `inventario db bootstrap`, ne řetězec migrací. Pokud bootstrap
  vynecháte nebo ho spustíte pod rolí bez potřebných práv, řetězec na tom
  selže. Migrátor to kontroluje předem a uvede název rozšíření.
- **Migrace zaznamenaná jako nedokončená (dirty).** Předchozí pokus v migraci
  selhal a migrátor ji sám znovu nespustí: vrátila by se stejná chyba, nebo
  může být schéma mezi dvěma stavy. Tady musí člověk odstranit příčinu
  a sladit schéma se souborem migrace; opakování stav nevyřeší.
  `inventario db migrate up` skončí se stavovým kódem 3 a nasazení se místo
  dalších pokusů zastaví. Migrace, která selže na konfliktu s jinou
  relací (deadlock, chyba serializace nebo zámek, na který čekala příliš
  dlouho), jako nedokončená nezůstane: její transakce se vrátí zpět, migrátor
  na pokus zapomene a další pokus nasazení migraci spustí znovu.
- **Historie migrací, která neodpovídá vydání.** Databáze eviduje migrace,
  které vydání nedokáže vysvětlit: novější vydání ji migrovalo, ale některá
  migrace tohoto vydání chybí, soubor použité migrace se změnil, nebo se
  databáze a vydání neshodnou na pořadí. Chyba uvádí migraci,
  `inventario db migrate up` skončí se stavovým kódem 4 a nasazení se místo
  dalších pokusů zastaví, protože další pokus by skončil stejně.
  Nasaďte vydání, jehož migrace databáze eviduje, nebo obnovte zálohu
  vytvořenou před upgradem.
- **Připojení souborů jsou stále ve starých sloupcích.** Verze v0.2.x
  ukládaly připojení každého souboru do sloupců tabulky `files` a v0.3.0 je při
  spuštění přesouvá do vlastní tabulky. v0.4.0 tyto sloupce odstraňuje, takže
  se její migrátor zastaví dřív, než cokoli změní, pokud v nich některý soubor
  ještě má hodnotu, a uvede kolik. Stává se to, když server verzi v0.3.0
  přeskočil nebo ji opustil dřív, než přesun skončil. Provozujte v0.3.0, dokud
  přesun neskončí, a pak upgradujte znovu;
  [PRODUCTION.md](https://github.com/denisvmedia/inventario/blob/master/PRODUCTION.md)
  (část „Upgrading from v0.3.x“) obsahuje dotaz, podle kterého poznáte, že je
  přesun hotový.

[README chartu](https://github.com/denisvmedia/inventario/blob/master/helm/inventario/README.md#database-migrations)
popisuje, co se kdy spouští, jak si před nasazením zobrazit čekající migrace
a proč je vrácení schématu zpět jen zřídka správný krok.

### Protokol varuje před blacklistem nebo omezovačem četnosti v paměti {#log-warns-about-an-in-memory-blacklist-or-rate-limiter}

Provozujete více než jednu repliku bez Redisu, takže každá replika si drží
vlastní stav: token zrušený na jedné replice jiná replika přijímá, dokud
nevyprší. Nastavte Redis, nebo provozujte jedinou repliku.

## Pořád si nevíte rady {#still-stuck}

[SUPPORT.md](https://github.com/denisvmedia/inventario/blob/master/SUPPORT.md)
uvádí, kde se ptát a co přiložit, aby odpověď byla užitečná. Stručně: jak jste
Inventario nainstalovali, jakou verzi používáte a protokol serveru z doby
kolem chyby, bez tajných údajů.
