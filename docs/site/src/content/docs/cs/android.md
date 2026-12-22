---
title: Android
description: Celý inventář v telefonu nebo tabletu s Androidem.
sourceHash: 6895bd97b168c96aa3751965357a348d116d110b
---

[Stáhněte si Inventario pro Android](https://github.com/denisvmedia/inventario/releases/tag/android/v0.1.0).
Aplikace funguje na telefonech a tabletech se systémem Android 8 nebo novějším.

1. Zadejte adresu, na které otevíráte Inventario, například
   `inventory.example.org`, a stiskněte **Připojit**. Adresa může obsahovat port
   i cestu, funguje i celá adresa API končící na `/api/v1/`.
2. Přihlaste se ke svému účtu a vyberte inventář. Používáte-li dvoufázové
   přihlášení, zadejte kód z ověřovací aplikace nebo záložní kód. Na stejné
   obrazovce najdete **Vytvořit účet** a **Zapomenuté heslo?**.

Aplikace funguje s hostovanými i vlastními servery Inventario. Testy
kompatibility používají Inventario v0.8.0.

## Licence {#license}

Inventario pro Android používá [licenci PolyForm Strict 1.0.0](https://polyformproject.org/licenses/strict/1.0.0).
Text licence a oznámení třetích stran si můžete přečíst i bez připojení v části
**O aplikaci a licencích** na obrazovce připojení nebo v **Nastavení**.
Výše odkazované vydání Android v0.1.0 bylo zveřejněno pod licencí MIT.

## Přihlášení přes poskytovatele {#sign-in-with-a-provider}

Pokud server podporuje jednotné přihlášení pro Android, na přihlašovací
obrazovce se zobrazí tlačítko **Pokračovat přes** s názvem poskytovatele,
například **Pokračovat přes Authelia**. Klepněte na něj a přihlaste se
v prohlížeči. Pak klepněte na **Otevřít Inventario**. Pokud má účet Inventario
zapnuté dvoufaktorové ověření, před výběrem inventáře zadejte v aplikaci
ověřovací nebo záložní kód.

Pokud server nabízí jednotné přihlášení na webu, ale v aplikaci vidíte pouze
pole pro e-mail a heslo, ověřte si u provozovatele, zda server podporuje
jednotné přihlášení pro Android. Funkci musí podporovat server i aplikace.

## Práce s inventářem {#use-your-inventory}

Aplikace umí s vašimi inventáři a účtem totéž co web. Co můžete měnit, určuje
stejně jako na webu [vaše role](../groups-and-sharing/#members-and-roles).
Provozovatelé z ní mohou i [spravovat server](#run-the-server).

![Tři obrazovky telefonu: seznam položek s fotkami, stránka položky s fotkou nahoře a nová položka vyplněná podle fotky](../../../assets/screenshots/android-phone.png)

### Hledání položky {#find-an-item}

Část **Položky** začíná vaším seznamem. Do vyhledávacího pole napište název nebo
inventární číslo. Pod polem jsou **Filtry**, uložené **Pohledy** a rychlé filtry,
například **Půjčeno**. Tlačítko na konci řádku přepíná mezi seznamem
a dlaždicemi s fotkami. Aplikace si volbu zapamatuje.

Klepněte ve vyhledávacím poli na QR kód a namiřte fotoaparát na štítek
Inventario. Otevře se příslušná položka nebo oblast.

Podržením položku vyberete, klepnutím přidáte další. Vybrané položky můžete
najednou přesunout, změnit jejich stav nebo štítky, vytisknout jim štítky nebo je
přesunout do koše.

Na široké obrazovce jsou položky na kartách s velkou fotkou, umístěním
a hodnotou. Po klepnutí se seznam zúží doleva a vedle něj se otevře položka. Když
ji zavřete, seznam se znovu roztáhne.

![Inventario pro Android na tabletu se zúženým seznamem položek vlevo a otevřenou položkou s fotkou vpravo](../../../assets/screenshots/android-tablet-inventory.png)

### Přidání položky fotoaparátem {#add-an-item-with-the-camera}

Klepněte na **Naskenovat** a namiřte fotoaparát na věc, její štítek nebo
účtenku. Pořiďte jednu nebo více fotek, případně vyberte hotové fotky nebo PDF.
Pokud je na serveru nastavené [rozpoznávání](../items/#fill-with-ai), Inventario
vyplní formulář a označí pole, která navrhlo. Zkontrolujte je, opravte chyby
a klepněte na **Uložit**. Fotky zůstanou u položky.

Je-li na účtence více výrobků, aplikace je ukáže všechny a vy zvolíte, které
přidat.

Bez rozpoznávání, nebo když klepnete na **Ručně**, dostanete stejný formulář
prázdný. Chybí-li povinné pole, **Uložit** vás k němu přivede. **Uložit
koncept** odloží rozpracovanou položku do části **Doručené**.

### Prohlížení fotek a dokumentů {#view-photos-and-documents}

Klepnutím na fotku nahoře na stránce položky ji otevřete přes celou obrazovku.
Tažením do strany přejdete na další fotku nebo dokument, dvěma prsty nebo dvojím
klepnutím obrázek zvětšíte a tažením dolů prohlížení zavřete. V aplikaci se
otevřou i soubory PDF a textové soubory. Odtud můžete soubor sdílet, uložit do
telefonu nebo otevřít v jiné aplikaci.

V části **Soubory** jsou všechny fotky a dokumenty inventáře s hledáním
a filtry. Nový soubor přidáte volbou **Nahrát soubor**. Volba **Vyhledat položky
skenováním** v nabídce souboru rozpozná jeho obsah. Výsledky najdete v části
**Doručené**.

Fotky a soubory můžete přidávat i bez připojení. Čekají v telefonu, i když
aplikaci zavřete, a nahrají se, jakmile bude server zase dostupný. Do té doby
položka a část **Soubory** ukazují, kolik jich čeká, s volbami **Zkusit znovu**
a **Smazat**.

### Půjčky, opravy a údržba {#lend-repair-and-maintain}

Tlačítky pod názvem položky zapíšete výpůjčku, opravu, údržbu, připomínku nebo
spotřební materiál. Část **Aktivita** je ukazuje za celý inventář:
**Nadcházející**, **Půjčeno**, **V servisu**, **Údržba** a **Záruky**. Data po
termínu jsou červená.

Ostatní je v nabídce položky: změna stavu, tisk štítku nebo přehledu, sdílení
odkazu, přesun do jiného inventáře nebo do koše.

### Místa, doručené a nastavení {#places-inbox-and-settings}

Část **Místa** ukazuje umístění a oblasti s jejich obrázky a s počtem a hodnotou
položek. Klepnutím na oblast zobrazíte její položky. V části **Doručené** jsou koncepty, položky ke
kontrole a položky nalezené v souborech.

**Nastavení** otevřete klepnutím na svůj obrázek v části **Položky**. Na tabletu
je v navigaci vlevo. Můžete tu přepnout inventář, pozvat členy, zvolit
oznámení, upravit štítky, typy položek, prodejce a vlastní pole, zobrazit
přehledy, vytisknout štítky oblastí, zálohovat a obnovit data, otevřít koš
a spravovat svůj účet. Když tu změníte heslo, ostatní zařízení se odhlásí
a telefon se znovu přihlásí sám.

### Motiv a jazyk {#theme-and-language}

V **Nastavení → Motiv** zvolíte světlý nebo tmavý vzhled, případně vzhled podle
telefonu. V Androidu 12 a novějším převezme volba **Barvy podle tapety** barvy
z tapety. V Androidu 13 a novějším nastavíte volbou **Jazyk** jazyk této
aplikace: angličtinu, češtinu nebo ruštinu. Ve starších verzích se aplikace řídí
jazykem telefonu.

## Zámek aplikace {#app-lock}

Zámek aplikace chrání inventář, když má váš odemčený telefon v ruce někdo jiný,
například dítě.

1. Otevřete **Nastavení → Zámek aplikace** a klepněte na **Nastavit PIN**.
2. Zadejte 4 až 8 číslic a zopakujte je. Snadné kombinace, například `1234`,
   aplikace odmítne.
3. V Androidu 9 a novějším můžete zapnout **Odemykat otiskem nebo obličejem**.

Aplikace se na PIN zeptá při spuštění a po návratu, pokud uplynula doba z volby
**Zamknout po opuštění aplikace**: ihned, 1, 5 nebo 15 minut. Se zapnutým zámkem
není inventář vidět ani v přehledu posledních aplikací. Po pěti chybných pokusech
je nutné před dalším počkat a každá další chyba čekání prodlouží.

Zapnete-li odemykání otiskem a někdo pak do telefonu přidá nový otisk, aplikace
bude chtít PIN, dokud otisk znovu nezapnete.

Zapomenete-li PIN, klepněte na **Zapomenutý PIN?** a odhlaste se. Z telefonu se
tím odstraní PIN, neuložené úpravy a stažené soubory. Inventář na serveru se
nezmění. Znovu se přihlaste heslem.

## Správa serveru {#run-the-server}

**Nastavení → Správa serveru** je administrace pro ty, kdo server provozují.
Stejné tlačítko je i na přihlašovací obrazovce. Přihlaste se účtem operátora,
který je oddělený od účtu k vašim inventářům. Pokud aplikace napíše, že
operátor ještě nemá nastavené dvoufázové ověření, spusťte na serveru příkaz,
který ukáže.

- **Tenanti** je seznam tenantů. Správce platformy je může přidávat, upravovat,
  pozastavit, obnovit a smazat. Stránka tenanta ukazuje jeho uživatele,
  inventáře a nastavení rozpoznávání.
- Stránka uživatele ukazuje poslední přihlášení, otevřené relace a inventáře.
  Účet tam můžete zablokovat, odblokovat nebo aktivovat. Důvod, který zadáte,
  si server uloží do auditního záznamu.
- **Inventáře** je seznam inventářů všech tenantů. V otevřeném inventáři můžete
  přidat nebo odebrat členy, změnit jejich role nebo ho smazat.
- **Selhání** je seznam úloh na pozadí, které se nedokončily. Úlohu můžete
  zkusit znovu nebo zahodit.

Správce platformy může také zvolit **Přihlásit se jako uživatel** a vidět
aplikaci tak, jak ji vidí daný uživatel. Pruh nahoře ukazuje, za koho jste
přihlášeni a kolik času zbývá. Přístupové tokeny a kopie dat uživatele se vám
neotevřou. Zpět se vrátíte klepnutím na **Ukončit**. Pokud fotky nebo
soubory ještě čekají na server, aplikace se nejdřív zeptá, protože je smaže.

Relaci operátora si aplikace pamatuje jen po dobu běhu. Po restartu se
přihlaste znovu. Odhlášení z vlastního účtu nebo změna serveru ukončí i relaci
operátora.

## Změna serveru a potíže s připojením {#change-servers-or-fix-a-connection}

Identifikátor aplikace pro Android je `uk.vojt.denis.inventario`. Android tuto
verzi nainstaluje vedle APK z vydání `android/v0.1.0`. V nové instalaci se
připojte ke svému serveru a znovu se přihlaste.

Volba **Změnit server** je v **Nastavení** a na přihlašovací obrazovce.
Aplikace používá předchozí připojení, dokud nepotvrdíte nové. Pak ukončí
předchozí relaci a vyzve vás k novému přihlášení.

- **Zadejte adresu HTTPS serveru** — zkontrolujte název hostitele, port a předponu
  `https://`.
- **Server není dostupný** — ověřte Wi-Fi či VPN a zkuste server otevřít
  v prohlížeči telefonu.
- **Certifikát serveru se nepodařilo ověřit** — server potřebuje certifikát
  důvěryhodný pro Android a vystavený pro správný název hostitele.

## Soukromí {#privacy}

Aplikace posílá přihlašovací údaje, změny inventáře a vybrané přílohy na
server, který nastavíte. Při připojení nejdřív přečte veřejné informace
o funkcích serveru. QR štítky se čtou v zařízení. Fotky k rozpoznání putují na
váš server Inventario a ten je předá poskytovateli rozpoznávání, který je na něm
nastavený. Klient neobsahuje analytické ani reklamní SDK. Odkaz na dokument se
otevírá ve zvoleném prohlížeči.

Relaci chrání Android Keystore. PIN zámku aplikace zůstává v telefonu a je
uložený tak, že ho nelze přečíst zpět. Otisk ani obličej aplikace nevidí, Android
jí jen sdělí, zda souhlasí. Vybrané fotografie a soubory zůstávají
v soukromém úložišti aplikace, dokud s nimi pracujete a dokud je nemá server. Odhlášení nebo změna serveru odstraní
místní relaci i její dosud připravené soubory. Při otevření staženého souboru
Android umožní zvolené aplikaci k souboru přístup. Místní data lze vymazat
v nastavení Androidu.

Ukládání a uchovávání dat na serveru spravuje jeho provozovatel. O odstranění
účtu požádejte přes **Nastavení → Smazat účet** nebo podle [návodu pro web](../settings-and-account/#your-profile).
Pokud je nejdřív potřeba převést vlastnictví inventáře, kontaktujte provozovatele.
Dotazy ke klientu patří do [projektu Inventario](https://github.com/denisvmedia/inventario).
