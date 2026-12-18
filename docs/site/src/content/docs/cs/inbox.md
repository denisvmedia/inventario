---
title: Schránka
description: Najděte rozpracované koncepty, položky a dávky souborů a každou z nich dokončete nebo vyřiďte.
sourceHash: "9a35380ca21fb786cb4e18cb92d8ecc685e1a900"
---

Položky se často přidávají ve spěchu: koncept uložený v telefonu, položka
označená jako koncept k pozdější kontrole, hromada účtenek přidaných ze
souborů. **Schránka** shromažďuje tuto nedokončenou práci v jednom seznamu.
Každý řádek uvádí, proč tam je, a nabízí krok, který jej vyřídí.

Stránku **Schránka** otevřete z prvního řádku části **Sledování** na
postranním panelu. Číslo vedle ní udává, kolik záznamů ve skupině vyžaduje pozornost.
Když je co kontrolovat, zobrazí se **Schránka** tučně i s počtem. Do schránky
se dostanete také ze dvou dalších stránek.

- **Sestavy a analýzy** ukazují kartu **Vyžaduje pozornost** se stejným číslem
  a jeho složením, například „2 koncepty k dokončení · 1 položka ke kontrole ·
  1 dávka souborů k dokončení“. Kliknutím na ni otevřete schránku.
- Stránka **Všechny položky** ukazuje řádek s koncepty a položkami ke kontrole
  a tlačítko **Otevřít schránku**. Dávky souborů vynechává, protože je stránka
  uvádí ve vlastní kartě **Přidáno ze souborů**.

Karta, řádek i číslo jsou skryté, dokud nemají co zobrazit. Pokud se číslo
nepodaří načíst, karta přehledu to uvede a nabídne **Zkusit znovu** a **Otevřít
schránku**.

![Schránka se třemi položkami ke kontrole a samostatnou kontrolou položek bez štítků](../../../assets/screenshots/inbox.png)

## Co je ve schránce {#what-is-in-the-inbox}

