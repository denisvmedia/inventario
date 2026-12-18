---
title: Začínáme
description: Rychlá prohlídka Inventaria a postup, jak přidat první položku ručně nebo pomocí AI.
sourceHash: "7cf882bd7646c52c110003de9647498aea80a95d"
---

Vítejte! Inventario vám pomůže mít přehled o všem, co vlastníte: co to je, kde to je, kolik to stálo a které záruky ještě platí. Tato stránka vás provede od prázdného účtu k první uložené položce a pak vás odkáže na podrobnější návody.

Když se přihlásíte nebo přepnete skupinu, otevře se stránka **Všechny položky**
vybrané skupiny. Vyhledejte název nebo sériové číslo, zvolte **Přidat položku**,
nebo použijte **Přidat ze souborů**, pokud má vaše skupina přístup k přidávání
položek ze souborů.

![Všechny položky s hledáním a tlačítky pro přidání](../../../assets/screenshots/items-list.png)

:::tip[Projděte si vestavěnou prohlídku]
Aplikace obsahuje krátkou prohlídku postranního panelu: **Přidat položku**, Sestavy a analýzy, Umístění, Všechny položky, Záruky a Soubory. Spustí se sama, když poprvé otevřete skupinu. Pokud ještě žádnou skupinu nemáte, prohlídka počká, až nějakou vytvoříte nebo se k nějaké připojíte.

Chcete-li prohlídku vidět znovu, otevřete uživatelskou nabídku (klikněte na své jméno dole v postranním panelu) a zvolte **Znovu spustit prohlídku produktu**, nebo otevřete **Předvolby → Nápověda a podpora** a zvolte **Znovu spustit prohlídku produktu**. Prohlídka ukazuje na postranní panel, takže se v okně příliš úzkém na jeho zobrazení nenabízí.
:::

## Vytvoření účtu {#create-your-account}

Na přihlašovací stránce zvolte **Vytvořte si ho**. Zadejte jméno, e-mail a
heslo, přijměte podmínky a klikněte na **Vytvořit účet**.

Heslo musí mít alespoň 8 znaků a může jich mít až 256. Počítají se jakékoli
znaky: písmena libovolné abecedy, číslice, symboly i mezery. Několik
nesouvisejících slov dá heslo, které se snadno pamatuje a těžko uhodne.

Inventario odmítne heslo, které se snadno uhodne, a formulář řekne, které
z těchto pravidel porušuje:

- **Běžné heslo**: jedno z asi 144 000 hesel, která lidé používají nejčastěji,
  i s číslicemi nebo symboly přidanými na začátek nebo na konec
  (`Password123`, `!!monkey!!`), napsané s klávesnicí přepnutou na jiné
  rozložení (americké, ruské nebo české) nebo bez diakritiky. Provozovatel
  vašeho serveru může do seznamu přidat vlastní hesla.
- **Vaše vlastní údaje**: slovo „inventario“, vaše e-mailová adresa nebo
  jméno, nebo jejich část, třeba část e-mailu před zavináčem nebo jedno slovo
  jména (`jana.novakova`, `Novakova1990`).
- **Jednoduchý vzor**: jeden znak nebo skupina znaků stále dokola
  (`aaaaaaaa`, `abcabcabc`), posloupnost (`abcdefgh`, `87654321`) nebo řada
  kláves (`qwertyui`, `asdfghjk`).

Číslice nebo symboly na začátku či na konci pravidla pominou, jen když
zbudou aspoň čtyři znaky: `Password123` a `Novakova1990` budou odmítnuta,
`cat2024!!` ne.

Další obrazovka vám v jazyce, ve kterém jste se zaregistrovali, sdělí, na co
váš účet čeká:

- **Zkontrolujte svůj e-mail**: otevřete odkaz v ověřovacím e-mailu. Stránka
  potvrdí vaši adresu a tlačítko **Přihlásit se** otevře přihlašovací
  formulář. Odkaz platí 24 hodin; pokud vypršel, stránka, kterou otevře,
  nabídne **Požádat o nový odkaz**.
- **Čeká na schválení**: tento server schvaluje nové účty ručně. Přihlásit se
  můžete, jakmile váš účet aktivuje správce.

Pokud jste se zaregistrovali na základě pozvánky, krok s e-mailem odpadá. Inventario
vás přihlásí a přidá do skupiny.

