---
title: Umístění a oblasti
description: Popište, kde vaše položky fyzicky jsou, zařazujte je do oblastí nebo zařazení rušte a bezpečně mažte místa, ve kterých jsou.
sourceHash: "86c70f22f89ee119ed9d7e2e11447906feeef6b7"
---

Umístění a oblasti propojují váš inventář se skutečným světem. **Umístění** je fyzické místo, kde věci uchováváte: dům, byt, garáž, sklad nebo vozidlo. **Oblast** je část umístění: kuchyň, garáž, pracovna nebo konkrétní police. Položky jsou uložené v oblastech, takže hierarchie je vždy **umístění → oblast → položka**.

Tato stránka popisuje, jak umístění a oblasti vytvářet a upravovat, jak do nich zařazovat položky, co znamená stav „Bez umístění“ a co se stane, když smažete umístění nebo oblast, ve které ještě něco je.

![Seznam Umístění, kde je každé umístění zobrazeno jako karta s ikonou, názvem, popisem a počtem oblastí a položek](../../../assets/screenshots/locations-list.png)

## Jak hierarchie funguje {#how-the-hierarchy-works}

- **Umístění** může obsahovat libovolný počet **oblastí**.
- **Oblast** patří právě k jednomu umístění a právě v ní jsou položky uložené: položka se zařazuje do oblasti, nikdy přímo do umístění.
- Umístění položky se odvozuje od její oblasti: vyberete oblast a Inventario ví, ve kterém umístění se nachází.

Když v postranním panelu otevřete **Umístění**, uvidíte všechna umístění v aktuální skupině. Každé umístění je karta s ikonou, názvem, jednořádkovým popisem (nebo adresou) a údaji o tom, kolik **oblastí** a **položek** obsahuje. Kliknutím na kartu umístění otevřete; jeho oblasti jsou zobrazené jako dlaždice a pod nimi je panel Soubory. Kliknutím na dlaždici otevřete oblast; ta ukazuje své položky se stejným hledáním, filtry, řazením a třemi rozloženími jako stránka **Všechny položky**.

