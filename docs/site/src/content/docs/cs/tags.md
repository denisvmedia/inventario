---
title: Štítky
description: Označujte, organizujte a filtrujte položky a soubory pomocí volných štítků.
sourceHash: "7b0e6d57c96e850e6a2e287634ce35510f7b404c"
---

**Štítky** jsou volné popisky, které připojujete k věcem, abyste je mohli seskupit podle libosti: „křehké“, „elektronika“, „na prodej“, „pojištěno“. Nezávisí na tom, kde je věc uložená, takže s nimi můžete inventář třídit napříč umístěními a oblastmi, což samotná umístění a oblasti nedovolí.

Inventario vede **štítky položek** a **štítky souborů** jako dvě zcela oddělené sady. Štítek, který dáváte položkám, se při označování souborů nenabízí a naopak. Obě sady se spravují vedle sebe na stejné stránce, ale nikdy se nemíchají.

![Stránka Štítky se seznamem štítků položek; každý řádek má barevnou tečku, název a počet použití](../../../assets/screenshots/tags-list.png)

## Štítky položek a štítky souborů {#item-tags-vs-file-tags}

Štítky jsou dvojího druhu a záměrně se drží odděleně:

- **Štítky položek** připojujete ke svým [položkám](../items/), například k notebooku, spotřebiči nebo nářadí.
- **Štítky souborů** připojujete ke svým [souborům](../files-and-photos/), například k účtenkám, návodům, fotkám nebo certifikátům.

Protože jsou obě sady nezávislé, můžete v nich použít stejný název: štítek souboru „faktura“ a štítek položky „faktura“ jsou dva různé štítky. V horní části stránky Štítky mezi nimi přepínáte přepínačem:

- **Štítky položek** – popisky pro položky.
- **Štítky souborů** – popisky pro soubory.

:::note
Společné zobrazení „Vše“ neexistuje; vždy vidíte právě jeden druh. Stránka si pamatuje, na kterém druhu jste byli naposledy, a znovu se otevře tam, kde jste skončili.
:::

## Otevření stránky Štítky {#open-the-tags-page}

1. V postranním panelu klikněte v sekci **Katalog** na **Štítky** (když je sekce
   sbalená, rozbalte ji kliknutím na **Katalog**).
2. Stránka se ve výchozím stavu otevře na **Štítky položek**. Přepínačem nahoře můžete kdykoli přejít na **Štítky souborů**.

Pokud vaše skupina nemá žádné štítky daného druhu, začněte tlačítkem **Vytvořit štítek**. Pozorovatelé mohou položky nebo soubory otevírat a procházet.

Jakmile štítky máte, tři souhrnné údaje ukazují, kolik máte štítků, kolik položek nebo souborů má alespoň jeden štítek a kolik nemá žádný. Štítek, který zde vytvoříte, se hned objeví a má počet nula, dokud ho nepoužijete.

## Přidání štítku k položce nebo souboru {#apply-a-tag-to-an-item-or-file}

Štítky nemusíte předem vytvářet na stránce Štítky. Většinou je prostě napíšete tam, kde je potřebujete, a jakmile se používají, začnou se zobrazovat.

**U položky:**

1. Při přidávání položky přejděte na krok **Doplňky**. Do pole štítků napište popisek a stiskněte **Enter** (nebo čárku); přidá se jako čip. Během psaní Inventario navrhuje odpovídající štítky položek, které jste už použili.
2. Uložte položku.

Když položku upravujete, pole **Štítky** v části **Poznámky a štítky** nabízí štítky položek vaší skupiny. Kliknutím štítek přidáte, dalším kliknutím ho odeberete. Nový štítek přidáte tak, že ho napíšete do pole **Nový štítek…** a stisknete **Enter** nebo kliknete na **Přidat**; potom položku uložte.

