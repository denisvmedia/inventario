---
title: Android
description: Celý inventář v telefonu nebo tabletu s Androidem.
sourceHash: "119096edda44906587f934eb5c61aa0b0d001c94"
---

Aplikace funguje na telefonech a tabletech se systémem Android 8 nebo novějším.
Otevřete nejnovější
[vydání pro Android](https://github.com/denisvmedia/inventario/releases?q=android)
a stáhněte si soubor, jehož název začíná `inventario-v` a končí `-testing.apk`.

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
První vydání,
[Android v0.1.0](https://github.com/denisvmedia/inventario/releases/tag/android/v0.1.0),
bylo zveřejněno pod licencí MIT.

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

Chcete-li poskytovatele používat s účtem, který už máte, otevřete **Nastavení**,
klepněte na své jméno a vyberte **Propojené účty**. U poskytovatele klepněte na
**Propojit**, přihlaste se v prohlížeči a klepněte na **Otevřít Inventario**.
E-mail u poskytovatele může být jiný než ve vašem účtu. Na stejné stránce je
i **Odpojit**. Propojení z aplikace potřebuje server novější než Inventario
v0.9.0. Na starším serveru použijte
[webovou stránku](../settings-and-account/#connected-accounts).

## Práce s inventářem {#use-your-inventory}

Aplikace umí s vašimi inventáři a účtem totéž co web. Co můžete měnit, určuje
stejně jako na webu [vaše role](../groups-and-sharing/#members-and-roles).

![Tři obrazovky telefonu: seznam položek s fotkami, stránka položky s fotkou nahoře a nová položka vyplněná podle fotky](../../../assets/screenshots/android-phone.png)

### Hledání položky {#find-an-item}

Část **Položky** začíná vaším seznamem. Do vyhledávacího pole napište název nebo
inventární číslo. Pod polem jsou **Filtry**, uložené **Pohledy** a rychlé filtry,
například **Půjčeno**. Vyhledávací pole zůstává při posouvání nahoře, stejně jako
zvolené filtry, vedle kterých je **Obnovit**. K celému seznamu se vrátíte i dalším klepnutím na **Položky**.
V nabídce se třemi tečkami přepnete mezi seznamem a dlaždicemi s fotkami.
Aplikace si volbu zapamatuje.

V seznamu jsou položky, které právě používáte. Prodané, ztracené, darované
a jinak vyřazené položky najdete v **Archivu**. Otevřete ho řádkem na konci
seznamu nebo z nabídky se třemi tečkami. Chcete-li je vidět i s koncepty v jednom
seznamu, zapněte ve **Filtrech** volbu **Archiv a koncepty**.

Položku nebo oblast otevřete i podle štítku Inventario. Klepněte na
**Naskenovat**, namiřte fotoaparát na štítek a klepněte na **Otevřít položku ze
štítku**. Když pod spouští přepnete na **QR štítek**, otevře se sama. Pokud smíte
inventář jen prohlížet, klepněte ve vyhledávacím poli na QR kód.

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
klepnutím obrázek zvětšíte a tažením dolů prohlížení zavřete. Zvětšenou fotku
můžete prstem posouvat všemi směry. V aplikaci se otevřou i soubory PDF a textové soubory. Odtud můžete soubor sdílet, uložit do
zařízení nebo otevřít v jiné aplikaci.

Účtenku, záruční list nebo návod vyfotíte tak, že u položky klepnete na
**Přidat** a zvolíte **Vyfotit dokument**. Snímek se uloží mezi dokumenty, ne
mezi fotky položky.

V části **Soubory** jsou všechny fotky a dokumenty inventáře. Hledejte podle
názvu souboru nebo podle názvu položky či místa, ke kterému soubor patří. Pod
vyhledávacím polem zvolíte fotografie nebo dokumenty a filtr **Štítky**. Pod
každým souborem je název položky nebo místa. Klepnutím na něj je otevřete.
Hledání podle položky a místa vyžaduje server novější než Inventario v0.10.0.

Nový soubor přidáte volbou **Nahrát soubor**. Volba **Vyhledat položky
skenováním** v nabídce souboru rozpozná jeho obsah. Výsledky najdete v části
**Doručené**.

Mnoho telefonů ukládá fotky ve formátu HEIC, který server nepřijímá. Aplikace
takovou fotku při přidání převede na JPEG stejné velikosti a totéž udělá
s formátem AVIF a s dalšími, které zařízení umí otevřít. Datum ve fotce zůstane.
Zůstane i místo pořízení, stejně jako u každé jiné fotky, pokud je neodstraní
aplikace, ze které fotku vybíráte. Výběr fotek v Androidu je odstraňuje. Když
zařízení fotku otevřít nedokáže, aplikace to hned oznámí. Pak ji uložte jako JPEG
a přidejte ji znovu. Čtení formátu HEIC vyžaduje Android 9 nebo novější. Velmi
velká fotka se může zmenšit, když na ni zařízení nemá dost paměti.

Fotky a soubory můžete přidávat i bez připojení. Čekají v zařízení, i když
aplikaci zavřete, a nahrají se, jakmile bude server zase dostupný. Do té doby
položka a část **Soubory** ukazují, kolik jich čeká, s volbami **Zkusit znovu**
a **Smazat**. Když server odpoví chybou, otevřená aplikace zkusí fotku nebo soubor
nahrát sama ještě třikrát, přibližně během 10 minut. Potom soubor čeká, dokud
neklepnete na **Zkusit znovu**, aplikaci znovu nespustíte nebo se znovu
nepřihlásíte. Když server soubory daného typu nepřijímá, aplikace napíše **Server
tento soubor nepřijímá**. Co [můžete
nahrát](../files-and-photos/#file-types-you-can-upload), najdete na stránce
o souborech.

Když platnost přihlášení skončí, přihlašovací stránka to oznámí a ukáže, kolik
souborů v zařízení čeká. Nahrají se, až se přihlásíte ke stejnému účtu.

Pokud se v zařízení přihlásí jiný účet dřív, než se tyto soubory nahrají,
aplikace se zeptá, jestli je má smazat, a řekne, kolik jich je. Klepnutím na
**Zrušit** je zachováte. Pak se přihlaste k účtu, kterému patří. Volba
**Smazat a přihlásit se** pokračuje bez nich.

### Půjčky, opravy a údržba {#lend-repair-and-maintain}

Tlačítky pod názvem položky zapíšete výpůjčku, opravu, údržbu, připomínku nebo
spotřební materiál. Část **Aktivita** je ukazuje za celý inventář:
**Nadcházející**, **Půjčeno**, **V servisu**, **Údržba** a **Záruky**. Data po
termínu jsou červená.

Ostatní je v nabídce položky: změna stavu, tisk štítku nebo přehledu, sdílení
odkazu, přesun do jiného inventáře nebo do koše.

### Místa, doručené a nastavení {#places-inbox-and-settings}

Část **Místa** ukazuje umístění a oblasti s jejich obrázky a s počtem a hodnotou
položek. Klepnutím otevřete stránku místa, kde jsou jeho **Položky** a **Soubory**
a u umístění také **Oblasti**. Na kartě **Soubory** klepněte na **Přidat
soubory** a uložte k místu fotku, plán nebo smlouvu. Tlačítko **Přidat** vytvoří
oblast nebo umístění.

Máte-li jen jedno umístění, ukazují **Místa** jeho oblasti jako velké dlaždice.
Stránku umístění otevřete klepnutím na jeho název nahoře.

V části **Doručené** jsou koncepty, položky ke kontrole a položky nalezené
v souborech.

Chcete-li přejít do jiného inventáře, klepněte nahoře na svůj obrázek a vyberte
ho. Obrázek je na každé kartě a jiný inventář se otevře na stejné kartě. V nabídce
můžete také založit nový inventář nebo se připojit s pozvánkou.

Ve stejné nabídce je **Nastavení**. Pokud máte jen jeden inventář, otevře obrázek
**Nastavení** rovnou. Na tabletu je obojí v navigaci vlevo. V **Nastavení**
můžete pozvat členy, zvolit oznámení, upravit štítky, typy položek, prodejce a vlastní pole, zobrazit
přehledy, vytisknout štítky oblastí, zálohovat a obnovit data, otevřít koš
a spravovat svůj účet.

V části **Vlastní pole** upravte uloženou možnost přímo na jejím řádku.
Šipkami ji posunete nahoru nebo dolů. I když ji zároveň přejmenujete,
zůstane přiřazená k položkám a zachová se jako výchozí hodnota.
Do pole **Přidat možnosti** napište každý nový název na samostatný řádek.
Názvy se nesmí opakovat. Pokud možnost smažete a zadáte její název znovu,
vznikne nová možnost. Jestliže některé položky používají původní možnost,
před potvrzením zkontrolujte, kolik položek o tuto hodnotu přijde.

Každá pozvánka je pro jednoho člověka a platí 24 hodin. Do kdy, ukazují
**Členové**. E-maily, které zvolíte v **Oznámení**, platí pro všechny vaše
inventáře. U záruk, údržby a výpůjček můžete určit, kolik dní předem server
napíše, u výpůjčky nejvýše 60. Když pole necháte prázdné, rozhodne server.

V **Nastavení inventáře** je název inventáře, jeho měna a sekce, které
zobrazuje. **Odebrat nepoužité typy** na stránce sady Sbírka nejprve vyjmenuje
typy položek a vlastní pole, které nic nepoužívá, a teprve potom je smaže. Pro
smazání inventáře napište jeho název a své heslo. Účet, který se přihlašuje přes
jinou službu, si musí heslo nejprve nastavit.

Když tu změníte heslo, všechna zařízení se odhlásí a přístupové tokeny přestanou
platit. Zařízení, na kterém heslo měníte, se znovu přihlásí samo. Při
dvoufázovém přihlášení si vyžádá kód. Vypnutí dvoufázového přihlášení má na
zařízení a tokeny stejný účinek a toto zařízení se také znovu přihlásí samo.
Server si před vypnutím
vyžádá heslo, takže účet, který se přihlašuje přes jinou službu, si ho musí
nejprve nastavit volbou **Změnit heslo**. Záložní kódy dvoufázového přihlášení
ukáže aplikace jen jednou, proto se před odchodem ze stránky zeptá, zda je máte
uložené. I nový přístupový token se ukáže jen jednou a aplikace se zeptá, než
odejdete bez jeho zkopírování.

Při nastavování dvoufázového přihlášení TalkBack oznámí název QR kódu
pro ověřovací aplikaci. Popis kódu neobsahuje odkaz ani klíč k nastavení.

### Motiv a jazyk {#theme-and-language}

V **Nastavení → Motiv** zvolíte světlý nebo tmavý vzhled, případně vzhled podle
zařízení. V Androidu 12 a novějším převezme volba **Barvy podle tapety** barvy
z tapety. V Androidu 13 a novějším nastavíte volbou **Jazyk** jazyk této
aplikace: angličtinu, češtinu nebo ruštinu. Ve starších verzích se aplikace řídí
jazykem zařízení.

## Zámek aplikace {#app-lock}

Zámek aplikace chrání inventář, když má vaše odemčené zařízení v ruce někdo jiný,
například dítě.

1. Otevřete **Nastavení → Zámek aplikace** a klepněte na **Nastavit PIN**.
2. Zadejte 4 až 8 číslic a zopakujte je. Snadné kombinace, například `1234`,
   aplikace odmítne.
3. V Androidu 9 a novějším můžete zapnout **Odemykat otiskem nebo obličejem**.

Aplikace se na PIN zeptá při spuštění a po návratu, pokud uplynula doba z volby
**Zamknout po opuštění aplikace**: ihned, 1, 5 nebo 15 minut. Se zapnutým zámkem
není inventář vidět ani v přehledu posledních aplikací. Po pěti chybných pokusech
je nutné před dalším počkat a každá další chyba čekání prodlouží.

Zapnete-li odemykání otiskem a někdo pak do zařízení přidá nový otisk, aplikace
bude chtít PIN, dokud otisk znovu nezapnete.

Zapomenete-li PIN, klepněte na **Zapomenutý PIN?** a odhlaste se. Ze zařízení se
tím odstraní PIN, neuložené úpravy a stažené soubory. Inventář na serveru se
nezmění. Znovu se přihlaste heslem.

## Změna serveru a potíže s připojením {#change-servers-or-fix-a-connection}

Identifikátor aplikace pro Android je `uk.vojt.denis.inventario`. Android tuto
verzi nainstaluje vedle APK z vydání `android/v0.1.0`. V nové instalaci se
připojte ke svému serveru a znovu se přihlaste.

Testovací APK každého vydání jsou podepsané dočasným klíčem, takže Android
nenainstaluje jedno přes druhé. Před instalací novějšího vydání aplikaci
odeberte a potom se znovu přihlaste. Inventář zůstává na serveru. Fotky a
soubory, které čekají na nahrání, jsou jen v zařízení, proto je nejdřív nechte
nahrát.

Klepněte na **Nastavení → Server**, nebo na přihlašovací obrazovce na
**Změnit server**.
Aplikace používá předchozí připojení, dokud nepotvrdíte nové. Pak ukončí
předchozí relaci, a pokud je předchozí server dostupný, i na něm. Potom vás
vyzve k novému přihlášení.

- **Zadejte adresu HTTPS serveru** — zkontrolujte název hostitele, port a předponu
  `https://`.
- **Server není dostupný** — ověřte Wi-Fi či VPN a zkuste server otevřít
  v prohlížeči zařízení.
- **Certifikát serveru se nepodařilo ověřit** — server potřebuje certifikát
  důvěryhodný pro Android a vystavený pro správný název hostitele.

## Soukromí {#privacy}

Aplikace posílá přihlašovací údaje, změny inventáře a vybrané přílohy na
server, který nastavíte. Při připojení nejdřív přečte veřejné informace
o funkcích serveru. QR štítky se čtou v zařízení. Fotky k rozpoznání putují na
váš server Inventario a ten je předá poskytovateli rozpoznávání, který je na něm
nastavený. Klient neobsahuje analytické ani reklamní SDK. Odkaz na dokument se
otevírá ve zvoleném prohlížeči.

Relaci chrání Android Keystore. PIN zámku aplikace zůstává v zařízení a je
uložený tak, že ho nelze přečíst zpět. Otisk ani obličej aplikace nevidí, Android
jí jen sdělí, zda souhlasí. Vybrané fotografie a soubory zůstávají
v soukromém úložišti aplikace, dokud s nimi pracujete a dokud je nemá server. Odhlášení nebo změna serveru odstraní
místní relaci i její dosud připravené soubory. Při otevření staženého souboru
Android umožní zvolené aplikaci k souboru přístup. Místní data lze vymazat
v nastavení Androidu.

Ukládání a uchovávání dat na serveru spravuje jeho provozovatel. Účet na zvoleném
serveru smažete přes **Nastavení → Smazat účet** nebo podle [návodu pro web](../settings-and-account/#your-profile).
Server ho smaže hned, spolu se všemi inventáři, ve kterých jste jediným členem,
a nelze to vrátit zpět. Chcete-li si nechat kopii, otevřete tam
**Kopie mých dat** a kopii si nejdřív uložte, protože ji server smaže s účtem.
Na heslo se aplikace ptá, jen pokud ho váš účet má. Jste-li jediným vlastníkem
inventáře, který má další členy, určete nejdřív jiného vlastníka.
Dotazy ke klientu patří do [projektu Inventario](https://github.com/denisvmedia/inventario).