Chcete-li vidět všechny položky umístění najednou, napříč jeho oblastmi, vyberte umístění ve filtru **Umístění** na stránce **Všechny položky** nebo použijte **Zobrazit položky** vedle umístění ve [vyhledávání](../getting-started/#find-anything). Viz [Stránka Všechny položky](../items/#the-all-items-page-search-filter-sort).

:::note
Počty položek na kartách a dlaždicích nezahrnují neaktivní položky (koncepty a položky v koncovém stavu). Ve velkých skupinách se počítají ze vzorku, takže velmi plné umístění může místo přesného čísla ukazovat například **12+** nebo pomlčku (**—**). Přesný počet uvidíte, když otevřete samotnou oblast.
:::

Umístění a oblasti mohou přidávat, upravovat a mazat jen vlastníci a správci. Členové s rolí **Uživatel** nebo **Pozorovatel** vidí stejné stránky bez těchto tlačítek; **Uživatel** může k umístění nebo oblasti i tak připojovat soubory (viz [Členové a role](../groups-and-sharing/#members-and-roles)).

## Vytvoření umístění {#create-a-location}

1. V postranním panelu přejděte na **Umístění**.
2. Klikněte na **Přidat umístění**.
3. V dialogu **Přidat umístění** vyplňte:
   - **Ikona** (nepovinné) – vyberte emoji, aby se umístění dalo snadno poznat.
   - **Název** (povinné) – například „Hlavní dům“, „Garáž“ nebo „Chata“.
   - **Popis** (nepovinné) – krátká poznámka, která se zobrazí jako šedý podtitul pod názvem.
   - **Adresa** (nepovinné) – ulice a číslo, místnost nebo libovolná textová poznámka.
4. Uložte kliknutím na **Přidat umístění**.

Nové umístění se hned objeví v seznamu. Umístění, které ještě nemá žádné oblasti, po otevření ukáže výzvu **Zatím žádné oblasti**.

![Stránka podrobností umístění s oblastmi zobrazenými jako dlaždice a panelem Soubory pod nimi](../../../assets/screenshots/location-detail.png)

## Vytvoření oblasti {#create-an-area}

Oblast můžete přidat z několika míst:

- Na stránce **Umístění** otevřete nabídku **⋯** u umístění a zvolte **Přidat oblast**.
- Uvnitř umístění klikněte na **Přidat oblast** v záhlaví sekce **Oblasti**.

Potom:

1. V dialogu **Přidat oblast** vyplňte:
   - **Ikona** (nepovinné).
   - **Název** (povinné) – například „Kuchyně“, „Obývací pokoj“ nebo „Dílna“.
   - **Nadřazené umístění** – umístění, ke kterému oblast patří. Tento výběr se zobrazí, jen když máte **více než jedno** umístění; s jediným umístěním se oblast zařadí do něj automaticky. Pokud jste začali z konkrétního umístění, je předvybrané.
2. Uložte kliknutím na **Přidat oblast**.

Oblast se zobrazí jako dlaždice na stránce svého umístění. Kliknutím na dlaždici oblast otevřete a můžete začít přidávat položky.

Volbou **Přidat položku** nad polem hledání zařadíte novou položku rovnou do
této oblasti. Mezi zobrazeními **Karty s fotografiemi**, **Kompaktní karty** a
**Seznam** přepínáte stejně jako na stránce
[Všechny položky](../items/#the-all-items-page-search-filter-sort).
Oblast zůstane pevně nastavená, i když vymažete filtry, kliknete na štítek nebo
vyberete všechny odpovídající položky pro hromadnou úpravu. Počty položek a
**Dnes v záruce** se řídí filtry; do „Dnes v záruce“ se počítají i záruky,
které skončí do 60 dnů. Odhadovaná hodnota se týká celé oblasti a čte se stejně
jako součet skupiny na stránce [Sestavy a analýzy](../reports/#explore-the-group-overview):
**—**, dokud žádná položka v oblasti nemá známou hodnotu, řádek, který uvádí,
které položky sčítá, a poznámka, která jmenuje položky oblasti ke kontrole a
nepoužívané položky. Odkazy v poznámce otevřou Schránku s položkami ke kontrole
a položky oblasti, které se už nepoužívají.

Výběrem karty nebo řádku otevřete **Rychlý náhled**, volbou **Detail** stránku
položky. Tlačítkem Zpět v prohlížeči se vrátíte do této oblasti se zachovaným
hledáním i stránkou.

![Oblast s kompaktními kartami, počty položek, hledáním, filtry a volbou rozložení](../../../assets/screenshots/area-detail.png)

Chcete-li uložit půdorys nebo fotku místnosti, otevřete panel **Soubory** a
klikněte na **Přidat soubory**. Zvolte **Nahrát ze zařízení** pro nový soubor
nebo [**Vybrat ze souborů**](../files-and-photos/#attach-a-file-you-already-have)
pro připojení existujícího. Jakmile má panel nějakou přílohu, zobrazují se obě
možnosti přímo v něm.

## Vytvoření místa z položky {#create-a-place-from-an-item}

Vlastníci a správci nemusí položku opouštět, aby přidali místo, kam patří. Výběry **Umístění** a **Oblast** ve formuláři úprav položky, v dialogu **Všechna pole** a v rychlé úpravě umístění na kartě **Podrobnosti** končí volbami **Nové umístění** a **Nová oblast**:

1. Ve výběru **Umístění** zvolte **Nové umístění**, nebo ve výběru **Oblast** zvolte **Nová oblast**. Nad položkou se otevře dialog **Přidat umístění** nebo **Přidat oblast** popsaný výše.
2. Vyplňte ho a klikněte na **Přidat umístění** nebo **Přidat oblast**. Nové umístění nebo oblast se ve výběru rovnou vybere. Nová oblast se zařadí pod umístění vybrané ve výběru, pokud v dialogu nezvolíte jiné **Nadřazené umístění**.
3. Položku uložte jako obvykle.

Chcete-li položku zařadit do nové oblasti v novém umístění, přidejte nejdřív umístění. To se vybere a volba **Nová oblast** potom přidá oblast pod něj.

Všechno ostatní, co jste u položky vyplnili, zůstane beze změny. Pokud umístění nebo oblast nelze vytvořit, dialog zůstane otevřený se zadanými údaji a ukáže důvod. Tlačítko **Zrušit** vás vrátí k položce, aniž by se cokoli přidalo.

Uživatelé a pozorovatelé tyto volby nevidí, protože umístění a oblasti mohou vytvářet jen vlastníci a správci (viz [Členové a role](../groups-and-sharing/#members-and-roles)).

## Tisk štítků oblasti {#print-area-labels}

Otevřete oblast, klikněte na **Vytisknout štítky** a zvolte:

- **Štítek pro tuto oblast** – jeden štítek s názvem oblasti, jejím umístěním a
  QR kódem. Po naskenování se otevře stránka oblasti se seznamem všeho, co je
  v ní uloženo.
- **Štítky pro oblast a její položky** – štítek oblasti a za ním štítek pro
  každou aktivní položku v oblasti, seřazené podle inventárního čísla.

Štítek oblasti nalepte na krabici nebo polici a štítky položek na položky.
Rozvržení a tipy k tisku najdete v části
[Inventární čísla a QR štítky](../items/#asset-ids-and-qr-labels).

## Úprava umístění nebo oblasti {#edit-a-location-or-area}

**Úprava umístění:** otevřete ho a klikněte na **Upravit**, změňte ikonu, název, popis nebo adresu a klikněte na **Uložit změny**.

**Úprava oblasti:** otevřete oblast a klikněte na **Upravit**, nebo v nabídce **⋯** na dlaždici oblasti zvolte **Upravit**. Můžete změnit ikonu a název a ve výběru **Nadřazené umístění** přesunout oblast (i se vším, co obsahuje) do jiného umístění. Nakonec klikněte na **Uložit změny**.

## Zařazení položky do oblasti {#assign-an-item-to-an-area}

Když vytváříte položku ze stránky **Všechny položky**, můžete ji uložit a zařadit později (celý postup přidání popisuje stránka [Položky](../items/)). Do oblasti položku zařadíte ve formuláři **Upravit** nebo pomocí tužky vedle **Umístění** na její kartě **Podrobnosti**:

1. Otevřete položku a klikněte na **Upravit**, nebo klikněte na tužku vedle **Umístění**.
2. Použijte dvojici výběrů **Umístění** a **Oblast**:
   - Nejdřív vyberte **Umístění**.
   - Výběr **Oblast** je do té doby neaktivní (ukazuje **Nejprve vyberte umístění**); jakmile umístění vyberete, nabídne jen oblasti tohoto umístění. Jednu vyberte.
3. Uložte položku. Teď se zobrazuje na stránce dané oblasti a započítává se do údajů umístění.

:::tip
Když vyberete jiné **Umístění**, výběr v poli **Oblast** se vymaže, abyste mohli zvolit novou oblast. Oblast nemůže patřit do více umístění.
:::

## Stav „Bez umístění“ a zrušení zařazení {#the-no-location-state-and-un-assigning}

Položka, která není zařazená do žádné oblasti, se zobrazuje jako **Bez umístění**. Je to zcela platný stav: položky umístění mít nemusí a můžete je bez umístění nechat, jak dlouho chcete.

- **Nalezení položek bez umístění:** v seznamu položek můžete použít filtr **Bez umístění** a najít vše, co ještě potřebuje své místo.
- **Výzva k zařazení:** hned po vytvoření položky (a kdykoli nemá oblast, ale vaše skupina má alespoň jedno umístění) ukazuje stránka podrobností položky panel **Umístit tuto položku do umístění?**. Kliknutím na **Umístit do umístění** vyberete umístění a oblast přímo na kartě **Podrobnosti**, případně panel zavřete tlačítkem **×**. Panel se znovu objeví, až položku příště otevřete a ta stále nebude mít oblast.
- **Zrušení zařazení položky:** otevřete položku, klikněte na **Upravit** a pomocí **Vymazat umístění** odeberte její oblast. Položka zůstane v inventáři, ale vrátí se do stavu **Bez umístění**.

Také smazání umístění nebo oblasti (viz níže) může hromadně zanechat položky bez umístění.

## Smazání umístění nebo oblasti {#delete-a-location-or-area}

Průběh mazání závisí na tom, zda umístění nebo oblast obsahuje položky. Neaktivní položky se počítají, položky v [Koši](../trash/) ne.

- **Bez položek** – zobrazí se jednoduché potvrzení. Mazání dokončíte kliknutím na **Smazat**. Smazáním umístění se smažou i jeho oblasti a potvrzení uvede, kolik jich je.
- **S položkami** – Inventario zobrazí zvláštní dialog, ve kterém musíte zvolit, co se s nimi stane. Chrání vás tak před nechtěným smazáním zaplněného umístění. Dialog počítá i neaktivní položky a uvádí, kolik z položek je neaktivních, takže jeho číslo může být vyšší než počty na kartách a dlaždicích.

Jak mazání zahájit:

- **Umístění:** na stránce Umístění otevřete jeho nabídku **⋯** a zvolte **Smazat**, nebo umístění otevřete a klikněte na **Smazat**.
- **Oblast:** v nabídce **⋯** na dlaždici oblasti zvolte **Smazat**, nebo oblast otevřete a klikněte na **Smazat**.

### Volba mezi smazáním všeho a odpojením položek {#the-cascade-vs-unlink-choice}

Pokud umístění nebo oblast stále obsahuje položky, dialog **Smazat** nabídne dvě možnosti. Ve výchozím stavu je vybraná ta bezpečná:

- **Ponechat položky, smazat jen oblast** / **Ponechat položky, smazat jen umístění** (výchozí) – položky zůstanou v inventáři, ale budou **bez umístění**. Odstraní se jen umístění nebo oblast. U umístění se odstraní i jeho oblasti, ale položky v nich zůstanou zachované, jen přijdou o přiřazení k oblasti.
- **Smazat vše** – přesune položky uvnitř i s připojenými soubory do [Koše](../trash/) a smaže umístění nebo oblast. Soubor, který je připojený i k něčemu, co si ponecháváte, tam zůstane.

Zvolte možnost a klikněte na **Smazat**. Pokud si to rozmyslíte, klikněte na **Zrušit**, stiskněte Escape nebo klikněte mimo dialog.

![Dialog pro smazání neprázdného umístění s volbou „Ponechat položky“ a „Smazat vše“](../../../assets/screenshots/location-delete-choice.png)

:::caution
Samotné umístění nebo oblast a soubory připojené přímo k nim se smažou trvale. Položky lze z [Koše](../trash/) obnovit po dobu 30 dnů, ale vrátí se bez umístění, protože jejich oblast už neexistuje. Pokud si nejste jistí, ponechte výchozí volbu a položky později zařaďte znovu.
:::

:::tip
Položky bez umístění najdete v seznamu položek pod filtrem **Bez umístění**, takže když se rozhodnete položky ponechat, nic se doopravdy neztratí. Kdykoli je můžete zařadit do nové oblasti.
:::

## Související návody {#related-guides}

- [Položky](../items/) – přidávání, úpravy a hledání věcí, které uchováváte.
- [Soubory a fotky](../files-and-photos/) – i umístění a oblasti mají vlastní panely Soubory.
- [Sestavy a analýzy](../reports/) – pojistná zpráva pro jedno umístění.
- [Štítky](../tags/) – volné popisky, které fungují napříč položkami bez ohledu na to, kde jsou uložené.
- [Zálohování a obnovení](../backup-and-restore/) – záloha celé skupiny nebo jen vybraných umístění, oblastí či položek.