Chcete-li změnit jen štítky položky, klikněte na tužku vedle **Štítky** na její kartě **Podrobnosti**. Přímo tam se otevře stejný seznam štítků; kliknutím na **Uložit** změnu ponecháte, kliknutím na **Zrušit** ji zahodíte. Viz [Rychlé úpravy](../items/#quick-edits).

**U více položek najednou:** vyberte je na stránce **Všechny položky** a na
liště hromadných akcí zvolte **Upravit → Štítky…**. Vyberete štítky, které se
mají přidat, a štítky, které se mají odebrat; ostatní štítky položkám zůstanou.
Viz [Hromadný výběr a změna položek](../items/#select-and-change-items-in-bulk).

**U souboru:**

1. Upravte soubor: otevřete jeho panel s podrobnostmi a zvolte **Upravit metadata** (nebo nastavte štítky už při nahrávání, v kroku **Úpravy**). Najděte pole štítků.
2. Napište popisek a stiskněte **Enter** (nebo čárku); klávesa **Backspace** v prázdném poli odebere poslední čip. Návrhy se tu berou ze štítků souborů.
3. Uložte změny.

**U více souborů najednou:** vyberte je na stránce Soubory a na liště, která se
objeví, zvolte **Štítky…**. Stejně jako u položek vyberete štítky, které se mají
přidat, a štítky, které se mají odebrat, a ostatní štítky souborům zůstanou.
Viz [Soubory a fotky](../files-and-photos/#the-files-page).

Celý postup přidávání a úprav popisují stránky [Položky](../items/) a [Soubory a fotky](../files-and-photos/).

## Názvy štítků v libovolném jazyce {#tag-names-in-any-language}

Pište štítky v jazyce, který používáte: „Kitchen“, „Kuchyně“, „Кухня“ i „書類“ fungují a v jednom štítku můžete kombinovat i různá písma, například „USB кабель“. Inventario zobrazuje štítek pod názvem, který jste pro něj napsali poprvé, a to na kartách položek, stránkách položek, u souborů i na stránce Štítky.

Každý štítek má také **slug**, tedy identifikátor, který Inventario ukládá u položek nebo souborů s tímto štítkem. Slug vzniká z názvu: písmena se převedou na malá, každá posloupnost mezer, interpunkce nebo emoji se nahradí jednou pomlčkou a pomlčky na začátku a na konci se vypustí.

| Napíšete | Slug |
| --- | --- |
| Kuchyně | `kuchyně` |
| На продажу | `на-продажу` |
| USB кабель | `usb-кабель` |
| Front office! | `front-office` |

Dva názvy, ze kterých vznikne stejný slug, jsou jeden a týž štítek. Když u jedné položky napíšete „front office“ a u jiné „Front-Office“, obě položky budou mít stejný štítek, zobrazený pod názvem napsaným jako první. Chcete-li změnit, jak se štítek zobrazuje, [upravte jeho popisek](#edit-a-tag).

## Vytvoření štítku {#create-a-tag}

Štítek můžete vytvořit i přímo na stránce Štítky. Hodí se to, když mu chcete nastavit barvu nebo ho připravit dřív, než začnete označovat.

:::caution
Nový štítek se vytvoří pro ten druh, který je právě vybraný přepínačem, takže nejdřív přepněte na **Štítky položek** nebo **Štítky souborů**.
:::

### Rychlé přidání (v řádku) {#quick-add-inline}

1. Jakmile máte nějaký štítek, klikněte na **Nový štítek** pod seznamem.
2. Napište název štítku, případně vyberte barvu, a uložte stisknutím **Enter** nebo kliknutím na ikonu zaškrtnutí.
3. Řádek zůstane otevřený, takže můžete hned přidat další štítek. Zavřete ho klávesou **Escape** nebo tlačítkem pro zrušení.

Při rychlém přidání se identifikátor (**slug**) vygeneruje z názvu automaticky.

### Úplný dialog pro vytvoření {#full-create-dialog}

Pro větší kontrolu, včetně vlastního slugu, použijte dialog:

![Dialog Vytvořit štítek s poli Popisek, Slug a Barva a s živým náhledem](../../../assets/screenshots/tag-create.png)

1. Klikněte na **Vytvořit štítek**.
2. Vyplňte:
   - **Popisek** – zobrazovaný název, například „Kuchyně“. Nejvýše 64 znaků.
   - **Slug** – identifikátor malými písmeny s pomlčkami (například `kuchyně` nebo `на-продажу`). Vyplní se automaticky podle popisku; upravte ho, jen pokud chcete jiný identifikátor. Písmena a číslice libovolného písma, malými písmeny, slova oddělená jednou pomlčkou. Nejvýše 64 znaků.
   - **Barva** – vyberte jednu z dostupných barev (Jantarová, Modrá, Zelená, Tlumená, Oranžová, Červená). Živý **náhled** ukazuje, jak bude štítek vypadat.
3. Klikněte na **Vytvořit štítek**.

:::note
Pokud už pro daný druh existuje štítek se stejným slugem, Inventario vás upozorní a štítek se nevytvoří. Zvolte jiný název nebo slug.
:::

## Úprava štítku {#edit-a-tag}

1. Klikněte na tužku vedle štítku.
2. Změňte pole **Popisek**, **Slug** nebo **Barva**.
3. Klikněte na **Uložit změny**.

Přejmenování štítku se projeví všude, kde se používá: každá položka nebo soubor, který ho má, automaticky převezme nový název a barvu.

## Smazání štítku {#delete-a-tag}

1. Klikněte na ikonu koše vedle štítku.
2. Potvrďte:
   - Pokud se štítek nikde nepoužívá, zobrazí se jednoduchý dotaz **Smazat štítek?**. Klikněte na **Smazat**.
   - Pokud je štítek stále připojený k položkám nebo souborům, zobrazí se upozornění **Štítek se používá**, které uvádí, kolik položek a souborů na něj odkazuje. Volba **Vynutit smazání** nejdřív štítek z těchto položek a souborů odebere a potom ho smaže.

:::caution
Smazání štítku nelze vrátit. Vynucené smazání jen odebere štítek; samotné položky a soubory zůstanou nedotčené.
:::

## Hledání a řazení štítků {#find-and-sort-your-tags}

Když máte hodně štítků, pomůže vám seznam zúžit panel nástrojů nad ním:

- **Hledání** – začněte psát do pole **Filtrovat štítky…** a zobrazí se jen štítky, jejichž název odpovídá. Tlačítkem **X** pole vymažete a uvidíte znovu všechno. (Hledá se jen v druhu, který právě prohlížíte.)
- **Řazení** – pořadí seznamu změníte rozbalovací nabídkou **Řadit**:
  - **A → Z** / **Z → A** – abecedně podle názvu.
  - **Nejpoužívanější** – nejdřív štítky na největším počtu položek nebo souborů.
  - **Nejnovější** – nejdřív naposledy vytvořené.

Každý řádek ukazuje barvu štítku, celý popisek a počet. Kliknutím na popisek nebo počet otevřete všechny odpovídající položky nebo soubory. Počty položek zahrnují neaktivní položky a položky ke kontrole. Žádný z počtů nezahrnuje záznamy v Koši. Při více než 100 štítcích použijte čísla stránek pod seznamem. Pokud hledání nic nenajde, zvolte **Vymazat hledání**.

## Filtrování podle štítku {#filter-by-tag}

Nejužitečnější jsou štítky jako filtr.

Kliknutím na název štítku na této stránce otevřete seznam vyfiltrovaný podle tohoto štítku: štítek položky otevře stránku [Všechny položky](../items/) se všemi položkami s tímto štítkem, včetně neaktivních, a štítek souboru otevře stránku [Soubory](../files-and-photos/) se soubory, které ho mají.

### Soubory {#files}

Na stránce [Soubory](../files-and-photos/) je na panelu nástrojů řada filtrů podle štítků (například **Faktura**, **Záruka**, **Návod**, **Fotka**, **Certifikát** a **Záloha**). Kliknutím na filtr zobrazíte jen soubory s tímto štítkem; kliknutím na více filtrů je zkombinujete. Pro jakýkoli jiný štítek souboru klikněte na **Další štítky**, najděte štítek podle názvu a klikněte na něj; potom se zobrazí jako samostatný filtr. **Vymazat vše** filtry podle štítků zruší. Nabízejí se tu jen štítky souborů.

### Položky {#items}

V seznamu [Položky](../items/) ukazuje každá položka své štítky jako barevné čipy. Kliknutím na čip přidáte tento štítek k aktuálním filtrům seznamu; hledání i ostatní filtry zůstanou. Na stránce položky otevře kliknutí na štítek seznam všech položek s tímto štítkem. Tlačítko **Štítky** na panelu nástrojů filtruje podle jednoho nebo více štítků, vylučuje štítky nebo zobrazí položky bez štítků, s počtem u každého štítku; viz [Filtrování podle štítku](../items/#filtering-by-tag). Nabízejí se tam jen štítky položek.

## Související stránky {#related}

- [Položky](../items/) – štítky přidáte v kroku **Doplňky**.
- [Soubory a fotky](../files-and-photos/) – označování souborů a filtrování podle štítků.
- [Umístění a oblasti](../locations-and-areas/) – organizace podle toho, kde věci jsou.
- [Začínáme](../getting-started/) – celkový přehled.
