---
title: Záruky, zápůjčky a údržba
description: Sledujte konec záruk, zapůjčujte položky, plánujte pravidelnou údržbu a nastavujte si vlastní připomínky k položkám, s e-mailovými připomínkami před každým termínem.
sourceHash: "6ac36221e8ca2ac89f2ebd1afd0d117a38051cdb"
---

Kromě toho, *co* vlastníte a *kde* to je, vám Inventario pomáhá hlídat věci, ke kterým se váže nějaký termín: záruky, které vyprší, položky, které jste někomu zapůjčili, pravidelnou péči, jako je výměna filtru nebo oleje, a jakékoli další datum, které si chcete u položky pamatovat. Každá z těchto oblastí má vlastní stránku v sekci **Sledování** v postranním panelu, takže vše máte na první pohled, a Inventario vám může před blížícím se termínem poslat připomínku e-mailem.

![Přehled Záruky se souhrnnými kartami pro platné, vypršené a nedatované záruky a kartami V záruce, Brzy vyprší, Vypršené a Bez data konce](../../../assets/screenshots/warranties.png)

Tento návod pokrývá všechny z nich. Mají společný princip: v postranním panelu je přehledová stránka pro celou skupinu, kde *vidíte*, co se blíží, a u každé položky je místo, kde údaje *upravujete*. Stránka [Nadcházející](#the-upcoming-page) spojuje všechny datované záznamy do jednoho seznamu.

Karty položky uvedené níže (**Záruka**, **Zápůjčka**, **Servis**, **Údržba**) a karta **Připomínky** jsou na úplné stránce položky. Rychlý náhled karty nemá: zvolte v něm **Zobrazit všechny podrobnosti**.

:::note[Chybí nějaká sekce?]
Správce skupiny může pro celou skupinu skrýt sekce **Záruky**, **Údržba a opravy**, **Výpůjčky** a **Nadcházející**. Skrytá sekce zmizí z postranního panelu, ze **Sestav a analýz** i ze stránek položek a přestanou chodit její e-mailové připomínky; položky si data, která už mají, ponechají. Viz [Skrytí sekcí, které skupina nepoužívá](../groups-and-sharing/#hide-sections-the-group-doesnt-use).
:::

## Záruky {#warranties}

Záruka se u položky eviduje jako jediné datum konce a nepovinné poznámky. Podle tohoto data Inventario řadí položky do skupin podle stavu a posílá připomínky, než záruka skončí.

### Přidání nebo změna data záruky {#add-or-change-a-warranty-date}

Údaje o záruce jsou přímo u položky. Karta **Záruka** položky je jen souhrn pro čtení, takže datum nastavíte úpravou položky.

1. Otevřete položku a zvolte **Upravit**.
2. Přejděte do části formuláře **Záruka**.
3. Vyplňte **Konec záruky**, tedy datum, kdy končí záruka výrobce nebo prodejce. Pokud žádnou záruku sledovat nechcete, nechte pole prázdné.
4. Případně přidejte **Poznámky k záruce**: registrační číslo, číslo rozšířené záruky, kontakt a podobně.
5. Klikněte na **Uložit změny**. Karta **Záruka** položky teď ukazuje stav, datum konce a počet zbývajících dní (nebo jak dávno záruka vypršela).

Dialog po krocích, který otevírá **Všechna pole**, má stejná dvě pole v kroku **Záruka**; datum se tam jmenuje **Záruka vyprší dne**.

:::tip
Chcete-li mít účtenku nebo záruční list po ruce, použijte tlačítko **Nahrát doklad** na kartě Záruka položky. Otevře stejný dialog pro nahrávání jako karta **Soubory**. Viz [Soubory a fotky](../files-and-photos/).
:::

:::note
Položky s množstvím větším než 1 se považují za sadu a záruku pro jednotlivé kusy nepodporují. Pokud potřebujete záruku u jednoho kusu, oddělte ho jako samostatnou položku.
:::

### Stránka Záruky {#the-warranties-page}

Upozornění vedle **Záruky** v postranním panelu počítá kartu **Brzy vyprší**.
Když je tato karta prázdná, upozornění zmizí.

Záruka kryje položku až do data konce včetně. Dny se počítají v UTC: v den
konce platí záruka až do půlnoci UTC, bez ohledu na vaše časové pásmo. Záruka,
která skončí do 60 dnů, položku stále kryje, takže se počítá jako platná i
jako brzy vyprší.

Údaje o zárukách počítají jen položky, které stránka **Všechny položky**
zobrazuje ve výchozím stavu: používané položky, které nečekají na kontrolu.
Prodaná, ztracená nebo ukradená položka nebo položka označená jako koncept si
datum záruky ponechá, ale není na žádné kartě ani v žádném počtu. **Sestavy a
analýzy**, tato stránka, postranní panel, váš profil i údaj **Dnes v záruce**
v oblasti počítají stejně.

Pro přehled celé skupiny otevřete v postranním panelu **Záruky**. Nahoře jsou
tři souhrnné karty, jejichž součet odpovídá těmto položkám: **Dnes v záruce**
s počtem záruk, které skončí do 60 dnů, **Vypršené** a **Bez data konce**.
Pod nimi jsou karty, pomocí kterých se můžete soustředit vždy na jeden seznam:

| Karta | Co obsahuje |
| --- | --- |
| **V záruce** | Všechny záruky, které dnes kryjí svou položku; nahoře ta, která skončí nejdřív. |
| **Brzy vyprší** | Platné záruky, které skončí v příštích 60 dnech. Tato karta se otevře jako první. |
| **Vypršené** | Záruky, jejichž datum konce uplynulo; nahoře ty, které vypršely naposledy. |
| **Bez data konce** | Položky, které nemají nastavené datum konce záruky. |

Filtr **Záruka** na stránce **Všechny položky** nabízí stejná období bez
překryvu: **Zbývá víc než 60 dní**, **Brzy vyprší**, **Vypršené** a
**Bez data konce**. Při výchozím skrytí neaktivních položek vyberte první dvě
a seznam bude obsahovat stejné položky jako **Dnes v záruce**.

Každý řádek ukazuje název položky, její oblast, datum konce a barevný řádek „**zbývá N dnů**“ nebo „**před N dny**“, takže naléhavost poznáte na první pohled. Kliknutím na řádek přejdete přímo na kartu **Záruka** dané položky.

## Zapůjčeno (zápůjčky) {#lent-out-loans}

Když něco zapůjčíte kamarádovi, členovi rodiny nebo kolegovi, můžete si zapsat, kdo věc má a kdy ji má vrátit. Inventario položku ponechá ve vašem inventáři, ale označí ji jako **Zapůjčeno** a může vám připomenout, kdy se má vrátit nebo že je vrácení po termínu.

![Stránka Zapůjčeno s tabulkou zápůjček: položka, vypůjčitel, datum zapůjčení a vrácení a stav u každého řádku](../../../assets/screenshots/lent-out.png)

:::note
Stejně jako záruky a údržbu nelze ani zapůjčení sledovat u sady (položky s množstvím větším než 1). Pokud chybí tlačítko **Zapůjčit…**, rozdělte položku na samostatné kusy a zapůjčte jeden z nich.
:::

### Zapůjčení položky {#lend-an-item-out}

1. Otevřete položku a přejděte na její kartu **Zápůjčka**.
2. Klikněte na **Zapůjčit…**.
3. V dialogu **Zapůjčit** vyplňte:
   - **Vypůjčitel** – kdo položku má (povinné), například „Anna z účtárny“.
   - **Kontakt** – nepovinný volný text (telefon, e-mail, @uživatel) pro vaši potřebu.
   - **Zapůjčeno dne** – ve výchozím stavu dnešní datum; změňte ho, pokud jste věc zapůjčili dřív.
   - **Vrátit do** – nepovinné. Pro zápůjčku bez termínu nechte prázdné.
   - **Poznámka** – nepovinné, cokoli, co stojí za zapamatování.
4. Klikněte na **Zapůjčit**. Na kartě Zápůjčka se teď zobrazí karta aktuální zápůjčky.

:::note
Položka může být vždy jen na jednom místě: pokud je právě v opravě (viz [V servisu](#in-service-repairs)), musíte ji nejdřív označit jako přijatou zpět, a teprve pak ji můžete zapůjčit.
:::

### Vrácení, úprava a odstranění zápůjčky {#mark-a-return-edit-or-remove-a-loan}

Na kartě **Zápůjčka** položky se otevřená zápůjčka zobrazuje jako karta:

- **Označit jako vrácené** – uzavře zápůjčku a jako datum vrácení zaznamená dnešek.
- **Upravit** – u otevřené zápůjčky změní jméno vypůjčitele, kontakt, poznámku nebo termín vrácení. (Datum zapůjčení je kvůli auditu pevné; u již vrácené zápůjčky jsou uzamčená i data. Pokud potřebujete datum opravit, zápůjčku smažte a vytvořte znovu.)
- **Odstranit** – smaže záznam o zápůjčce. Slouží k opravě překlepu; historie minulých zápůjček se obvykle zachovává.

Vrácené zápůjčky se přesunou do seznamu **Minulé zápůjčky** pod kartou, takže máte přehled o tom, kdo si co půjčil.

### Stránka Zapůjčeno {#the-lent-out-page}

Dvě čísla vedle **Zapůjčeno** a **V servisu** v postranním panelu udávají
v tomto pořadí počet otevřených záznamů a záznamů po termínu. Například
**(7) (2)** znamená, že dva ze sedmi otevřených záznamů jsou po termínu. Počet
po termínu se zbarví červeně a položka v panelu ztuční. Záznamy s termínem
dnes nebo bez termínu jsou stále v termínu. Data se mění o půlnoci UTC.

Každá karta počítá celou skupinu. Pokud je karta prázdná, zvolte
**Zobrazit vše** a vrátíte se k historii. Před první zápůjčkou nebo opravou
vás **Otevřít položky** zavede do aktuální skupiny, kde si vyberete položku.

Pro tabulku všech zápůjček ve skupině otevřete v postranním panelu **Zapůjčeno**. Filtrujte pomocí karet nahoře:

- **Vše** – všechny zápůjčky (výchozí).
- **Otevřené** – všechny dosud nevrácené zápůjčky včetně těch po termínu.
- **Po termínu** – otevřené zápůjčky, jejichž termín vrácení uplynul.
- **Vrácené** – uzavřené zápůjčky.

Každý řádek ukazuje položku, vypůjčitele (s kontaktem, pokud jste ho zadali), datum zapůjčení, termín a stav: **Otevřená**, **Po termínu o N dní** nebo **Vráceno** s datem. Kliknutím na název položky ji otevřete a zápůjčku spravujete na její kartě **Zápůjčka**.

## V servisu (opravy) {#in-service-repairs}

Když předáte položku do dílny nebo servisu, zaznamenejte to u položky. Položka zůstane ve vašem inventáři s označením **V servisu**, dokud ji neoznačíte jako přijatou zpět. Stejně jako u zápůjček nelze do servisu odeslat sadu (položku s množstvím větším než 1).

### Odeslání položky do servisu {#send-an-item-for-service}

1. Otevřete položku a přejděte na její kartu **Servis**.
2. Klikněte na **Odeslat do servisu…**.
3. V dialogu **Odeslat do servisu** vyplňte:
   - **Poskytovatel servisu** – dílna nebo servisní středisko (povinné).
   - **Kontakt na poskytovatele** – nepovinný volný text (telefon, e-mail, adresa).
   - **Důvod** – nepovinné, co se opravuje.
   - **Datum odeslání** – ve výchozím stavu dnešní datum.
   - **Očekáváno zpět** – nepovinné.
   - **Náklady (nepovinné)** – částka s měnou ve výběru vedle ní. Výběr začíná na měně skupiny; pokud je účet v jiné měně, vyberte jinou. Náklady se uloží, jen když zadáte částku. Pro opravu zdarma, například v záruce, zadejte `0`: karta pak ukáže náklady 0.
4. Klikněte na **Odeslat do servisu**. Karta Servis teď ukazuje kartu s poskytovatelem, daty a náklady.

Zapůjčenou položku nelze odeslat do servisu: nejdřív označte zápůjčku jako vrácenou.

### Označení přijetí zpět {#mark-it-received-back}

Na kartě **Servis** položky se otevřený servis zobrazuje jako karta:

- **Označit jako přijaté zpět** – uzavře servis a jako datum vrácení zaznamená dnešek.
- **Odebrat** – smaže servisní záznam. Slouží k opravě překlepu; historie se obvykle zachovává.

Dokončené servisy se přesunou do seznamu **Předchozí servisy** pod kartou.

### Stránka V servisu {#the-in-service-page}

Počty v postranním panelu a karty fungují [stejně jako u zápůjček](#the-lent-out-page).
Při více než 50 záznamech použijte ovládání stránek pod tabulkou.

Pro tabulku všech servisních záznamů ve skupině otevřete v postranním panelu **V servisu**. Uvádí položku, poskytovatele, důvod, data, náklady a stav: **U poskytovatele**, **Po termínu o N dní**, jakmile uplyne očekávané datum vrácení, nebo **Zpět** s datem vrácení. Karty nahoře zobrazují záznamy **Vše**, **Otevřené**, **Po termínu** nebo **Dokončeno**.

## Plány údržby {#maintenance-schedules}

Plán údržby je pravidelná péče spojená s položkou: výměna vodního filtru, výměna oleje, odvápnění přístroje. Nastavíte, jak často se má provádět, a Inventario sleduje příští termín a připomene vám ho předem.

Pokud vaše skupina nemá žádné plány, zvolte na stránce **Údržba** tlačítko **Otevřít položky**. Plány mohou přidávat členové, kteří smějí upravovat položky.

![Stránka Údržba před prvním plánem s tlačítkem Otevřít položky](../../../assets/screenshots/maintenance.png)

### Přidání plánu {#add-a-schedule}

1. Otevřete položku a přejděte na její kartu **Údržba**.
2. Klikněte na **Přidat plán**.
3. Vyplňte dialog **Přidat plán údržby**:
   - **Název** – o jaký úkon jde, například „Vyměnit vodní filtr“.
   - **Každých (dní)** – jak často se úkon opakuje.
   - **Příští termín (nepovinné)** – první termín. Když ho necháte prázdný, první termín se nastaví o jeden interval od dneška.
   - **Poznámky** – nepovinné podrobnosti, například „Použít filtr NSF-53, balí se po 2 kusech“.
4. Klikněte na **Vytvořit**. Plán se zobrazí u položky i na stránce **Údržba** skupiny.

:::note
Stejně jako záruky a zápůjčky nelze ani údržbu nastavit u sady (množství větší než 1). Nejdřív ji rozdělte na samostatné položky.
:::

### Udržování plánu v aktuálním stavu {#keep-a-schedule-up-to-date}

Každá karta plánu na kartě **Údržba** nabízí:

- **Provedl jsem to** – zaznamená dnešek jako datum posledního provedení a posune příští termín o interval. Použijte ho pokaždé, když úkon dokončíte.
- **Upravit** – změní název, interval, termín nebo poznámky.
- **Smazat** – odstraní plán.
- **Přepínač** pro pozastavení plánu. Pozastavený plán neposílá připomínky a má odznak **Pozastaveno**; až budete chtít připomínky znovu, přepněte ho zpět.

Karty jsou podbarvené a označené podle naléhavosti: **Po termínu** (s počtem dní) nebo **Brzy splatné**, když je příští termín do dvou týdnů.

### Stránka Údržba {#the-maintenance-page}

Pro tabulku všech plánů ve skupině, seřazenou podle příštího termínu, otevřete v postranním panelu **Údržba**. Každý řádek ukazuje položku, název plánu a jeho interval, příští termín (s odznakem **Po termínu** nebo **Brzy splatné**) a kdy byl úkon naposledy proveden. Kliknutím na název položky otevřete její kartu **Údržba**. Řádky po termínu nebo s blížícím se termínem jsou zvýrazněné. Pozastavené plány v seznamu zůstávají. Při více než 100 plánech použijte čísla stránek pod tabulkou.

## Připomínky k položkám {#item-reminders}

Připomínka k položce je datum, které si chcete u jedné položky pamatovat a které nepokrývá žádná z předchozích sekcí: konec lhůty pro vrácení, obnovení pojištění, technická kontrola vozidla, obnovení předplatného. Zadáte název a datum, zvolíte, kolik dní předem chcete e-mail, a případně nastavíte opakování.

### Přidání připomínky {#add-a-reminder}

1. Otevřete položku. Karta **Připomínky** je na kartě **Podrobnosti**, pod údaji položky.
2. Klikněte na **Přidat připomínku**.
3. Vyplňte dialog **Přidat připomínku**:
   - **Název** – čeho se datum týká, například „Konec lhůty pro vrácení“.
   - **Datum** – samotné datum, mezi lety 1900 a 2200. U opakované připomínky je to první výskyt.
   - **Připomenout (dní předem)** – jeden nebo více počtů dní oddělených čárkami, například `30, 7, 1`. Pro e-mail přímo v den termínu použijte `0`. Můžete zadat až pět hodnot, každou od 0 do 365. U opakované připomínky musí být každá hodnota kratší než interval opakování, přičemž měsíc se počítá jako 28 dní a rok jako 365: týdenní připomínka přijme hodnoty do 6, měsíční do 27.
   - **Opakování** – **Neopakovat**, **Denně**, **Týdně**, **Měsíčně** nebo **Ročně**. Když se připomínka opakuje, nastavuje interval pole **Každých**, takže **Měsíčně** s polem **Každých (měsíců)** nastaveným na 3 znamená jednou za čtvrtletí.
4. Klikněte na **Vytvořit**.

Každá připomínka na kartě ukazuje svůj název, pravidlo opakování, předstihy a příští datum s počtem zbývajících dní. Tlačítky tužky a koše na řádku ji upravíte nebo smažete.

Opakovaná připomínka se po uplynutí data sama posune na další datum. Měsíční připomínka nastavená na 31. den připadne v kratších měsících na poslední den (30. dubna, 28. nebo 29. února) a v měsíci, který 31. den má, se na něj vrátí; roční připomínka nastavená na 29. února připadne v ostatních letech na 28. února. Jednorázová připomínka, jejíž datum uplynulo, zůstane na kartě s odznakem **Uplynulo**, dokud ji nesmažete.

Smazáním položky se položka přesune do [koše](../trash/) i se svými připomínkami: dokud tam je, neposílají nic, a po obnovení položky se vrátí. Trvalým smazáním položky se smažou i ony. Smazáním účtu se smažou připomínky, které jste vytvořili, včetně těch u položek ve sdílené skupině. Zápůjčky, servisní záznamy a plány údržby, které jste zaznamenali u položky ve sdílené skupině, u položky zůstanou a přejdou na vlastníka skupiny.

## Stránka Nadcházející {#the-upcoming-page}

V postranním panelu otevřete **Nadcházející** a uvidíte jeden seznam všeho, co má ve skupině blížící se datum, od nejstaršího:

- připomínky k položkám, k jejich příštímu datu;
- konce záruk;
- vrácení zápůjček včetně těch po termínu;
- termíny údržby včetně plánů po termínu.

Seznam ukazuje jen položky ve stavu **Používá se**. Položka označená koncovým stavem, jako je **Prodáno** nebo **Ukradeno** (viz [Životní cyklus stavu](../items/#status-lifecycle)), ze seznamu zmizí a vrátí se, když ji vrátíte do stavu **Používá se**.

![Stránka Nadcházející se seznamem připomínek k položkám, konců záruk, zápůjček a údržby podle data, s kartami pro jednotlivé druhy a výběrem období](../../../assets/screenshots/upcoming.png)

Karty (**Vše**, **Připomínky**, **Záruky**, **Zápůjčky**, **Údržba**) seznam zúží a výběrem období se podíváte **Příštích 30 dní** (výchozí), **Příštích 90 dní** nebo **Příštích 12 měsíců** dopředu. Zápůjčky a údržba po termínu se zobrazují vždy, bez ohledu na období. Každý řádek ukazuje položku, čeho se datum týká, samotné datum a kolik dní zbývá nebo jak dlouho je po termínu; kliknutím otevřete položku na odpovídající kartě.

## E-mailové připomínky {#reminder-emails}

Inventario posílá e-mailové připomínky, abyste tyto stránky nemuseli neustále kontrolovat:

- **Záruky** – 60, 30 a 7 dní před datem konce, pokud nezvolíte jiné dny.
- **Zápůjčky** – určitý počet dní před tím, než se má zapůjčená položka vrátit (7, pokud vy nebo váš správce nezvolíte jiný počet), a ještě jednou, když je vrácení po termínu.
- **Údržba** – 14, 7 a 1 den před každým termínem, pokud nezvolíte jiné dny, a ještě jednou, když je úkon po termínu.
- **Připomínky k položkám** – v dny před datem, které jste u dané připomínky zvolili. Chodí tomu, kdo připomínku vytvořil, pokud je stále členem skupiny.

Připomínky záruk a údržby chodí vlastníkům a správcům skupiny, každému ve dny, které si zvolil. Pokud skupina nemá ani jedny, chodí tomu, kdo položku přidal.

Pro sekci, kterou skupina [skryje](../groups-and-sharing/#hide-sections-the-group-doesnt-use), se žádné e-mailové připomínky neposílají. Připomínky k položkám chodí dál bez ohledu na to, co skupina skryje.

E-mailové připomínky se posílají jen pro položky ve stavu **Používá se**. Položka označená jako **Prodáno**, **Ztraceno**, **Vyřazeno**, **Odepsáno**, **Darováno** nebo **Ukradeno** nedostává připomínky záruk, zápůjček, údržby ani připomínky k položkám. Když ji vrátíte do stavu **Používá se**, odešlou se připomínky, které jsou stále aktuální, stejně jako u položky obnovené z [koše](../trash/).

Každý e-mail k určitému datu se posílá jen jednou. Pokud Inventario neběželo, když nastal některý předstih, pošle jediný e-mail pro nejbližší dosažený předstih, ne jeden za každý zmeškaný den. Delší předstih se po kratším už neposílá, takže pokud k předstihům záruk přidáte 90, položka, jejíž záruka končí příští týden, nebo položka, která už dostala e-mail 60 dní předem, žádný nový e-mail nedostane; položka, které zbývá 75 dní, dostane e-mail pro 90 dní hned.

### Volba předstihů {#choose-your-lead-times}

V části **Předvolby → Oznámení** má každý z řádků **Konec záruky**, **Připomínky údržby** a **Připomínky zápůjček** pole **Dní předem**. Tato nastavení jsou jen vaše: ostatní členové skupiny mají svá vlastní.

- U záruk a údržby zadejte až pět celých čísel od 1 do 365 oddělených čárkami, například `90, 30, 7`.
- U zápůjček zadejte jedno celé číslo od 1 do 60. Platí pro položky, které zapůjčujete vy.

Pole se uloží, když ho opustíte nebo stisknete Enter. Chcete-li se vrátit k výchozím dnům, nechte ho prázdné nebo zvolte **Použít výchozí**. Pokud je daná připomínka vypnutá, pole není k dispozici.

Které z těchto připomínek dostáváte, určíte v části **Předvolby → Oznámení**, kde mají **Konec záruky**, **Připomínky údržby**, **Připomínky zápůjček** a **Připomínky položek** každá vlastní přepínač, vedle nastavení kanálů e-mailu a push oznámení. Úplný seznam najdete na stránce [Nastavení a účet](../settings-and-account/).

:::caution
Připomínky se posílají na e-mailovou adresu vašeho účtu, takže dbejte, aby byla aktuální. Pozastavené plány údržby a vrácené zápůjčky připomínky nevytvářejí.
:::

:::note
Připomínky k vlastním polím typu datum zatím k dispozici nejsou. Pro jakékoli jiné datum, které chcete sledovat, použijte připomínku k položce.
:::

## Zálohy {#backups}

[Záloha](../backup-and-restore/) skupiny obsahuje u každé položky zápůjčky,
servisní záznamy, plány údržby, vazby na spotřební materiál a připomínky a
obnovení je vrátí spolu s položkou. Kdo se stane jejich autorem a které
e-mailové připomínky může obnovení poslat znovu, popisuje část
[Zápůjčky, údržba a připomínky](../backup-and-restore/#loans-maintenance-and-reminders).

## Související návody {#related-guides}

- [Položky](../items/) – přidávání položek a úprava jejich údajů včetně kroku Záruka.
- [Soubory a fotky](../files-and-photos/) – připojování účtenek, certifikátů a návodů.
- [Sestavy a analýzy](../reports/) – přehledy inventáře k tisku.
- [Nastavení a účet](../settings-and-account/) – předvolby oznámení.
