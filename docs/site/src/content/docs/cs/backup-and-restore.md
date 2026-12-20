---
title: Zálohování a obnovení
description: Exportujte inventář jako podepsanou zálohu .inb a pak ji bezpečně naimportujte a obnovte do své skupiny.
sourceHash: "277f7cf0f896489f70e02baf12f5912862d4c0bc"
---

Inventario umí zabalit váš inventář do zálohy ke stažení, abyste měli vždy vlastní kopii, a tuto kopii později zase nahrát zpět, ať už kvůli nápravě chyby, nebo při přesunu dat do jiné instance Inventaria. Vše najdete pod položkou **Záloha** v postranním panelu, na stránce s nadpisem **Záloha a obnova**.

Tato stránka popisuje vytvoření exportu, jeho stažení, import souboru zálohy a obnovení jeho obsahu do vaší skupiny.

![Stránka Záloha a obnova se seznamem exportů a jejich stavy a s tlačítky Nový export a Importovat zálohu](../../../assets/screenshots/backup.png)

## Kde stránku najdete {#where-to-find-it}

V sekci **Skupina** v postranním panelu otevřete **Záloha** (když je sekce sbalená, rozbalte ji kliknutím na **Skupina**). Zálohy mohou vytvářet, importovat, obnovovat a mazat vlastníci a správci. Pokud je váš seznam prázdný a zálohu potřebujete, požádejte o ni vlastníka nebo správce.

Stránka uvádí všechny exporty aktuální skupiny od nejnovějšího a u každého zobrazuje odznak stavu. Dokud se některý export ještě vytváří, uvidíte vedle nadpisu stránky malý ukazatel **Živě**. Seznam se obnovuje sám, takže stránku nemusíte načítat znovu.

Text pod nadpisem uvádí skupinu, které zálohy patří. Vpravo nahoře jsou dvě tlačítka:

- **Nový export** – vytvoří novou zálohu vašich dat.
- **Importovat zálohu** – nahraje soubor `.inb`, který jste si dříve uložili.

:::note
Exporty patří ke [skupině](../groups-and-sharing/). Zálohujete a obnovujete vždy inventář skupiny, ve které právě jste.
:::

## Formát zálohy .inb {#the-inb-backup-format}

Zálohy se stahují jako soubory `.inb`, vlastní podepsaný formát záloh Inventaria. Soubor spojuje data inventáře a obsah jeho souborů do jediného archivu, který server při vytvoření podepíše.

Protože je soubor podepsaný, Inventario může dřív, než cokoli obnoví, ověřit, že s ním nikdo nemanipuloval a že není poškozený. Nemusíte pro to dělat nic zvláštního; při importu a obnovení se to děje automaticky.