| Důvod | Co to je | Co to vyřídí |
| --- | --- | --- |
| **Koncept** | [Koncept nové položky](../items/#drafts-of-a-new-item), který je uložený, ale ještě nebyl přidán jako položka, nebo koncept vytvořený z [dokumentu, který poslal jiný systém](../documents-from-other-systems/). | **Pokračovat** a přidat položku, nebo **Zahodit**. |
| **Označeno jako koncept** | Položka se zapnutým přepínačem **Uložit jako koncept** (viz [Koncepty existující položky](../items/#drafts-of-an-existing-item)). | **Označit jako zkontrolovanou**. |
| **Přidáno ze souborů** | Dávka souborů, které jste [přidali ze souborů](../items/#add-items-from-files) a která není dokončená: některý soubor čeká na sken nebo jej nešlo přečíst, nebo produkt čeká na vaše rozhodnutí či na svůj koncept. | **Zkontrolovat** dávku a vytvořit koncepty, zopakovat soubory, které selhaly, nebo dávku odebrat. |

Karty nad seznamem ukazují všechny řádky, jen **Koncepty**, jen **Ke
kontrole** nebo jen dávky **Ze souborů**, každou s počtem. Číslo na
postranním panelu počítá každý záznam jednou, i když je uvedený z více než
jednoho důvodu.

Nejdřív jsou nejnovější koncepty, potom položky a nakonec dávky souborů, vždy
od nejnovějších. Dlouhá schránka je rozdělená na stránky po 50 řádcích.

## Dokončení konceptu {#finish-a-draft}

- **Pokračovat** otevře koncept v dialogu **Přidat položku** nad schránkou,
  s jeho hodnotami a soubory. Dialog se otevře na prvním kroku, který ještě
  vyžaduje vstup: na kroku s polem k opravě, kde je toto pole označené, jinak
  na kroku za posledním krokem, ve kterém má koncept hodnoty. Předchozí kroky
  jsou na jedno kliknutí na liště kroků nebo tlačítkem **Zpět**. Koncept
  dokončíte přidáním položky; pak ze schránky zmizí. Když dialog zavřete,
  vrátíte se do schránky a koncept zůstane beze změny. Soubory konceptu jsou
  v kroku **Soubory**, kde můžete změnit jejich názvy a štítky, například ty,
  které jim dal sken (viz [Soubory](../items/#files)).
- **Zahodit** po potvrzení koncept smaže. Jeho soubory, které nic jiného
  nepoužívá, se přesunou do [Koše](../trash/).

Jak se koncepty ukládají a sdílejí mezi zařízeními, popisuje část
[Uložit jako koncept](../items/#save-as-draft).

Koncept, který poslal jiný systém, například Paperless-ngx, to uvádí na svém
řádku, třeba **Z Paperless-ngx**, a pokud systém poslal adresu dokumentu,
odkazuje na něj. Viz [Dokumenty z jiných systémů](../documents-from-other-systems/).

## Kontrola položky {#review-an-item}

Položka označená jako koncept je už uložená. Kliknutím na její název si
zkontrolujete údaje v bočním panelu nad schránkou. Najdete ji také na stránce
**Všechny položky** s volbou **Zobrazit skryté položky**. Odtud nebo ze
stránky, která se otevře po uložení vaší první položky, ponechá tlačítko
**Označit jako zkontrolovanou** nahoře tuto položku otevřenou.

**Označit jako zkontrolovanou** vypne u položky přepínač **Uložit jako
koncept** a položka ze schránky zmizí. Zpráva v dolní části obrazovky má
tlačítko **Zpět**, které ji znovu označí jako koncept.

Aby šlo položku označit jako zkontrolovanou, musí být úplná: pokud něco chybí,
například cena v jiné měně bez částky v měně skupiny, položka zůstane ve
schránce a zpráva uvede, co opravit, s tlačítkem **Otevřít položku**. Neznámé
datum nákupu nebo cena nevadí: zkontrolovaná položka je může mít dál neznámé
a kvůli nim se do schránky nevrátí.

## Postupná kontrola položek {#review-the-items-one-by-one}

**Kontrolovat postupně** v horní části schránky otevře první položku ke
kontrole v bočním panelu nad schránkou. Položka otevřená ze schránky ukazuje
lištu kontroly s jejím pořadím v seznamu, například „Položka 1 z 4 ke
kontrole“:

- **Označit jako zkontrolovanou** označí položku jako zkontrolovanou, stejně
  jako na řádku schránky, a otevře další položku, která na kontrolu ještě
  čeká. Po poslední položce se vrátíte do schránky.
- **Přeskočit** otevře další položku a tuto ponechá ve schránce.

![Položka otevřená přes Kontrolovat postupně s lištou kontroly, která ukazuje pořadí, Přeskočit a Označit jako zkontrolovanou](../../../assets/screenshots/inbox-review-bar.png)

Pole upravíte přímo na místě tužkou vedle něj. Než zvolíte **Označit jako
zkontrolovanou**, změnu uložte nebo zrušte. Kontrola aktualizuje údaj
**Naposledy upraveno** a zruší označení konceptu. Pokud otevřete pole, dialog
nebo potvrzení dřív, než se načte další položka, zůstanete u aktuální
položky.

Pro delší úpravu zvolte **Zobrazit všechny podrobnosti** a pak **Upravit**.
Po uložení se vrátíte na stránku této položky, takže můžete v kontrole
pokračovat. Když zvolíte **Upravit** přímo v Rychlém náhledu, vrátíte se po
uložení do schránky. Kontrolu ukončíte zavřením Rychlého náhledu nebo volbou
**Zpět do schránky** na celé stránce.

## Dokončení dávky souborů {#finish-a-batch-of-files}

Řádek dávky ukazuje, kolik souborů dávka má, její stav (**Skenuje se**, **Ke
kontrole** nebo **Hotovo**), kdy byla přidána a jak daleko se dostala,
například „naskenováno 1 z 3“ nebo „2 produkty ke kontrole“. Během skenování
jejích souborů se řádek aktualizuje sám.

- **Zkontrolovat** otevře stránku kontroly dávky (viz
  [Kontrola dávky](../items/#review-a-batch)), kde si ponecháte požadované
  produkty a vytvoříte jejich koncepty. Tlačítko má text **Otevřít**, dokud se
  soubory ještě skenují, u dávky, ve které zbývá jen soubor, který nešlo
  přečíst, a pro členy, kteří mohou jen prohlížet.
- Tlačítko koše po potvrzení dávku odebere. Koncepty, které z ní vznikly,
  zůstanou; její soubory, které nic jiného nepoužívá, se přesunou do
  [Koše](../trash/). Dávku nelze odebrat, dokud se její soubory skenují.

Dávka ze schránky zmizí, jakmile je každý soubor naskenovaný a každý produkt
má koncept nebo je vynechaný. Soubor, který nešlo přečíst, drží dávku ve
schránce, dokud jej nezopakujete tlačítkem **Zopakovat nedokončené** na
stránce kontroly nebo dávku neodeberete, aby se na neúspěšný sken
nezapomnělo.

## Chybějící údaje {#missing-details}

Položka, které chybí nějaký údaj, není nedokončená, takže není ve schránce ani
v jejím počtu. Část **Chybějící údaje** pod seznamem ukazuje, kolika položkám
chybí který údaj, a otevře stránku **Všechny položky** s odpovídajícím
filtrem. Řádek zmizí, když opravíte poslední odpovídající položku. Celá část
zmizí, když jsou všechny tyto kontroly v pořádku. U kontroly, která selhala,
je k dispozici **Zkusit znovu**.

- **Položky bez umístění** zapne filtr **Bez umístění**.
- **Položky bez fotografie**, **Položky bez kupní ceny** a **Položky bez data
  nákupu** zapnou odpovídající volbu filtru **Chybí**.
- **Položky bez štítků** ukáže položky bez štítků.

Počty zahrnují položky, které stránka **Všechny položky** ukazuje ve výchozím
stavu: používané položky, které nejsou označené jako koncept. Položky označené
jako koncept jsou místo toho v seznamu schránky. Neznámá kupní cena nebo datum
se počítají jako chybějící i poté, co jste položku s neznámou hodnotou
zkontrolovali: kontrola říká, že je položka hotová, a tyto seznamy zůstávají
k dispozici pro údaje, které byste ještě mohli chtít doplnit. Cena 0 je také
cena.

Kterýkoli z těchto seznamů si můžete [uložit jako pohled](../items/#saved-views)
a mít jej na jedno kliknutí.

## Kdo co může {#who-can-do-what}

Všichni ve skupině vidí stejnou schránku. Členové s rolí **Pozorovatel** vidí
řádky, ale nemohou v nich pokračovat, zahodit je, zkontrolovat je ani odebrat
dávku a nemají lištu kontroly. Dávku si mohou otevřít a prohlédnout.
