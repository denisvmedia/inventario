---
title: Prodejci
description: Evidujte obchody a lidi, od kterých jste položky koupili, a zobrazte vše, co jste u jednoho z nich koupili.
sourceHash: "acb3857032a3e0e627aeffc9e6bd6358d741e702"
---

**Prodejce** je obchod nebo člověk, od kterého vaše skupina nakupuje:
„Železářství“, internetový obchod nebo soused, který vám prodal kolo. U každé
položky můžete uvést prodejce, u kterého jste ji koupili. U prodejce pak máte
na jednom místě jeho web a kontakt i seznam všech položek, které jste u něj
koupili. To se hodí, když k záruční reklamaci nebo vrácení zboží potřebujete
účtenku.

Prodejci patří ke skupině, stejně jako [štítky](../tags/). Všichni členové
skupiny vidí stejné prodejce a členové, kteří smějí upravovat položky, mohou
prodejce přidávat, upravovat a mazat (viz [Skupiny a sdílení](../groups-and-sharing/)).

## Otevření stránky Prodejci {#open-the-sellers-page}

Klikněte na **Prodejci** v sekci **Katalog** na postranním panelu (pokud je
sekce sbalená, rozbalte ji kliknutím na **Katalog**), nebo vyhledejte
„Prodejci“ v okně hledání v horní části každé stránky.

Každý řádek ukazuje název prodejce, doménu jeho webu (odkaz, který web otevře),
počet položek koupených u něj a kontakt a poznámku, pokud jsou vyplněné. Do
počtu se započítávají koncepty i položky, které se už nepoužívají (prodané,
ztracené a podobně), a nezapočítávají se položky v [Koši](../trash/).

Když píšete do pole hledání, zůstanou jen prodejci, jejichž název obsahuje
zadaný text. Na velikosti písmen ani na nadbytečných mezerách nezáleží.

![Stránka Prodejci se čtyřmi prodejci, jejich weby, počty položek, kontakty a poznámkami](../../../assets/screenshots/sellers.png)

## Přidání prodejce {#add-a-seller}

1. Klikněte na **Nový prodejce**.
2. Vyplňte pole:

   | Pole | Poznámky |
   | --- | --- |
   | **Název** * | Nejvýše 100 znaků. Každý název lze ve skupině použít jen jednou: „železářství novák“ a „Železářství  Novák“ se počítají jako tentýž název. |
   | **Web** | Celá webová adresa začínající `http://` nebo `https://`. |
   | **Kontakt** | Telefonní číslo, e-mail nebo adresa. Nejvýše 500 znaků. |
   | **Poznámka** | Cokoli užitečného, například zákaznické číslo nebo otevírací doba. Nejvýše 2000 znaků. |

3. Klikněte na **Vytvořit prodejce**.

Prodejce můžete přidat i při vyplňování položky, aniž byste opustili formulář
(viz [Uvedení prodejce u položky](#name-the-seller-of-an-item)).

## Uvedení prodejce u položky {#name-the-seller-of-an-item}

Výběr **Prodejce** najdete v kroku **Nákup** při přidávání položky a v sekci
**Nákup** při její úpravě.

1. Otevřete výběr a zvolte prodejce své skupiny.
2. Pokud tam prodejce ještě není, zvolte **Nový prodejce** na konci seznamu.
   Nad formulářem se otevře stejný dialog jako na stránce Prodejci. Jakmile
   prodejce vytvoříte, bude vybraný a to, co jste zadali do formuláře položky,
   zůstane beze změny.
3. Chcete-li prodejce od položky odebrat, klikněte nad výběrem na
   **Vymazat prodejce**.

Pokud je název, který zadáte pro nového prodejce, už obsazený, například
proto, že jiný člen tohoto prodejce před chvílí přidal, dialog vás na to
upozorní a nabídne **Použít {název}**, abyste místo toho vybrali existujícího
prodejce.

Pokud jiný člen prodejce smaže, zatímco ho máte vybraného, výběr ukáže, že byl
prodejce smazán. Před uložením vyberte jiného prodejce, nebo výběr vymažte.

Stránka položky ukazuje prodejce v části **Podrobnosti** vedle data nákupu.
Název prodejce odkazuje na seznam položek, které jste u něj koupili.

### Prodejci při skenování pomocí AI {#sellers-read-by-ai}

Když funkce [Vyplnit pomocí AI](../files-and-photos/#scan-an-item-from-a-photo-or-pdf-with-ai)
čte účtenku nebo fakturu, přečte i název prodejce a **Prodejce** je jedním
z řádků v kroku **Zkontrolujte rozpoznané údaje**:

- Pokud má vaše skupina prodejce s tímto názvem, položka ho uvede.
- Pokud ne, Inventario samo nic nevytvoří. Krok **Nákup** ukáže název, který
  sken přečetl, s tlačítkem **Vytvořit prodejce**, které otevře dialog
  s předvyplněným názvem. Pokud mezitím prodejce s tímto názvem vznikl,
  tlačítko místo toho nabídne jeho použití. Když položku uložíte z jiného
  kroku dřív, než jste krok **Nákup** viděli, otevře se nejdřív **Nákup**;
  chcete-li položku ponechat bez prodejce, uložte ji znovu.

[Přidání položek ze souborů](../items/#add-items-from-files) funguje stejně:
koncept vytvořený z účtenky uvede prodejce vaší skupiny s tímto názvem, nebo
ukáže název v kroku **Nákup** konceptu s tlačítkem **Vytvořit prodejce**.

Když koncept položky vytváříte na veřejné úvodní stránce, ještě než máte účet
a skupinu, žádní prodejci zatím neexistují: sken místo toho přidá řádek
„Prodejce: …“ do **Poznámek** položky.

## Vše, co jste u prodejce koupili {#see-everything-bought-from-a-seller}

Klikněte na název prodejce na stránce Prodejci nebo na stránce položky.
Otevře se stránka **Všechny položky** s nastaveným filtrem prodejce
a zobrazenými neaktivními položkami, takže seznam obsahuje stejné položky,
jaké zahrnuje počet.

Na stránce **Všechny položky** filtruje nabídka **Prodejce** na panelu
nástrojů podle jednoho nebo více prodejců; zobrazí se každá položka koupená
u kteréhokoli z nich. Nabídka se objeví, jakmile má vaše skupina aspoň jednoho
prodejce. Viz [Položky](../items/#the-all-items-page-search-filter-sort).

## Úprava nebo smazání prodejce {#edit-or-delete-a-seller}

Najeďte myší na řádek na stránce Prodejci a ikonou tužky prodejce upravte,
nebo ho ikonou koše smažte.

Smazání prodejce nelze vrátit zpět. Potvrzení uvádí, u kolika položek je
prodejce uvedený. Samotné položky zůstanou, jen už nebudou mít prodejce; to
platí i pro položky v Koši. Odkaz na položky smazaného prodejce otevře prázdný
seznam a v nabídce **Prodejce** bude **Smazaný prodejce**, abyste mohli filtr
zrušit.

## Prodejci v sestavách a zálohách {#sellers-in-reports-and-backups}

[Pojistná zpráva](../reports/) ukazuje prodejce každé položky pod datem
nákupu.

Záloha obsahuje prodejce skupiny a obnovení propojí každou položku
s prodejcem stejného názvu; prodejce, které skupina nemá, vytvoří (viz
[Zálohování a obnovení](../backup-and-restore/#sellers)).