Záloha zachová neznámou cenu nebo datum nákupu jako neznámé a nulovou cenu jako nulovou a obnovení je vrátí stejně (viz [Neznámá částka není nula](../items/#unknown-is-not-zero)). Záloha vytvořená v Inventariu 0.2 nebo starším neznámé ceny nemá: chybějící původní cena se z ní obnoví jako **0** a chybějící aktuální hodnota nebo přepočtená cena jako neznámá. Opačně to nefunguje: zálohu vytvořenou v Inventariu 0.3 nebo novějším lze obnovit jen do verze 0.3 nebo novější a Inventario 0.2 ji odmítne.

:::caution
`.inb` je formát, který Inventario načítá zpět, proto soubor nechte tak, jak je. Není to tabulka ani zip, který byste měli otevírat a ručně upravovat.
:::

## Vytvoření exportu {#create-an-export}

Záloha obsahuje jednu skupinu: tu, ve které jste při jejím vytvoření. Vaše ostatní skupiny v ní nejsou, takže každou skupinu zálohujte z její vlastní stránky **Záloha**. Průvodce v každém kroku uvádí název skupiny.

1. Přejděte na **Záloha** a klikněte na **Nový export**.
2. V kroku **Co exportovat** zvolte rozsah:
   - **Záloha celé skupiny** – vše ve skupině kromě toho, co je v [Koši](../trash/), se všemi soubory a [koncepty nových položek](../items/#drafts-of-a-new-item).
   - **Vybrané položky** – vyberte umístění, která chcete zálohovat; najdete je pomocí pole hledání. Každé vybrané umístění se zálohuje se všemi svými oblastmi a položkami. Musíte vybrat alespoň jedno umístění. Samostatné soubory a koncepty zahrnuty nejsou, protože nemají nadřazený záznam, se kterým by se zálohovaly.

   Pod volbou průvodce uvádí, co záloha s daným rozsahem obsahuje a co neobsahuje žádná záloha, a odkazuje na část [Co záloha obsahuje](#what-a-backup-includes).
3. Kliknutím na **Další** přejdete na krok **Potvrzení**. Ten uvádí skupinu, rozsah, které soubory záloha obsahuje, zda jsou v ní koncepty a co záloha nikdy neobsahuje. Případně přidejte **Popis**, podle kterého export později poznáte. Když ho necháte prázdný, Inventario export pojmenuje podle skupiny, rozsahu a času v UTC, například „Backup · Family · Full group backup · 2026-12-17 10:42 UTC“. Popis, který zadáte, zůstane tak, jak jste ho napsali. **Další** přesune fokus na seznam kroků nahoře, který čtečka obrazovky přečte jako „Krok 2 z 2 — Potvrzení“; **Zpět** totéž udělá pro první krok.
4. Klikněte na **Vytvořit export**.

Úloha exportu běží na pozadí. Inventario vás přesměruje na stránku podrobností exportu, kde se odznak stavu sám aktualizuje: **Čeká**, potom **Probíhá** a nakonec **Dokončeno**. Stránka podrobností ukazuje skupinu, rozsah, zda záloha obsahuje obsah souborů, velikost souboru, velikost příloh a počty zahrnutých umístění, oblastí, položek a souborů. Pod nimi je řádek, který uvádí, zda jsou v záloze samostatné soubory a koncepty.

Záloha vždy obsahuje obsah souborů ve svém rozsahu: fotky, faktury a návody připojené k položce, soubory připojené k umístění nebo oblasti a u zálohy celé skupiny také samostatné soubory. Soubor připojený k více položkám se v archivu uloží jen jednou a vrátí se připojený ke každé z nich, kterou záloha obsahuje.

Pokud se server zastaví během exportu, například kvůli restartu při aktualizaci, export se zhruba o deset minut později spustí znovu. Export, který server zastavil během třetího pokusu, se označí jako **Selhalo** s hlášením „the worker stopped before the export finished“; vlastníci a správci skupiny ho mohou zopakovat v seznamu [neúspěšných úloh na pozadí](../groups-and-sharing/#failed-background-jobs). Nahraná záloha, která se zrovna načítala, když se server zastavil, se načte znovu stejným způsobem.

## Co záloha obsahuje {#what-a-backup-includes}

| | Záloha celé skupiny | Vybrané položky |
| --- | --- | --- |
| Umístění, oblasti a položky | Všechny kromě těch v Koši | Vybraná umístění se všemi svými oblastmi a položkami kromě těch v Koši |
| Zápůjčky, servisní záznamy, plány údržby, vazby na spotřební materiál a připomínky | Všech položek | Položek v záloze |
| Prodejci, typy položek a vlastní pole | Všechny | Ty, které používají položky v záloze |
| Soubory připojené k položce | Všechny, s obsahem | Položek v záloze, s obsahem |
| Soubory připojené k umístění nebo oblasti | Všechny, s obsahem | Vybraných umístění a jejich oblastí, s obsahem |
| Samostatné soubory, nepřipojené k ničemu | Všechny, s obsahem | Nezahrnuty |
| [Koncepty nových položek](../items/#drafts-of-a-new-item) a soubory uložené s nimi | Zahrnuty | Nezahrnuty |
| Odkazy na dokumenty | Názvy a adresy u všech položek a konceptů | Názvy a adresy u položek v záloze |
| Záznam o [dokumentech, které poslaly jiné systémy](../documents-from-other-systems/) | Zahrnut | Nezahrnut |

Žádná záloha neobsahuje:

- nic z [Koše](../trash/);
- historii položky;
- [uložené pohledy](../items/#saved-views) skupiny;
- dávky [souborů přidaných ke skenování pomocí AI](../items/#add-items-from-files), protože jsou to fronty práce: koncepty z nich vytvořené jsou v záloze celé skupiny a nahraný soubor, který nic jiného nepoužívá, se exportuje jako samostatný soubor;
- vaše další skupiny.

## Stažení zálohy {#download-a-backup}

1. Otevřete export ze seznamu (nebo po jeho vytvoření zůstaňte na stránce podrobností).
2. Jakmile má stav **Dokončeno**, klikněte na **Stáhnout**.

Prohlížeč uloží soubor `.inb` pojmenovaný podle skupiny, rozsahu a času vytvoření exportu v UTC, například `inventario-family-full-group-backup-2026-12-17-1042.inb`, takže zálohy více skupin mohou být v jedné složce. Uložte ho na bezpečné místo: tento soubor je vaše záloha. Tlačítko **Stáhnout** je neaktivní, dokud export neskončí, a smazanou zálohu stáhnout nelze.

:::tip
Když soubory `.inb` uložíte mimo Inventario (do synchronizované složky, na externí disk), zůstane vám kopie, i když ztratíte přístup k aplikaci.
:::

## Import souboru zálohy {#import-a-backup-file}

Pokud máte starší soubor `.inb`, například stažený export, můžete ho nahrát zpět.

Server přijme jen zálohu, kterou ověří jeho vlastní podpisový klíč záloh, takže záloha z jiného serveru Inventaria se naimportuje jen tehdy, když oba servery používají stejný klíč. Server bez pevně nastaveného klíče si při každém spuštění vytvoří nový a zálohy, které vytvořil dřív, pak odmítá. Klíč nastavuje provozovatel serveru; viz [Podpisový klíč záloh](../self-hosting/#the-backup-signing-key).

1. Přejděte na **Záloha** a klikněte na **Importovat zálohu**.
2. Kliknutím na plochu pro přetažení vyberte soubor zálohy. Přijímají se jen soubory `.inb`; cokoli jiného se odmítne s hlášením „Vyberte soubor zálohy (.inb).“ [Export osobních dat](#a-backup-is-not-a-personal-data-export) se odmítne s vlastním hlášením, i když ho přejmenujete na `.inb`.
3. Případně přidejte **Popis**, abyste import později našli v seznamu.
4. Klikněte na **Nahrát a pokračovat**.

Po úspěšném nahrání vás Inventario přesměruje rovnou na formulář obnovení a server mezitím soubor na pozadí zkontroluje: ověří podpis a přečte souhrn souboru. Během kontroly formulář ukazuje **Kontrola souboru zálohy** a tlačítko **Náhled obnovy** (nebo **Obnovit nyní**) zůstává neaktivní. Strategii a popis, který formulář vyžaduje, můžete vyplnit už teď; tlačítko se zpřístupní samo, jakmile kontrola projde a popis není prázdný.

Soubor, který kontrolou neprojde, se označí jako **Selhalo** a nic z něj obnovit nelze. Formulář obnovení pak místo možností ukáže **Soubor neprošel kontrolou** s důvodem a nabídne **Importovat zálohu** pro nahrání jiného souboru a odkaz zpět na **Záloha a obnova**. Stejný důvod uvádí i stránka podrobností exportu. Obnovení podpis před jakoukoli změnou ověří znovu.

Naimportovaný export má v seznamu odznak **Naimportováno** a na stránce podrobností poznámku. Tlačítko **Stáhnout** ho uloží pod názvem souboru, který jste nahráli.

:::caution[Kdo může zálohu obnovit]
Obnovení zapisuje jen do vaší aktuální skupiny. Export i nahraná záloha patří skupině, ve které vznikly nebo do které byly nahrány: ostatní skupiny je nevidí a obnovit z nich nemohou. Samotný soubor `.inb` ale není vázaný na skupinu ani na účet. Kdokoli, kdo ho má, ho může nahrát do své skupiny na serveru se stejným podpisovým klíčem záloh a obnovit ho tam, takže soubor nedávejte nikomu, komu byste neukázali samotný inventář.
:::

### Záloha není export osobních dat {#a-backup-is-not-a-personal-data-export}

Volba **Stáhnout moje data** na stránce [Nastavení a účet](../settings-and-account/#download-my-data) dává každému kopii jeho vlastních dat: jeho profil a ve všech skupinách, do kterých patří, položky, soubory a záznamy, které vytvořil. Záloha skupiny funguje opačně: obsahuje celou skupinu bez ohledu na to, kdo kterou část vytvořil, a jen tuto jednu skupinu.

| | Záloha skupiny | Export osobních dat |
| --- | --- | --- |
| Obsahuje | Vše v jedné skupině | Data jednoho člověka ze všech jeho skupin |
| Vytváří se | Na stránce **Záloha** ve skupině | V části **Předvolby → Účet**, každý sám pro sebe |
| Soubor | Podepsaný `.inb` | `.tar.gz` se soubory JSON |
| Uchovává se | Dokud ji nesmažete | 7 dní |
| Obnovení | Do skupiny | Nikdy |

Zálohu použijte, když chcete skupinu uchovat nebo přesunout. Export osobních dat použijte, když chcete vidět nebo si odnést to, co jste do Inventaria vložili.

## Obnovení zálohy {#restore-a-backup}

Obnovení přenese obsah exportu do vaší **aktuální skupiny**. Otevřete export a klikněte na **Obnovit** (postup importu vás sem přivede automaticky) a pak zvolte možnosti.

Obnovení vždy vrátí spolu se záznamy i soubory, které záloha obsahuje: fotky, faktury a návody položek, soubory připojené k umístění nebo oblasti a samostatné soubory. Možnost je vynechat neexistuje.

### Volba strategie {#pick-a-strategy}

| Strategie | Riziko | Co dělá |
| --- | --- | --- |
| **Sloučit a přidat** | Bezpečné | Vloží nové řádky; existující řádky zůstanou nedotčené. |
| **Sloučit a aktualizovat** | Středně rizikové | Vloží nové řádky a existující aktualizuje na místě. |
| **Úplné nahrazení** | Destruktivní | Před importem smaže existující data v cílovém rozsahu. |

Obnovené položky si ponechají svá [inventární čísla](../items/#asset-ids-and-qr-labels),
takže štítky vytištěné před zálohou stále odpovídají. Pokud je číslo položky ve
vaší skupině už obsazené, například jinou položkou při slučování, dostane
obnovená položka nové číslo, vyšší než nejvyšší číslo ve skupině.

Obě slučovací strategie přeskočí položku nebo soubor ze zálohy, který je ve
vašem [Koši](../trash/): zůstane v Koši a obnovíte ho na stránce Koš. Soubor ze
zálohy, který už vaše skupina nemá a který je připojený jen k položkám v Koši,
se přesune do Koše spolu s nimi, takže obnovením položky se vrátí i on.

**Úplné nahrazení** před importem odstraní vaše aktuální data včetně všeho v [Koši](../trash/), proto vás Inventario před spuštěním jasně varuje. Použijte ho, jen když opravdu chcete, aby platil jen stav ze zálohy. Opravdu to znamená *všechno*: položky bez přiřazené oblasti, soubory připojené k umístění nebo oblasti i samostatné soubory se smažou a potom obnoví ze zálohy. Totéž platí pro [koncepty nových položek](../items/#drafts-of-a-new-item): koncepty skupiny se nahradí těmi ze zálohy. Dávky souborů [přidaných ze souborů](../items/#add-items-from-files) se odstraní a neobnoví, protože je zálohy neobsahují. Záznam o dokumentech, které poslaly jiné systémy, se nahradí záznamem ze zálohy, viz [Dokumenty z jiných systémů](#documents-from-other-systems). Odstraněním položky se odstraní i její zápůjčky, servisní záznamy, plány údržby, vazby na spotřební materiál a připomínky a záloha vrátí své vlastní, viz [Zápůjčky, údržba a připomínky](#loans-maintenance-and-reminders).

### Koncepty {#drafts}

Obnovení vrátí [koncepty nových položek](../items/#drafts-of-a-new-item) ze
zálohy i se soubory, které byly uložené s nimi, a propojí je s obnovenou
oblastí a prodejcem. Typ položky konceptu se přiřadí k typům vaší skupiny
[stejně jako typ položky](#item-types). Obě slučovací strategie ponechají
koncept, který už vaše skupina má (například stejný koncept znovu uložený po
vytvoření zálohy), a uvedou to v protokolu obnovení; soubor, který používal jen
takový koncept, se vrátí jako samostatný soubor. Stejně se vrátí i soubory
konceptu, který obnovit nelze; protokol obnovení ho počítá jako chybu. Záloha
vytvořená předtím, než se koncepty začaly zálohovat, žádné neobsahuje, takže
sloučení vaše koncepty ponechá, jak jsou.

### Dokumenty z jiných systémů {#documents-from-other-systems}

Inventario zálohuje názvy a adresy odkazů na dokumenty. Samotné soubory zůstávají
v původním systému. Při sloučení Inventario zachová název, který už skupina pro
danou adresu používá, a doplní chybějící odkazy k položkám a konceptům, které
dokáže přiřadit nebo obnovit.

Inventario si pamatuje každý dokument, který [poslal jiný systém](../documents-from-other-systems/),
aby jeho opětovné odeslání nevytvořilo druhý koncept. Obnovení tento záznam
vrátí, propojený s obnoveným konceptem nebo položkou. Opětovné odeslání stejných
údajů nic nezmění. Změněný dokument může aktualizovat otevřený, dosud neupravený
koncept, pokud záloha obsahuje údaje o jeho původním stavu. Změny starších
záznamů bez těchto údajů Inventario ignoruje. Pamatuje si i dokumenty, jejichž
koncept nebo položku se ze zálohy nepodařilo obnovit.

Obě slučovací strategie ponechají záznam, který vaše skupina o dokumentu už
má, a uvedou to v protokolu obnovení. **Úplné nahrazení** nahradí záznam skupiny
záznamem ze zálohy, takže po obnovení zálohy, která žádný záznam nemá (například
zálohy vytvořené dřív, než ho Inventario začalo vést), vytvoří znovu odeslaný
dokument nový koncept. Zkušební běh žádný záznam nezapisuje.

### Zápůjčky, údržba a připomínky {#loans-maintenance-and-reminders}

Obnovení vrátí u každé položky zápůjčky, servisní záznamy, plány údržby, vazby
na spotřební materiál a připomínky spolu s položkou, a to jen u položky, kterou
vytvoří. Obě slučovací strategie ponechají položku, kterou vaše skupina už má,
se záznamy, které má teď, a to i **Sloučit a aktualizovat**; protokol obnovení
počítá záznamy této položky ze zálohy jako ponechané beze změny.

Každý záznam si ponechá člena, který ho zaznamenal, pokud je tento člověk
členem vaší skupiny. Jinak se jeho autorem stane člen, který obnovení spouští.
Podle toho se určuje, komu chodí e-maily: připomínky zápůjčky chodí členovi,
který zápůjčku zaznamenal, a [připomínka k položce](../warranties-loans-maintenance/#item-reminders)
chodí jen členovi, který ji vytvořil.

Záloha si pamatuje, které e-mailové připomínky zápůjčky nebo servisního
záznamu už byly odeslány, takže je obnovení znovu neodešle. U plánů údržby a
připomínek k položkám si to nepamatuje: když se blíží některé z jejich dat,
může obnovený plán nebo připomínka poslat svůj nejbližší e-mail ještě jednou.

Záznam, který obnovení nemůže přidat, se v protokolu obnovení počítá jako chyba a
jeho položka i ostatní záznamy položky se přesto vrátí. Zkušební běh žádné
záznamy nepřidává. Záloha vytvořená v Inventariu 0.2 nebo starším nemá žádné
zápůjčky, servisní záznamy, plány údržby, vazby na spotřební materiál ani
připomínky: sloučení ponechá ty vaše, jak jsou, a **Úplné nahrazení** je
odstraní spolu s položkami a žádné nevrátí.

### Prodejci {#sellers}

Obnovení propojí každou položku s [prodejcem](../sellers/) skupiny se stejným
názvem, bez ohledu na velikost písmen a nadbytečné mezery, a prodejce, které
skupina nemá, vytvoří. Prodejce, který už existuje, si ponechá web,
kontakt i poznámku bez ohledu na zvolenou strategii a **Úplné
nahrazení** prodejce neodstraňuje. Zkušební běh žádné prodejce nevytváří.

### Typy položek {#item-types}

Obnovení přiřadí každé položce [typ položky](../item-types/) skupiny se stejným
interním klíčem, takže vestavěné typy a typy obnovené dříve se přiřadí hned. Typ,
který skupina pod tímto klíčem nemá, se přiřadí podle názvu, bez ohledu na
velikost písmen a nadbytečné mezery, a pokud typ s tímto názvem také neexistuje,
vytvoří se. Typ, který už existuje, si ponechá název i ikonu bez ohledu na
zvolenou strategii a **Úplné nahrazení** typy položek neodstraňuje. Zkušební
běh žádné typy položek nevytváří.

Záloha vytvořená touto verzí si pamatuje, které typy a pole vytvořila
[sada Sbírka](../groups-and-sharing/#add-the-collection-set). Obnovení to
uplatní jen na typy a pole, které sama vytvoří, takže pozdější odebrání sady je
smaže, jako by je sada právě přidala. Typ nebo pole, které obnovení přiřadí
k typu či poli, jež skupina už má, zůstane, jak bylo: pokud patří přímo
skupině, odebrání sady ho ponechá. Záloha vytvořená předtím, než sada Sbírka
existovala, obnoví všechny jako vlastní typy a pole skupiny.

Stejně jako bez obnovení smaže odebrání sady jen to, co uvádí potvrzení a co
nepoužívá žádná položka ani [koncept](../items/#save-as-draft), včetně položek
v [Koši](../trash/), a poslední typ položky ve skupině ponechá, i když ho nic
nepoužívá.

### Vlastní pole {#custom-fields}

Obnovení přiřadí každé vlastní pole k poli skupiny, ze kterého bylo zálohováno,
i když bylo mezitím přejmenováno, a jinak k poli skupiny se stejným názvem, bez
ohledu na velikost písmen a nadbytečné mezery. Pole, která skupina nemá,
vytvoří i s jejich možnostmi a typy položek, v jejichž formuláři se zobrazují.
Pole, které už existuje, si ponechá název i své typy položek. Pole typu výběr
si ponechá své možnosti a dostane ty možnosti ze zálohy, které mu chybí.
Možnost se přiřazuje stejně jako pole, nejdřív k možnosti, ze které byla
zálohována, a potom podle popisku, takže možnost přejmenovaná po vytvoření
zálohy si své hodnoty zachová. Když má skupina pole s tímto názvem, ale jiného
typu, hodnoty tohoto pole ze zálohy se vynechají a obnovení pro ně ohlásí chybu.
Totéž se stane, když je pole s tímto názvem jiné pole ze zálohy, které bylo
mezitím přejmenováno: když například smažete „Model code“ a „Serial“
přejmenujete na „Model code“, hodnoty „Serial“ ze zálohy přejdou do
přejmenovaného pole a hodnoty „Model code“ se vynechají.

Odkaz na jinou položku se obnoví, když je odkazovaná položka v záloze nebo ve
skupině, mimo Koš. Záloha zachová odkaz na položku v Koši a obnovení, které odkaz
nemůže nastavit, pro něj ohlásí chybu. Položka, která odkaz už má, si ho
ponechá bez chyby, dokud je odkazovaná položka stále v Koši skupiny.
**Úplné nahrazení** vlastní pole neodstraňuje. Zkušební běh žádná vlastní pole
nevytváří, ale ohlásí chybu pro každé pole, které by obnovení odmítlo.

### Další možnosti {#other-options}

- **Zkušební běh** – ve výchozím stavu zapnutý. Zkušební běh přesně ukáže, co *by se* změnilo, aniž by upravil jakákoli data. Vždy se vyplatí ho spustit jako první.
- **Popis** – povinný. Hodí se, když porovnáváte několik zpráv ze zkušebních běhů.

### Spuštění {#run-it}

1. V poli **Strategie** zvolte strategii a pro první průchod nechte **Zkušební běh** zapnutý.
2. Vyplňte **Popis**.
3. Klikněte na **Náhled obnovy** (když je zkušební běh zapnutý) nebo na **Obnovit nyní** (když je vypnutý).

:::tip
Zkušební běh se vašich ostrých dat nikdy nedotkne. Zvykněte si proto nejdřív spustit náhled, přečíst si zprávu a teprve potom **Zkušební běh** vypnout a spustit skutečné obnovení.
:::

## Protokol obnovení {#read-the-restore-report}

Každé obnovení, zkušební i skutečné, vytvoří protokol krok za krokem. Po dokončení se otevře automaticky a později ho můžete znovu otevřít v části **Historie obnov** na stránce podrobností exportu (**Zobrazit záznam**).

Protokol prochází jednotlivé kroky se značkou výsledku, takže vidíte, co se vytvořilo, aktualizovalo nebo přeskočilo, a upozorní na vše, co skončilo chybou. U zkušebního běhu záhlaví připomíná, že **Žádné změny nebyly provedeny**; u skutečného obnovení potvrzuje, že operace skončila.

Pokud se server během obnovení zastaví, obnovení se zhruba o deset minut později označí jako **Selhalo** s hlášením „the worker stopped before the restore finished“. Samo se znovu nespustí, protože už mohlo změnit část vašich dat: podívejte se, co obnovilo, a potom spusťte nové obnovení.

Položka, kterou obnovení nemůže vrátit, například položka ručně upravená
v souboru zálohy, se počítá jako chyba a zbytek obnovení pokračuje. Soubor, který
tato položka sdílela s jinými položkami, se s nimi přesto vrátí. Soubor, který
používaly jen takové položky, se vynechá a také se počítá jako chyba.

## Správa a mazání exportů {#manage-and-delete-exports}

- Každý export, který vytvoříte nebo naimportujete, se zobrazí v seznamu **Záloha** s popisem, stavem, rozsahem a velikostí. Seznam ukazuje jen zálohy aktuální skupiny.
- Chcete-li export odstranit, otevřete ho, použijte akci smazání (koš) a potvrďte. Export se odstraní a jeho uložený soubor se smaže. Tuto akci nelze vrátit a export nelze smazat, dokud z něj ještě běží obnovení.
- Smazané exporty jsou ve výchozím stavu skryté. Chcete-li je vidět, zaškrtněte v seznamu **Zobrazit smazané**.

:::note
Inventario zatím staré exporty samo neuklízí. Stránka upozorňuje, že automatické čištění zatím není k dispozici, proto staré zálohy, které už nepotřebujete, mažte sami.
:::

## Související stránky {#related}

- [Položky](../items/) – co se zálohuje a obnovuje.
- [Soubory a fotky](../files-and-photos/) – přílohy, které export může obsahovat.
- [Umístění a oblasti](../locations-and-areas/) – struktura, ve které je váš inventář uložený.
- [Skupiny a sdílení](../groups-and-sharing/) – zálohy se vztahují ke skupině.
- [Nastavení a účet](../settings-and-account/) – váš účet a předvolby.
