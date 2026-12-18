---
title: Vlastní pole
description: Přidejte k položkám vlastní pole skupiny, například registrační značku, bajonet objektivu nebo číslo smlouvy, a vyplňte je u každé položky.
sourceHash: "df6f58eaeff07612f31401f22c56f070faf8c8b8"
---

Položky mají pevnou sadu polí: název, značku, datum nákupu, sériové číslo a
další. **Vlastní pole** k nim přidávají ta, která vaše skupina potřebuje,
například registrační značku auta, bajonet objektivu fotoaparátu nebo číslo
záruční smlouvy. U každé položky se vyplňují jen ta vlastní pole, která se jí
týkají.

Vlastní pole patří skupině, stejně jako [typy položek](../item-types/) a
[štítky](../tags/). Všichni členové skupiny vidí stejná pole a členové, kteří
smějí upravovat položky, mohou pole přidávat, přejmenovávat a mazat (viz
[Skupiny a sdílení](../groups-and-sharing/)). Pole zůstane ve skupině, i když
člen, který ho přidal, skupinu opustí nebo smaže svůj účet.

Správce skupiny může přidat [sadu Sbírka](../groups-and-sharing/#add-the-collection-set),
která vytvoří pole, jež sběratelé sledují, například **Condition**,
**Provenance** a **Appraised value**, a nabídne je u typů položek této sady.
Jsou to běžná pole, která můžete přejmenovat nebo smazat. Když skupina už má
pole nebo typ se stejným názvem, sada nabídne toto pole u svých typů, případně
svá pole u tohoto typu. Když sadu odeberete, tyto vazby zůstanou; změníte je
postupem z části [Nabídnutí pole u typů položek](#offer-a-field-on-item-types).

## Otevření stránky Vlastní pole {#open-the-custom-fields-page}

V postranním panelu klikněte v sekci **Katalog** na **Vlastní pole** (když je
sekce sbalená, rozbalte ji kliknutím na **Katalog**), nebo vyhledejte
„Vlastní pole“ v okně hledání v horní části každé stránky.

Když vaše skupina nemá žádná pole, zvolte **Vytvořit pole** nebo **Zpět na
položky**. Pozorovatelé si mohou přečíst příklady a vrátit se k položkám
skupiny.

![Úvodní obrazovka vlastních polí s příklady a odkazem zpět na položky](../../../assets/screenshots/custom-fields-first.png)

Stránka uvádí pole skupiny podle názvu. Každý řádek ukazuje název pole, jeho
typ a počet položek, které v něm mají hodnotu. Položky v [Koši](../trash/) se
počítají zvlášť jako „N v koši“. Pole typu **Výběr** navíc ukazuje, kolik má
možností.

Když do pole hledání napíšete text, zůstanou jen pole, jejichž název ho
obsahuje. Na velikosti písmen nezáleží. Pokud nic neodpovídá, zvolte
**Vymazat hledání**.

![Stránka Vlastní pole se šesti poli, jejich typy a počty položek](../../../assets/screenshots/custom-fields.png)

## Přidání pole {#add-a-field}

1. Pro první pole klikněte na **Vytvořit pole**, pro další na **Nové pole**.
2. Do pole **Název** zadejte název, nejvýše 60 znaků. Každý název lze ve
   skupině použít jen jednou: „spz“ a „SPZ“ se považují za stejný název.
3. V poli **Typ** vyberte typ. Typ později změnit nelze.
4. U pole typu **Výběr** přidejte jeho možnosti: pro každou klikněte na
   **Přidat možnost** a napište její popisek. Pole typu výběr potřebuje
   alespoň jednu možnost a může jich mít nejvýše 100. Každý popisek může mít
   nejvýše 100 znaků a v rámci pole se smí použít jen jednou.
5. Klikněte na **Vytvořit pole**.

Hodnotu zadáte tak, že kliknete na **Zpět na položky**, otevřete položku a
kliknete na **Upravit**. V části **Vlastní pole** zvolte **Přidat pole** a
vyberte pole, které jste vytvořili.

Skupina může mít nejvýše 200 vlastních polí. Když jich má tolik, smažte
některé pole, než přidáte další.

Typy a hodnoty, které přijímají:

| Typ | Hodnota |
| --- | --- |
| **Text** | Nejvýše 200 znaků. |
| **Dlouhý text** | Nejvýše 10 000 znaků na více řádcích. |
| **Číslo** | Nejvýše 15 číslic před desetinnou čárkou a 10 za ní. |
| **Částka** | Částka s měnou, nejvýše 13 číslic před desetinnou čárkou a 2 za ní. |
| **Datum** | Kalendářní datum. |
| **Ano/ne** | Ano, nebo ne. |
| **Výběr** | Jedna z možností pole. |
| **Webová adresa** | Odkaz začínající `http://` nebo `https://`, nejvýše 2048 znaků. |
| **Odkaz na položku** | Jiná položka skupiny. |

## Nabídnutí pole u typů položek {#offer-a-field-on-item-types}

Pole lze nabízet u položek některých [typů položek](../item-types/):
registrační značku u vozidel, výrobní číslo rámu u jízdních kol. V dialogu
pole zaškrtněte typy v části **Typy položek**. U každého zaškrtnutého typu
můžete vyplnit pole **Výchozí hodnota (nepovinné)**, tedy hodnotu, kterou
formulář položky u tohoto typu předvyplní.

Když ve formuláři položky vyberete jeden z těchto typů, formulář pole zobrazí,
a pokud v něm položka ještě nemá hodnotu, vyplní do něj výchozí hodnotu:

- Hodnota, kterou položka už má, zůstane; výchozí hodnota ji nikdy nenahradí.
- Když vyberete jiný typ, pole předchozího typu i s hodnotami zůstanou a
  přidají se pole nového typu.
- Samotné otevření formuláře položky nic nemění; změnu způsobí jen výběr typu.

Po uložení položky je výchozí hodnota stejná hodnota jako každá jiná. Pole
typu **Odkaz na položku** výchozí hodnotu nemá. Výchozí hodnotou pole typu
**Výběr** je jedna z jeho možností, takže možnosti nejdřív uložte a teprve
potom jednu vyberte jako výchozí.

## Přejmenování pole nebo změna jeho možností {#rename-a-field-or-change-its-options}

Klikněte na tužku vedle pole. Při přejmenování pole nebo možnosti si položky
ponechají své hodnoty, takže hned ukazují nový název. Filtry, uložené pohledy,
sloupce seznamu a výchozí hodnoty typů položek odkazují na pole podle jeho
identity, ne podle názvu, takže i ony dál fungují.

U pole typu výběr můžete možnosti přejmenovávat, přidávat i odebírat. U
možnosti, kterou mají položky, je uvedeno, kolik jich je (včetně položek v Koši).
Odebraná možnost se z těchto položek při uložení vymaže; dialog vám ukáže,
o kolik položek jde, ještě než kliknete na **Uložit změny**.

![Dialog Upravit vlastní pole pro pole typu výběr s jeho možnostmi, počtem položek u používané možnosti a typy položek, u kterých je nabízeno](../../../assets/screenshots/custom-field-dialog.png)

## Smazání pole {#delete-a-field}

Klikněte na ikonu koše vedle pole.

- Když žádná položka ani žádný [koncept](../items/#save-as-draft) nemá v poli
  hodnotu, potvrďte a pole se odstraní. Pole, které koncept zobrazuje prázdné,
  se nepočítá a koncept zůstane, jak je: člen, který ho upravuje, může
  pokračovat.
- Když položky nebo koncepty hodnotu mají, dialog uvede, kolik položek (včetně
  těch v Koši) a kolik konceptů to je. Zaškrtněte **Smazat i hodnoty** a klikněte na
  **Smazat pole**: pole se smaže spolu se všemi svými hodnotami a koncepty o
  své hodnoty přijdou. Tuto akci nelze vrátit.

Pokud jiný člen vyplní u položky nebo konceptu hodnotu tohoto pole, zatímco je
dialog otevřený, dialog ukáže nový počet a požádá vás o nové potvrzení.

## Vyplnění vlastních polí u položky {#fill-in-custom-fields-on-an-item}

Otevřete položku a klikněte na **Upravit**. Když má skupina vlastní pole, má
formulář za částí **Poznámky a štítky** část **Vlastní pole**:

- Pole, ve kterých má položka hodnotu, jsou uvedena i s hodnotami.
- **Přidat pole** nabízí ostatní pole skupiny. Výběrem pole ho k položce
  přidáte.
- Tlačítko **×** vedle pole jeho hodnotu při uložení vymaže.

Formulář po krocích, který otevírají **Přidat položku** a **Všechna pole**, má
stejnou část v kroku **Doplňky**. [Koncept nové položky](../items/#drafts-of-a-new-item)
si zadané hodnoty ponechá a dostane je i položka, která z konceptu vznikne.

Pole, které u položky není, nemá žádnou hodnotu, a to není totéž co prázdná
hodnota: číselné pole může obsahovat 0 a pole ano/ne může obsahovat „Ne“.
Když z textového pole smažete text, odstraníte tím jeho hodnotu.

Každá hodnota se při uložení kontroluje a u hodnoty, kterou pole nepřijímá, se
pod polem zobrazí chyba.

### Odkaz na jinou položku {#link-to-another-item}

Pole typu **Odkaz na položku** odkazuje na jinou položku téže skupiny. Vyberte
ji ze seznamu nebo položky skupiny vyhledejte psaním. Položka nemůže odkazovat
sama na sebe a nový odkaz musí vést na položku, která není v Koši.

Když se odkazovaná položka později přesune do Koše, odkaz zůstane a stránka
položky ho označí „v koši“. Když se odkazovaná položka trvale smaže, hodnota se
odstraní.

## Vlastní pole na stránce položky {#see-custom-fields-on-the-item-page}

Karta **Podrobnosti** položky uvádí vlastní pole, ve kterých má položka
hodnotu, v pořadí skupiny, a to za ostatními poli položky a před poli
**Datum přidání** a **Naposledy upraveno**. Odkaz na jinou položku otevře
stránku této položky; odkazovaná položka v Koši se zobrazí svým názvem
s označením „v koši“.

## Hledání položek podle vlastních polí {#find-items-by-their-custom-fields}

Na stránce **Všechny položky** (viz [Položky](../items/#the-all-items-page-search-filter-sort)):

- **Pole hledání** najde položky podle textu v polích typu text, dlouhý text a
  webová adresa a podle možnosti v poli typu výběr. Řádek pod výsledkem uvádí
  pole, ve kterém se text našel.
- Tlačítko **Pole** na panelu nástrojů zúží seznam podle hodnot vlastních
  polí. Vyberte pole, porovnání a hodnotu a klikněte na **Přidat podmínku**.
  Každá podmínka je v nabídce uvedena s tlačítkem pro odebrání a položka musí
  splnit všechny. Seznam přijme nejvýše 20 podmínek.
- **Seřadit podle** nabízí vlastní pole za vestavěnými způsoby řazení. Prvním
  výběrem pole podle něj seřadíte, dalším výběrem pořadí obrátíte. Položky bez
  hodnoty jsou v obou směrech na konci. Podle polí typu dlouhý text a
  **Odkaz na položku** řadit nelze.
- V zobrazení **Seznam** zvolte **Sloupce** a zobrazte až čtyři vlastní pole.
  Na širokých obrazovkách se jedno nebo dvě pole vejdou vedle položky. Při
  více polích nebo menším prostoru se jejich popisky a hodnoty zobrazí pod
  každou položkou. Volba se ukládá v tomto zařízení pro každou skupinu zvlášť
  a platí i uvnitř oblastí.

Porovnání, která pole nabízí, závisí na jeho typu:

| Typ | Porovnání |
| --- | --- |
| **Text**, **Dlouhý text**, **Webová adresa** | obsahuje, je, má hodnotu, nemá hodnotu |
| **Číslo**, **Částka**, **Datum** | je, je alespoň, je nejvýše, má hodnotu, nemá hodnotu |
| **Ano/ne** | je (ano, nebo ne), má hodnotu, nemá hodnotu |
| **Výběr** | je jedno z, má hodnotu, nemá hodnotu |
| **Odkaz na položku** | má hodnotu, nemá hodnotu |

„Je“ a „obsahuje“ nerozlišují velká a malá písmena. Porovnání u částky bere
v úvahu jen částku, bez ohledu na měnu. Chcete-li najít rozsah, přidejte dvě
podmínky: „je alespoň“ a „je nejvýše“.

„Nemá hodnotu“ není totéž co nula nebo „Ne“: číselné pole s hodnotou 0 hodnotu
má a „je 0“ ho najde.

Podmínky a řazení jsou součástí URL stránky a
[uloženého pohledu](../items/#saved-views). Když pohled nebo odkaz obsahuje
pole, které bylo mezitím smazáno, podmínka se stále uplatní, ale nevyhoví jí
žádná položka. V nabídce **Pole** a na stránce **Uložené pohledy** je taková
podmínka označena jako **Smazané pole**, takže ji můžete odebrat.

## Vlastní pole při skenování pomocí AI {#custom-fields-read-by-ai}

Když funkce [Vyplnit pomocí AI](../files-and-photos/#scan-an-item-from-a-photo-or-pdf-with-ai)
čte fotku nebo dokument, může vyplnit také až 25 vlastních polí vaší skupiny.
Pole typu **Částka** a **Odkaz na položku** se nevyplňují. Přečtené hodnoty se
objeví v seznamu ke kontrole pod názvem pole a vyplní se jen ty, které
necháte zaškrtnuté.

Dávka [souborů přidaných ke skenování pomocí AI](../items/#add-items-from-files)
čte stejná pole u každého produktu. Hodnoty jsou na stránce kontroly uvedeny za
poli položky pod **N použitých údajů** a každý koncept dostane ty, které
necháte zaškrtnuté. Hodnota, kterou pole nemůže obsahovat, například datum,
které neexistuje, se neuvádí. Stejně tak se neuvádí hodnota pole, které bylo
po skenování smazáno, ani možnost, která byla mezitím z pole odebrána, a žádný
koncept ji nedostane.

## Vlastní pole v sestavách a zálohách {#custom-fields-in-reports-and-backups}

[Pojistná zpráva](../reports/) o jedné položce uvádí v části
**Podrobnosti položky** vlastní pole, ve kterých má položka hodnotu.

Záloha obsahuje vlastní pole skupiny a hodnoty každé položky. Při obnovení se
přiřadí k polím skupiny, do které se obnovuje (viz
[Zálohování a obnovení](../backup-and-restore/#custom-fields)).
