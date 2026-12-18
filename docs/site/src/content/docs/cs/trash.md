---
title: Koš
description: Obnovte smazané položky a soubory, nebo je trvale smažte.
sourceHash: "ce9d2087c85c6be88f928b8add0ad1de2f53b887"
---

Když smažete položku nebo soubor, Inventario je neodstraní hned, ale přesune
je do **Koše**. Tam zůstanou 30 dní, takže nechtěné kliknutí nebo změna názoru
nic nestojí. Potom se trvale smažou. Počet dní může změnit ten, kdo provozuje
váš server Inventario; stránka Koš vždy ukazuje aktuální hodnotu.

**Koš** otevřete z posledního řádku sekce **Skupina** na postranním panelu
(pokud je sekce sbalená, rozbalte ji kliknutím na **Skupina**).

## Co se dostane do Koše {#what-goes-to-the-trash}

- Položka, kterou smažete na její stránce nebo hromadně na stránce
  **Všechny položky**. Soubory připojené jen k této položce jdou s ní. Soubor,
  který je připojený i k jiné položce, umístění nebo oblasti, zůstane na svém
  místě.
- Soubor, který smažete na stránce **Soubory** nebo v jeho panelu s podrobnostmi.
- Položky v umístění nebo oblasti, které smažete volbou **Smazat vše**
  (viz [Umístění a oblasti](../locations-and-areas/#delete-a-location-or-area)).
  Samotné umístění nebo oblast se smaže hned a do Koše nejde, stejně jako
  soubory připojené přímo k nim.

Zálohy se to netýká: smazáním exportu ho trvale odstraníte (viz
[Zálohování a obnovení](../backup-and-restore/#manage-and-delete-exports)).

Hned po smazání položek nabídne zpráva v dolní části obrazovky tlačítko
**Zpět**, které je okamžitě obnoví. Pokud na obnovení některých z nich
nepřijde odpověď, upozornění uvede, kolik jich mohlo být obnoveno; zbytek
zkontrolujte v Koši.

## Co platí, dokud je něco v Koši {#while-something-is-in-the-trash}

Položka v Koši nepřekáží:

- Nezobrazuje se v seznamech položek, ve vyhledávání, v sestavách, na stránce
  Nadcházející ani na stránkách Záruky, Zapůjčeno, V servisu a Údržba.
  Nezapočítává se do součtů a počtů.
- Nedostáváte k ní připomínky záruky, zápůjčky, údržby ani připomínky položky
  a týdenní souhrn ji vynechá.

Nic z ní se neztratí. Její historie, zápůjčky, servisní záznamy, plány údržby,
štítky a přílohy se zachovají a po obnovení se vrátí.

Soubor v Koši se započítává do úložiště skupiny, dokud nebude trvale smazán.
**Nastavení skupiny → Data a úložiště** ukazuje, kolik z obsazeného místa
zabírá Koš, a nabízí odkaz na stránku Koš.

Soubor v Koši nelze připojit k položce, umístění ani oblasti a dialog
**Připojit existující soubor** ho nenabízí; nejdřív ho obnovte. Pokud někdo
přesune soubor do Koše ve chvíli, kdy ho připojujete, připojení skončí chybou.

## Stránka Koš {#the-trash-page}

Stránka má dvě karty:

- **Položky** obsahuje smazané položky. U každé je vidět, kolik souborů s ní
  šlo do Koše a kolik místa zabírají.
- **Soubory** obsahuje soubory, které jste smazali samostatně, s položkami,
  umístěními, oblastmi nebo koncepty, ke kterým byly připojené.

Každý řádek ukazuje, kdy a kdo záznam smazal a kdy bude trvale smazán.

![Stránka Koš se dvěma smazanými položkami, u každé s tlačítky Obnovit a Smazat hned](../../../assets/screenshots/trash.png)

Co můžete dělat, závisí na vaší [roli](../groups-and-sharing/#members-and-roles)
ve skupině:

| Role | Na stránce Koš |
| --- | --- |
| **Pozorovatel** | Vidí seznamy. |
| **Uživatel** | Navíc obnovuje položky a soubory. |
| **Správce**, **Vlastník** | Navíc trvale maže záznamy a vysypává Koš. |

Každé obnovení a každé trvalé smazání se zapisuje do auditního protokolu
serveru: kdo akci provedl a které položky a soubory obnovil nebo smazal.
Stejně se zapisuje i automatické smazání záznamů, jejichž doba v Koši
vypršela. Protokol mohou číst lidé, kteří server provozují; členové skupiny ho
nevidí.

## Obnovení {#restore}

Klikněte na **Obnovit** u řádku, nebo zaškrtněte několik řádků a klikněte na
**Obnovit** v liště, která se objeví.

Obnovená položka se vrátí jako tatáž položka: se stejnou adresou stránky, se
stejným [inventárním číslem](../items/#asset-ids-and-qr-labels) (vytištěné QR štítky
tedy dál fungují), se svou historií a se soubory, které s ní šly do Koše.

- Soubor, který jste smazali samostatně ještě před smazáním položky, zůstane
  v Koši. Obnovte ho na kartě **Soubory**.
- Soubor, který šel do Koše s položkou, na kartě **Soubory** uvedený není.
  Vrátí se, když obnovíte položku.
- Pokud byla oblast položky smazána, zatímco byla položka v Koši, položka se
  vrátí bez umístění a Inventario vás na to upozorní. Otevřete položku
  a zařaďte ji do jiné oblasti (viz [Umístění a oblasti](../locations-and-areas/)).
  Smazané umístění nebo oblast se nikdy znovu nevytvoří.

## Trvalé smazání {#delete-for-good}

Správci a vlastníci mohou záznamy smazat ještě před uplynutím lhůty:

- **Smazat hned** u řádku smaže danou položku nebo soubor.
- Když zaškrtnete několik řádků a v liště kliknete na **Smazat hned**, smažete
  je najednou.
- **Vysypat koš** v horní části stránky smaže vše, co v Koši je.

Každá z těchto akcí si nejdřív vyžádá potvrzení.

Trvalým smazáním položky se smaže i její historie a soubory, které s ní šly do
Koše. Soubor, který dál používá jiná položka, umístění nebo oblast, tam
zůstane. Soubor, který v Koši není, například ten, který jste obnovili
samostatně, zatímco byla položka v Koši, se s položkou nikdy nesmaže.

:::caution
Trvalé smazání nelze vrátit zpět. Pokud byste něco mohli později potřebovat,
nechte to v Koši. [Záloha](../backup-and-restore/) vynechává vše, co je
v Koši, takže pokud si chcete položku uchovat, nejdřív ji obnovte a pak
vytvořte zálohu. Historii položky žádná záloha neobsahuje.
:::

## Koš a zálohy {#trash-and-backups}

Zálohy Koš vynechávají: export obsahuje jen položky a soubory, které v Koši
nejsou. Při obnovení zálohy platí:

- **Úplné nahrazení** nejdřív Koš vysype.
- Obnovení se sloučením nechá položku nebo soubor, který je ve vašem Koši, kde
  je, a přeskočí ho. Obnovte ho místo toho na stránce Koš.

Možnosti obnovení popisuje stránka [Zálohování a obnovení](../backup-and-restore/).