## Nastavení první skupiny {#set-up-your-first-group}

Pokud jste se zaregistrovali přímo, klikněte na uvítací stránce na **Vytvořit
skupinu**. Pojmenujte skupinu a zkontrolujte pole **Měna skupiny**. Vyberte měnu,
ve které chcete vést hodnoty položek a součty. Její pozdější změna vyžaduje
[migraci měny](../groups-and-sharing/#the-group-currency).
Ponechte **Domácnost** nebo zvolte **Sbírka** a klikněte na **Vytvořit
skupinu**. Nová skupina se otevře na stránce **Všechny položky**, která zůstane
prázdná, dokud nepřidáte první položku. Jakmile skupina obsahuje položky,
objeví se její součty na stránce [Sestavy a analýzy](../reports/).

Pokud vás někdo pozval do své skupiny, vlastní skupinu nepotřebujete. Otevřete
odkaz s pozvánkou, který jste dostali e-mailem nebo ve zprávě, a zvolte
**Přijmout pozvánku**. Uvítací stránka totéž uvádí pod textem **nebo se
připojte pozvánkou**.

Pokud jste před přihlášením začali volbou **Přidejte svou první položku**,
formulář první skupiny se otevře s navrženým názvem a měnou. Obojí
zkontrolujte, vyberte typ inventáře a klikněte na **Vytvořit skupinu**. Pokud
vás aplikace vyzve, zadejte hodnoty položky v měně skupiny a klikněte na
**Uložit položku**. Pořizovací cena zůstane v měně, ve které jste platili.
Otevře se vaše položka s připojenými soubory. U konceptu zkontrolujte údaje a
zvolte [**Označit jako zkontrolovanou**](../items/#drafts-of-an-existing-item).

## Přidání první položky {#add-your-first-item}

**Položka** je cokoli, co chcete evidovat: spotřebič, notebook, kus nábytku, nářadí. Údaje můžete vyplnit ručně, nebo nechat AI přečíst fotku či účtenku a předvyplnit je za vás.

1. Klikněte na **Přidat položku**. Tlačítko najdete v postranním panelu i na
   stránce **Všechny položky**.
2. Dialog **Přidat položku** se otevře na kroku **Vyplnit pomocí AI**, pokud je
   skenování pomocí AI k dispozici, jinak na kroku **Základní údaje**. Na kroku
   **Vyplnit pomocí AI** můžete začít dvěma způsoby:
   - **Vyplnit pomocí AI** – přetáhněte fotku nebo PDF s účtenkou či fakturou a nechte AI formulář předvyplnit (viz [Vyplnění pomocí AI](#fill-with-ai) níže).
   - **Vyplnit ručně** – údaje zadáte sami.
3. Vyplňte krok **Základní údaje**: název, typ, množství a hlavní údaje.
   Jednoduché položce to stačí; uložte ji kliknutím na **Přidat položku**.
4. Chcete-li zadat víc, klikněte místo toho na **Pokračovat** a projděte další
   kroky. Tlačítko **Přidat položku** je na každém kroku.
   - **Nákup** – datum nákupu, cena a měna.
   - **Záruka** – datum konce záruky a poznámky.
   - **Doplňky** – nepovinná pole včetně štítků.
   - **Soubory** – volitelně připojte fotky, účtenky nebo návody (můžete je přidat i později).
5. Nová položka se otevře, abyste ji mohli zkontrolovat.

![Dialog Přidat položku s možnostmi Vyplnit pomocí AI a Vyplnit ručně](../../../assets/screenshots/add-item-fill-with-ai.png)

:::note
Položku lze uložit i bez zařazení do umístění. Pokud zařazení vynecháte, objeví se u položky malý panel s nabídkou **Umístit do umístění**. Můžete to udělat kdykoli, nebo položku nechat nezařazenou.
:::

Na telefonu vyplní dialog **Přidat položku** i ostatní dlouhé formuláře celou
obrazovku a jejich tlačítka jsou dole. Během psaní zůstávají tlačítka nad
klávesnicí na obrazovce. Gesto zpět zavře formulář stejně jako jeho tlačítko
pro zavření a nechá vás na stránce, takže se vás **Přidat položku** i tak
zeptá, zda uložit to, co jste zadali.

Položku můžete začít vyplňovat ještě před přihlášením, na veřejné úvodní
stránce. Když formulář zavřete, zvolte **Ponechat v zařízení** a pokračujte k
vytvoření účtu. Přihlášení dokončete ve stejném prohlížeči, aby Inventario
našlo váš koncept i soubory. Pokud ještě nemáte žádnou skupinu,
[nastavte první skupinu](#set-up-your-first-group). Pokud už patříte do více
skupin, vyberte, kam položku uložit.

Úplný popis všech polí najdete na stránce [Položky](../items/).

### Vyplnění pomocí AI {#fill-with-ai}

Pokud je na vašem serveru zapnuté skenování pomocí AI, může AI přečíst fotku nebo dokument a formulář položky za vás předvyplnit.

1. Klikněte na **Přidat položku**. Dialog se otevře na kroku **Vyplnit pomocí AI**.
2. Přetáhněte soubory, nebo je vyberte kliknutím. Podporované formáty: **JPG, PNG, WEBP, HEIC/HEIF nebo PDF**, nejvýše **5 souborů** najednou. Nejlépe funguje ostrá fotka položky i s jejím štítkem (nebo PDF s účtenkou či fakturou).
3. Klikněte na **Naskenovat soubory**. AI soubory přečte a ukáže vám údaje, které z nich získala, u každého s ukazatelem jistoty.
4. V kroku **Zkontrolujte rozpoznané údaje** zrušte zaškrtnutí všeho, co vypadá chybně, a zvolte **Použít tyto hodnoty**, čímž formulář předvyplníte.
5. Položku dokončete a uložte jako obvykle. Naskenované soubory se k položce připojí automaticky.

:::caution
Pokud skenování pomocí AI není k dispozici, otevře se dialog **Přidat položku** na kroku **Základní údaje** s poznámkou, která to vysvětluje, a údaje vyplníte ručně. Počet skenování je také omezený, aby se o kapacitu všichni dělili spravedlivě, takže vás aplikace může občas požádat, abyste chvíli počkali a zkusili to znovu.
:::

## Orientace v aplikaci {#find-your-way-around}

Postranní panel vlevo uvádí stránky skupiny, ve které jste, rozdělené do
sekcí:

- **Inventář**: **Všechny položky**, **Umístění**, **Soubory** a **Sestavy a
  analýzy**.
- **Sledování**: práce, která na vás čeká. **Schránka**, **Nadcházející**,
  **Záruky**, **Údržba**, **Zapůjčeno** a **V servisu** a pod nimi vaše
  [uložené pohledy](../items/#saved-views). Sekce, kterou skupina
  [skrývá](../groups-and-sharing/#hide-sections-the-group-doesnt-use), se
  nezobrazuje.
- **Katalog**: **Štítky**, **Prodejci**, **Typy položek** a **Vlastní pole**.
- **Skupina**: **Členové**, **Záloha**, **Nastavení skupiny** a **Koš**.
- **Osobní**: váš **Profil** a vaše **Předvolby**.

Sekce **Katalog** a **Skupina** jsou na začátku sbalené. Kliknutím na název
sekce ji otevřete nebo zavřete; aplikace si vaši volbu v tomto prohlížeči
zapamatuje. Stránka, kterou otevřete odjinud, například odkazem na **Koš**,
rozbalí svou sekci a posune k ní postranní panel.

**Nápověda** a uživatelská nabídka s vaším jménem zůstávají dole v postranním
panelu. Když je seznam vyšší než okno, jeho okraj vybledne a tlačítko
**Další** ho posune.

Tlačítko vlevo na horní liště sbalí postranní panel do úzkého sloupce ikon a
znovu ho otevře. Ikony pokrývají všechny stránky včetně sbalených sekcí; když
na některou najedete myší, uvidíte její název. Na telefonu stejné tlačítko
otevře postranní panel přes stránku a výběrem stránky se panel zavře.

Při ovládání klávesnicí zobrazí první stisk klávesy Tab na stránce v levém
horním rohu odkaz **Přeskočit na hlavní obsah**. Stisknutím klávesy Enter na
něm přeskočíte postranní panel i horní lištu; další Tab přejde na první
ovládací prvek stránky.

## Vyhledávání {#find-anything}

Pole **Hledat…** v horní části každé stránky prohledává skupinu, ve které jste.
Na telefonu je to tlačítko s lupou. Odkudkoli také můžete stisknout `Ctrl+K`
(`⌘K` na Macu). Obojí otevře stejné okno hledání; zavřete ho klávesou `Esc`.

Když napíšete název stránky, například `zapůjčeno` nebo `v servisu`, můžete na
ni rovnou přejít: stránka se zobrazí jako první pod nadpisem **Stránky** spolu se
sekcí postranního panelu, do které patří, a `Enter` ji otevře. Skupina
**Stránky** obsahuje stránky postranního panelu kromě vašich uložených pohledů
a navíc stránku **Hledat**.

Chcete-li najít záznamy, napište alespoň dva znaky. Výsledky jsou seskupené
podle druhu: **Položky**, **Umístění**, **Oblasti**, **Soubory** a **Štítky**,
od každého několik. Výsledek otevřete kliknutím, nebo na něj přejděte
šipkami a stiskněte `Enter`.

- Umístění, oblast nebo štítek mají vedle sebe tlačítko **Zobrazit položky**,
  které otevře seznam položek v daném umístění nebo oblasti, případně položek
  s daným štítkem. Štítek souboru místo toho nabízí **Zobrazit soubory**. Na
  úzké obrazovce tlačítko ukazuje jen ikonu.
- **Všechny nalezené položky** otevře stránku **Všechny položky** se stejným
  hledáním, včetně neaktivních položek.
- **Hledat „…“ napříč položkami, umístěními, soubory…** otevře stránku hledání,
  která uvádí více výsledků každého druhu se stejnými tlačítky **Zobrazit
  položky**. Je to první řádek, pokud dotaz neodpovídá názvu stránky.

Když nic nenapíšete, okno ukáže výsledky, které jste nedávno otevřeli, ať už
odtud, nebo ze stránky hledání, a za nimi **Stránky**. Seznam nedávných
výsledků se ukládá ve vašem prohlížeči, pro vás a zvlášť pro každou skupinu;
nikdo jiný, kdo se v tomto prohlížeči přihlásí, ho neuvidí, a odhlášením se
smaže.

Položky se vyhledávají nejen podle názvu: počítají se i sériová čísla a čísla
dílů, štítky a poznámky. Viz [Hledání položek](../items/#searching-for-items).

## Kam dál {#where-to-go-next}

Když máte první položku uloženou, takto z Inventaria vytěžíte co nejvíc:

- **[Umístění a oblasti](../locations-and-areas/)** – nastavte fyzická místa (dům, garáž, polici), kde vaše položky jsou.
- **[Štítky](../tags/)** – volné popisky jako „křehké“ nebo „na prodej“, které fungují napříč položkami nezávisle na tom, kde jsou věci uložené.
- **[Prodejci](../sellers/)** – obchody a lidé, od kterých jste nakupovali, se vším, co jste od každého koupili.
- **[Typy položek](../item-types/)** – vlastní seznam typů položek skupiny s názvy a ikonami.
- **[Soubory a fotky](../files-and-photos/)** – připojujte účtenky, návody a fotky a procházejte všechny soubory na jednom místě.
- **[Záruky, zápůjčky a údržba](../warranties-loans-maintenance/)** – sledujte, co je v záruce, co jste zapůjčili a jaká údržba vás čeká.
- **[Sestavy a analýzy](../reports/)** – vytvářejte pojistné zprávy a přehledy inventáře, které můžete vytisknout nebo sdílet.
- **[Zálohování a obnovení](../backup-and-restore/)** – exportujte data, abyste měli vlastní kopii nebo je přenesli na jinou instanci.
- **[Skupiny a sdílení](../groups-and-sharing/)** – pozvěte do své skupiny další lidi a každému přidělte roli.

:::tip[Něco nefunguje?]
Stránka [Řešení problémů](../troubleshooting/) popisuje to, co se pokazí nejčastěji: e-mail, který nedorazí, soubor, který nejde nahrát, nebo obnovení, které udělalo víc, než jste chtěli.

Stisknutím `?` kdekoli v aplikaci zobrazíte klávesové zkratky. Chcete-li položit otázku, nahlásit chybu nebo navrhnout funkci, otevřete **Předvolby → Nápověda a podpora → Kontaktovat podporu / sdílet zpětnou vazbu**. Více najdete na stránce [Nastavení a účet](../settings-and-account/).
:::
