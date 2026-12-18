---
title: Typy položek
description: Veďte si vlastní seznam typů položek skupiny s názvy a ikonami a přesouvejte položky z jednoho typu do druhého.
sourceHash: "5bd282444492bfb60d3af11d1873f78d47b9730d"
---

Každá položka má **typ**, například „Elektronika“ nebo „Nábytek“. Podle typu
dostane položka ikonu, když nemá fotku, a podle něj filtruje položky filtr
**Typ** na stránce **Všechny položky**.

Typy položek patří skupině, stejně jako [štítky](../tags/) a
[prodejci](../sellers/). Všichni členové skupiny vidí stejné typy a členové,
kteří smějí upravovat položky, mohou typy přidávat, přejmenovávat a mazat (viz
[Skupiny a sdílení](../groups-and-sharing/)). Typ zůstane ve skupině, i když
člen, který ho přidal, skupinu opustí nebo smaže svůj účet.

Nová skupina začíná se šesti **výchozími** typy: **Spotřebič**,
**Elektronika**, **Vybavení**, **Nábytek**, **Oblečení** a **Ostatní**.
Každý člen vidí jejich názvy ve svém jazyce. Typ, který přidáte vy, si
ponechá název, který jste mu dali, ve všech jazycích.

Správce skupiny může přidat [sadu Sbírka](../groups-and-sharing/#add-the-collection-set)
s typy pro sbírky: **Art**, **Books**, **Coins**, **Stamps**, **Records**,
**Watches** a **Cards**. Vytvoří se s anglickými názvy. Jsou to běžné typy,
které můžete přejmenovat, dát jim jinou ikonu nebo je smazat.

## Otevření stránky Typy položek {#open-the-item-types-page}

V postranním panelu klikněte v sekci **Katalog** na **Typy položek** (když je
sekce sbalená, rozbalte ji kliknutím na **Katalog**), nebo vyhledejte
„Typy položek“ v okně hledání v horní části každé stránky.

Nejdřív jsou uvedeny výchozí typy, potom vaše vlastní typy podle názvu. Každý
řádek ukazuje ikonu a název typu, u šesti výchozích typů odznak **Výchozí** a
počet položek, které daný typ mají. Do počtu se započítávají i položky
označené jako koncept a položky, které se už nepoužívají (prodané, ztracené
a podobně). Položky v [koši](../trash/) se počítají zvlášť, jako „N v koši“.

Když do pole hledání napíšete text, zůstanou jen typy, jejichž název ho
obsahuje. Na velikosti písmen nezáleží.

![Stránka Typy položek se šesti výchozími typy a třemi vlastními typy skupiny](../../../assets/screenshots/item-types.png)

## Přidání typu {#add-a-type}

1. Klikněte na **Nový typ**.
2. Zadejte **Název**, nejvýše 50 znaků. Každý název lze ve skupině použít jen
   jednou: „vozidlo“ a „Vozidlo“ se považují za stejný název. Výchozí typ,
   který má stále výchozí název, drží svůj anglický název, takže název
   „Electronics“ je obsazený, dokud výchozí typ Elektronika nepřejmenujete.
3. Vyberte **Ikonu**.
4. Klikněte na **Vytvořit typ**.

Skupina může mít nejvýše 100 typů položek. Když jich má tolik, smažte nebo
slučte některé typy, než přidáte další.

Typ můžete přidat i při vyplňování položky: otevřete výběr **Typ** a na konci
seznamu zvolte **Nový typ**. Nad formulářem se otevře stejný dialog a typ,
který vytvoříte, se rovnou vybere. Pokud je název už obsazený, dialog vás na
to upozorní a nabídne **Použít {name}**, kterým místo toho vyberete existující
typ.

## Přejmenování typu nebo změna ikony {#rename-a-type-or-change-its-icon}

Najeďte myší na řádek a klikněte na tužku. Po přejmenování si položky svůj typ
ponechají, takže hned ukazují nový název.

Výchozí typ má pole pro název prázdné, dokud ho nepřejmenujete. Když ho
necháte prázdné, zůstane výchozí název, který každý člen vidí ve svém jazyce.
Název, který zadáte, se ve všech jazycích zobrazuje tak, jak jste ho napsali.

## Mazání a slučování typů {#delete-or-merge-types}

Najeďte myší na řádek a klikněte na ikonu koše.

- Když typ nemá žádná položka ani žádný [koncept](../items/#save-as-draft),
  potvrďte a typ se odstraní.
- Když ho položky mají, dialog uvede, kolik jich je (včetně koše), a zeptá se,
  do kterého typu se mají přesunout. Vyberte ho a klikněte na **Přesunout
  položky a smazat**: všechny tyto položky dostanou vybraný typ a potom se
  typ smaže. Koncepty s tímto typem se započítají také a přesunou se spolu
  s položkami.
- Když ho mají jen koncepty, dialog uvede, kolik jich je, a tlačítko se jmenuje
  **Přesunout koncepty a smazat**.

Koncept, který je otevřený v jiném okně, zatímco se jeho typ přesouvá, nemůže
změnu přepsat uložením: v tom okně se zobrazí, že se koncept změnil jinde.

Chcete-li sloučit dva typy, jeden smažte a jeho položky přesuňte do druhého.

Skupina má vždy alespoň jeden typ, takže její poslední typ smazat nelze.
Výchozí typy se dají smazat stejně jako ostatní.

Pokud jiný člen smaže typ, který máte vybraný ve formuláři položky, výběr
**Typ** vás upozorní, že byl typ smazán. Před uložením vyberte jiný.

## Zobrazení všech položek jednoho typu {#see-every-item-of-a-type}

Klikněte na název typu na stránce Typy položek nebo na stránce položky pod
jejím názvem. Otevře se stránka **Všechny položky** s nastaveným filtrem typu
a se zobrazenými neaktivními položkami, takže seznam obsahuje stejné položky,
jaké zahrnuje počet. Na stránce **Všechny položky** nabízí nabídka **Typ**
na panelu nástrojů typy vaší skupiny (viz
[Položky](../items/#the-all-items-page-search-filter-sort)).

## Vlastní pole typu {#custom-fields-of-a-type}

[Vlastní pole](../custom-fields/#offer-a-field-on-item-types) lze nabízet
u položek některých typů, pro každý s vlastní výchozí hodnotou. Když takový typ
vyberete ve formuláři položky, zobrazí se tato pole a vyplní se jejich výchozí
hodnoty. Smazáním typu se typ odebere z polí, u kterých byl nabízen.

## Typy položek při skenování pomocí AI {#item-types-read-by-ai}

Když funkce [Vyplnit pomocí AI](../files-and-photos/#scan-an-item-from-a-photo-or-pdf-with-ai)
čte fotku nebo dokument, vybírá typ položky z typů vaší skupiny, včetně těch,
které jste přidali.

Když si položku rozepíšete na veřejné úvodní stránce, ještě než máte účet a
skupinu, nabízí výběr **Typ** šest výchozích typů.

## Typy položek v sestavách a zálohách {#item-types-in-reports-and-backups}

[Pojistná zpráva](../reports/) ukazuje typ každé položky pod názvem, který mu
dala vaše skupina.

Záloha obsahuje typy položek skupiny a obnova dá každé položce odpovídající
typ ze skupiny, do které se obnovuje, a typy, které skupina nemá, vytvoří (viz
[Zálohování a obnovení](../backup-and-restore/#item-types)).
