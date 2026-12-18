---
title: Koš
description: Obnovte smazané položky a soubory, nebo je smažte natrvalo.
sourceHash: "da9a5983fb24f54d09a80f295da74cc47f205d39"
---

Když smažete položku nebo soubor, Inventario je neodstraní hned, ale přesune
je do **Koše**. Tam zůstanou 30 dní, takže nechtěné kliknutí nebo změna názoru
nic nestojí. Potom se smažou natrvalo. Počet dní může změnit ten, kdo provozuje
váš server Inventaria; stránka Koš vždy ukazuje aktuální hodnotu.

**Koš** otevřete z posledního řádku sekce **Skupina** na postranním panelu
(pokud je sekce sbalená, rozbalte ji kliknutím na **Skupina**).

## Co se dostane do koše {#what-goes-to-the-trash}

- Položka, kterou smažete na její stránce nebo hromadně na stránce
  **Všechny položky**. Soubory připojené jen k této položce jdou s ní. Soubor,
  který je připojený i k jiné položce, umístění nebo oblasti, zůstane na svém
  místě.
- Soubor, který smažete na stránce **Soubory** nebo v jeho panelu s podrobnostmi.
- Položky v umístění nebo oblasti, které smažete volbou **Smazat vše**
  (viz [Umístění a oblasti](../locations-and-areas/#delete-a-location-or-area)).
  Samotné umístění nebo oblast se smaže hned a do koše nejde, stejně jako
  soubory připojené přímo k nim.

Zálohy se to netýká: smazáním exportu ho odstraníte natrvalo (viz
[Zálohování a obnovení](../backup-and-restore/#manage-and-delete-exports)).

Hned po smazání položek nabídne zpráva v dolní části obrazovky tlačítko
**Zpět**, které je okamžitě obnoví. Pokud na obnovení některých z nich
nepřijde odpověď, upozornění uvede, kolik jich mohlo být obnoveno; zbytek
zkontrolujte v koši.

## Co platí, dokud je něco v koši {#while-something-is-in-the-trash}

Položka v koši nepřekáží:

- Nezobrazuje se v seznamech položek, ve vyhledávání, v sestavách, na stránce
  Nadcházející ani na stránkách záruk, zapůjčených věcí, věcí v servisu
  a údržby. Nezapočítává se do součtů a počtů.
- Nedostáváte k ní připomínky záruky, zápůjčky, údržby ani připomínky položky
  a nefiguruje v týdenním souhrnu.

Nic z ní se neztratí. Její historie, zápůjčky, servisní záznamy, plány údržby,
štítky a přílohy se zachovají a po obnovení se vrátí.

Soubor v koši se započítává do úložiště skupiny, dokud nebude smazán natrvalo.
**Nastavení skupiny → Data a úložiště** ukazuje, kolik z obsazeného místa
zabírá koš, a nabízí odkaz na stránku Koš.

Soubor v koši nelze připojit k položce, umístění ani oblasti a dialog
**Připojit existující soubor** ho nenabízí; nejdřív ho obnovte. Pokud někdo
přesune soubor do koše ve chvíli, kdy ho připojujete, připojení skončí chybou.

## Stránka Koš {#the-trash-page}

Stránka má dvě karty:

- **Položky** obsahuje smazané položky. U každé je vidět, kolik souborů s ní
  šlo do koše a kolik místa zabírají.
- **Soubory** obsahuje soubory, které jste smazali samostatně, s položkami,
  umístěními, oblastmi nebo koncepty, ke kterým byly připojené.

Každý řádek ukazuje, kdy a kdo záznam smazal a kdy bude smazán natrvalo.

![Stránka Koš se dvěma smazanými položkami, u každé s tlačítky Obnovit a Smazat hned](../../../assets/screenshots/trash.png)

Co můžete dělat, závisí na vaší [roli](../groups-and-sharing/#members-and-roles)
ve skupině:

| Role | Na stránce Koš |
| --- | --- |
| **Pozorovatel** | Vidí seznamy. |
| **Uživatel** | Navíc obnovuje položky a soubory. |
| **Správce**, **Vlastník** | Navíc maže záznamy natrvalo a vysypává koš. |

Každé obnovení a každé trvalé smazání se zapisuje do auditního záznamu
serveru: kdo akci provedl a které položky a soubory obnovil nebo smazal.
Stejně se zapisuje i automatické smazání záznamů, jejichž doba v koši
vypršela. Záznam mohou číst lidé, kteří server provozují; členové skupiny ho
nevidí.

## Obnovení {#restore}

Klikněte na **Obnovit** u řádku, nebo zaškrtněte několik řádků a klikněte na
**Obnovit** v liště, která se objeví.

Obnovená položka se vrátí jako tatáž položka: se stejnou adresou stránky, se
stejným [inventárním číslem](../items/#asset-ids-and-qr-labels) (vytištěné QR štítky
tedy dál fungují), se svou historií a se soubory, které s ní šly do koše.

- Soubor, který jste smazali samostatně ještě před smazáním položky, zůstane
  v koši. Obnovte ho na kartě **Soubory**.
- Soubor, který šel do koše s položkou, na kartě **Soubory** uvedený není.
  Vrátí se, když obnovíte položku.
- Pokud byla oblast položky smazána, zatímco byla položka v koši, položka se
  vrátí bez umístění a Inventario vás na to upozorní. Otevřete položku
  a zařaďte ji do jiné oblasti (viz [Umístění a oblasti](../locations-and-areas/)).
  Smazané umístění nebo oblast se nikdy znovu nevytvoří.

## Trvalé smazání {#delete-for-good}

Správci a vlastníci mohou záznamy smazat ještě před uplynutím lhůty:

- **Smazat hned** u řádku smaže danou položku nebo soubor.
- Zaškrtněte několik řádků a klikněte na **Smazat hned** v liště, a smažete
  je najednou.
- **Vysypat koš** v horní části stránky smaže vše, co v koši je.

Každá z těchto akcí si nejdřív vyžádá potvrzení.

Trvalým smazáním položky se smaže i její historie a soubory, které s ní šly do
koše. Soubor, který dál používá jiná položka, umístění nebo oblast, tam
zůstane. Soubor, který v koši není, například ten, který jste obnovili
samostatně, zatímco byla položka v koši, se s položkou nikdy nesmaže.

:::caution
Trvalé smazání nelze vrátit zpět. Pokud byste něco mohli později potřebovat,
nechte to v koši, nebo si nejdřív vytvořte [zálohu](../backup-and-restore/).
:::

## Koš a zálohy {#trash-and-backups}

Zálohy koš vynechávají: export obsahuje jen položky a soubory, které v koši
nejsou. Při obnovení zálohy platí:

- **Úplné nahrazení** nejdřív koš vysype.
- Obnovení se sloučením nechá položku nebo soubor, který je ve vašem koši, na
  místě a přeskočí ho. Obnovte ho místo toho ze stránky Koš.

Možnosti obnovení popisuje stránka [Zálohování a obnovení](../backup-and-restore/).
