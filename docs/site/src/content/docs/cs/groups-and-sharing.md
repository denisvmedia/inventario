---
title: Skupiny a sdílení
description: Veďte oddělené inventáře ve skupinách, nastavte každé z nich měnu a pozvěte další lidi se správnou rolí.
sourceHash: "7483c91f9fe346666d1f35e82eb0d787b3531bcc"
---

Inventario uspořádává vše, co evidujete, do **skupin**. Skupina je úplný, samostatný inventář: má vlastní [umístění a oblasti](../locations-and-areas/), [položky](../items/), [soubory](../files-and-photos/), [štítky](../tags/), [prodejce](../sellers/), [typy položek](../item-types/) a [zálohy](../backup-and-restore/). Můžete patřit do několika skupin najednou (domácnost, rekreační byt, malá firma), kdykoli mezi nimi přepínat a do kterékoli skupiny pozvat další lidi s rolí, která určuje, co mohou dělat.

![Stránka Členové se seznamem členů, kartou oprávnění rolí a statistikami členů](../../../assets/screenshots/members.png)

## Co je skupina {#what-a-group-is}

Každou skupinu si představte jako samostatný inventář, který se s ostatními nemísí. Položky, umístění, soubory a štítky patří vždy do jedné skupiny a přepnutím skupiny se změní celé zobrazení aplikace. Lidé, které do skupiny pozvete, vidí jen data této skupiny, nikdy vaše ostatní skupiny.

Položku můžete přesunout z jedné své skupiny do jiné i s jejími soubory a historií: viz [Přesun položky do jiné skupiny](../items/#move-an-item-to-another-group).

Postranní panel vždy ukazuje, ve které skupině právě pracujete. Pokud zatím nepatříte do žádné skupiny, například jako první správce nového serveru, otevře aplikace uvítací stránku, která vás vyzve k vytvoření skupiny.

## Vytvoření skupiny {#create-a-group}

Chcete-li po registraci nastavit první skupinu, klikněte na uvítací stránce na
**Vytvořit skupinu**. Pokud jste začali přidávat položku ještě před
přihlášením, formulář se otevře automaticky s navrženým názvem a měnou.
Zkontrolujte název, měnu a typ inventáře popsané níže a klikněte na
**Vytvořit skupinu**. [Uložení položky pak dokončíte](../getting-started/#set-up-your-first-group),
aniž byste museli znovu zadávat její údaje.

Chcete-li vytvořit další skupinu nebo při nastavení zvolit ikonu, použijte postranní panel.

1. Otevřete výběr skupiny v horní části postranního panelu (ukazuje název aktuální skupiny a počet členů).
2. Zvolte **Vytvořit novou skupinu**.
3. Na stránce **Vytvořit novou skupinu** vyplňte:
   - **Název skupiny**: například „Hlavní bydliště“.
   - **Ikona**: nepovinná; vyberte něco, podle čeho skupinu na postranním panelu snáze poznáte.
   - **Měna skupiny**: měna, ve které se evidují ceny tohoto inventáře (viz [Měna skupiny](#the-group-currency)).
   - **K čemu skupina slouží?** Zvolte **Domácnost** (výchozí) nebo **Sbírka**. Skupina typu **Sbírka** začíná se [sadou Sbírka](#add-the-collection-set) typů položek a vlastních polí a se [skrytou](#hide-sections-the-group-doesnt-use) sekcí **Záruky**. Obojí můžete později změnit v nastavení skupiny.
4. Klikněte na **Vytvořit skupinu**. Nová skupina se hned otevře a stane se vaší aktivní skupinou. Pokud je to vaše první skupina, spustí se [prohlídka produktu](../getting-started/) a provede vás postranním panelem.

Pokud se skupina vytvoří, ale sadu Sbírka se nepodařilo přidat, zobrazí se o tom zpráva. Skupina existuje; sadu doplníte tak, že otevřete **Nastavení skupiny → Sekce** a kliknete na **Přidat sadu**, případně na **Přidat, co chybí**, pokud už část sady ve skupině je.

## Měna skupiny {#the-group-currency}

Každá skupina má jednu **měnu skupiny**, ve které se zobrazují všechny ceny jejích položek a součty. Zvolíte ji při vytváření skupiny pomocí třípísmenného kódu ISO (například **USD**, **EUR** nebo **CZK**).

:::caution[Nastavuje se jednou, při vytvoření]
Měna skupiny se určí při vytvoření skupiny. Pozdější změna vyžaduje nástroj pro migraci měny v **Nastavení skupiny → Informace**, který přecení všechny položky ve skupině podle směnného kurzu, který zadáte. Nástroj je k dispozici jen tehdy, když ho provozovatel vašeho serveru zapnul; pokud je vypnutý, uvidíte o tom poznámku.
:::

Během migrace nelze položky skupiny měnit. Přidání, úprava nebo smazání položky, obnovení položky z Koše, změna slugu štítku položky nebo jeho smazání a spuštění obnovení ze zálohy skončí zprávou **Uzamčeno po dobu běhu migrace měny.** Zkuste to znovu, až migrace skončí. Popisek a barvu štítku položky lze měnit i nadále a štítků souborů ani souborů se migrace netýká.

Jakmile migrace měny skupiny začne, je v **Nastavení skupiny → Informace** odkaz na migrace skupiny: posledních deset, od nejnovější, každá s měnami, kurzem a stavem. Migrace ze seznamu zmizí 90 dní po svém skončení, pokud provozovatel vašeho serveru nenastavil jinou dobu.

## Přepnutí aktivní skupiny {#switch-the-active-group}

Aktivní skupina určuje, co vám celá aplikace zobrazuje.

Na úzké obrazovce najdete výběr skupiny a svou roli pod nadpisem stránky. Dlouhý název skupiny si celý přečtete po otevření výběru. Tlačítka hustoty a motivu jsou na stejném řádku.

1. Otevřete výběr skupiny v horní části postranního panelu nebo výběr s názvem skupiny v horní liště.
2. Vyberte ze seznamu požadovanou skupinu. Zatržítko ukazuje, která skupina je právě aktivní.

Aplikace se na tuto skupinu okamžitě přepne a skupina se stane vaší výchozí skupinou: při příštím přihlášení se v ní ocitnete, ať se přihlásíte v kterémkoli zařízení. Výchozí skupinu můžete zvolit také ve svém [profilu](../settings-and-account/#your-profile).

Vedle výběru v horní liště ukazuje odznak vaši roli v aktivní skupině (Pozorovatel, Uživatel, Správce nebo Vlastník), stejný odznak, jaký zobrazuje stránka **Členové**. Co která role může, vysvětluje část [Členové a role](#members-and-roles).

:::tip
Můžete mít otevřené dvě karty prohlížeče se dvěma různými skupinami; zůstávají na sobě nezávislé. Výběr skupiny v horní části postranního panelu má také zkratky k **Nastavení skupiny** (pro aktuální skupinu) a **Vytvořit novou skupinu**. Výběr v horní liště obsahuje jen seznam vašich skupin.
:::

## Skrytí sekcí, které skupina nepoužívá {#hide-sections-the-group-doesnt-use}

Ne každý inventář potřebuje všechny části Inventaria: skupina pro sbírku knih například nemá žádné záruky, které by bylo třeba hlídat. Správce nebo vlastník může tyto sekce skrýt pro všechny ve skupině:

| Sekce | Co skrytí odstraní |
| --- | --- |
| **Záruky** | Stránku **Záruky**, karty záruk v **Sestavách a analýzách**, počty záruk na stránkách oblastí a umístění, krok **Záruka** ve formuláři položky a e-maily s připomínkami záruk. |
| **Údržba a opravy** | Stránky **Údržba** a **V servisu**, přidávání plánů údržby a odesílání položek do servisu a e-maily s připomínkami údržby. |
| **Výpůjčky** | Stránku **Zapůjčeno**, zapůjčení položky a e-maily s připomínkami zápůjček. |
| **Nadcházející** | Stránku **Nadcházející**. |

Skrytí nebo opětovné zobrazení sekce:

1. Otevřete výběr skupiny, zvolte **Nastavení skupiny** a pak otevřete sekci **Sekce**.
2. Vypnutím přepínače sekci skryjete, zapnutím ji zobrazíte. Změna platí okamžitě pro všechny členy.

Členové s rolí **Uživatel** nebo **Pozorovatel** vidí stejné přepínače, ale nemohou je měnit.

Skrytím sekce se její data nemažou. Položka, která už má datum záruky, zápůjčku nebo plán údržby, je na své stránce dál zobrazuje a formulář položky si u položky se zárukou ponechá krok **Záruka**. Zápůjčku můžete dál označit jako vrácenou a úkol jako hotový; novou zápůjčku, plán nebo servisní návštěvu ale nezačnete, dokud se sekce znovu nezobrazí. Dokud je sekce skrytá, její e-maily s připomínkami se neposílají a [týdenní souhrn](../settings-and-account/#weekly-digest) vynechává její řádky. Když sekci znovu zobrazíte, připomínky navážou podle termínů platných v té chvíli, jak popisuje část [E-maily s připomínkami](../warranties-loans-maintenance/#reminder-emails).

Odkaz nebo záložka na skrytou stránku otevře upozornění, že je sekce skrytá, s odkazem na nastavení skupiny.

## Volba skenování pomocí AI pro skupinu {#choose-the-groups-ai-scanning}

Skenování pomocí AI čte fotky a účtenky ve formuláři položky a v dávkách přidaných ze souborů. Ve výchozím stavu skupina používá nastavení své organizace. Pokud to organizace dovoluje, může správce nebo vlastník dát skupině vlastní nastavení:

1. Otevřete výběr skupiny, zvolte **Nastavení skupiny** a pak otevřete sekci **AI**.
2. Zvolte režim:
   - **Použít nastavení organizace**: to, co používá organizace.
   - **Použít vlastní poskytovatele skupiny**: přidejte jednoho nebo více poskytovatelů (Anthropic nebo OpenAI), každého s jeho API klíčem, modelem, volitelným endpointem a volitelnou úrovní úsilí (effort). Sken je zkouší shora dolů, a když poskytovatel selže, přejde na dalšího. **Otestovat** pošle přes poskytovatele malý obrázek a **Načíst modely** vypíše modely, které může jeho klíč používat.
   - **Vypnuto**: v této skupině žádné skenování pomocí AI. Formulář položky to uvádí.
3. Klikněte na **Uložit**.

API klíče se ukládají šifrovaně a už se nikdy znovu nezobrazí; zobrazují se jen jejich poslední čtyři znaky. Sekce je viditelná jen pro správce a vlastníky.

Pokud organizace skupinám volbu nedovoluje, sekce to uvádí a skupina používá nastavení organizace. Správce serveru Inventario to povoluje na kartě **AI** organizace v back office. Vlastní nastavení skupiny se při odebrání tohoto oprávnění zachová a znovu začne platit, jakmile je oprávnění opět uděleno.

Když je dostupný poskytovatel AI, volba **Skenovat dokumenty z jiných systémů**
mu umožní zpracovat podporované přílohy. Přepínač je ve výchozím stavu vypnutý
a platí pro nově doručené dokumenty. Po vypnutí se už zařazené dokumenty
zpracují. Záloha toto nastavení neobsahuje, takže je v nově založené skupině
po obnovení vypnuté. Viz [Skenování doručených dokumentů](../documents-from-other-systems/#scan-delivered-documents).

![Sekce AI v nastavení skupiny s přepínačem skenování doručených dokumentů](../../../assets/screenshots/group-delivered-document-scan.png)

## Nastavení doručování dokumentů {#set-up-document-delivery}

Členové, kteří mohou přidávat položky, mohou v části **Nastavení skupiny →
Dokumenty z jiných systémů** nastavit doručování z Paperless-ngx. Najdou tam
token pro tuto skupinu, hodnoty webhooku ke zkopírování a poslední použití
svých tokenů. Viz [Nastavení](../documents-from-other-systems/#set-it-up).

## Přidání sady Sbírka {#add-the-collection-set}

**Sada Sbírka** se hodí pro skupinu, ve které vedete sbírku. Jejím přidáním se vytvoří tyto [typy položek](../item-types/):

**Art**, **Books**, **Coins**, **Stamps**, **Records**, **Watches** a **Cards**

a tato [vlastní pole](../custom-fields/), z nichž každé je nabízeno u všech těchto typů:

| Pole | Typ |
| --- | --- |
| **Condition** | Výběr: Mint, Very good, Good, Fair, Poor |
| **Catalog reference** | Text, pro číslo Krause, Scott, Discogs, ISBN a podobně |
| **Edition or variant** | Text |
| **Signed** | Ano/ne |
| **Provenance** | Dlouhý text |
| **Certificate of authenticity** | Ano/ne |
| **Appraised value** | Částka |
| **Appraisal date** | Datum |

Pole **Sériové číslo**, které má každá položka, zůstává beze změny. Typy a pole se vytvoří s anglickými názvy; můžete je přejmenovat, změnit jim ikony nebo přidat možnosti stejně jako u kteréhokoli typu či pole, které jste vytvořili sami.

Přidání sady:

1. Otevřete výběr skupiny, zvolte **Nastavení skupiny** a pak otevřete sekci **Sekce**.
2. Na kartě **Sada Sbírka** klikněte na **Přidat sadu**.

Pokud už skupina má typ nebo pole s některým z těchto názvů, v jakékoli kombinaci velkých a malých písmen, sada použije ten existující, místo aby vytvořila druhý: takový typ dostane pole sady a takové pole se nabízí u typů sady. Opětovné přidání sady vytvoří jen to, co chybí. Pokud se tedy přidávání zastavilo v půli, například proto, že skupina dosáhla limitu [typů položek](../item-types/#add-a-type) nebo vlastních polí, karta ukazuje **Přidáno zčásti** a tlačítko **Přidat, co chybí** přidání dokončí. Dokud je skupina stále na tomto limitu, nedokáže chybějící části vytvořit ani **Přidat, co chybí**: nejprve smažte typy nebo pole, které skupina už nepotřebuje, a uvolněte tak místo. Karta ukazuje **Přidáno zčásti** také tehdy, když některé pole sady není nabízeno u všech jejích typů, například když skupina už všechny měla pod těmito názvy; **Přidat, co chybí** pak nabídne každé pole u každého typu.

Karta uvádí stav každého typu a pole: přidané sadou, vlastní typ či pole skupiny, nebo ve skupině není. Pokud jste některý typ nebo pole sady přejmenovali na název jiného, například **Coins** na **Stamps** po smazání **Stamps**, karta ukazuje tento název jako nepřidaný: zastupuje ho přejmenovaný typ či pole a přidání sady druhý se stejným názvem nevytvoří.

Sadu odeberete kliknutím na **Odebrat sadu** na stejné kartě. Potvrzovací dialog při otevření znovu zkontroluje skupinu a pak vypíše, co bude smazáno a co zůstane, i s důvodem:

- typ nebo pole, které skupina měla už před sadou; ty sada nikdy nemaže;
- typ, který mají položky nebo [koncepty](../items/#save-as-draft), nebo pole, ve kterém mají položky nebo koncepty hodnotu, a to včetně položek v [Koši](../trash/);
- poslední typ položek ve skupině, protože skupina si vždy jeden ponechá.

Odebrání smaže jen to, co potvrzovací dialog vypsal, a všechny položky ponechá beze změny. Pokud se něco ze seznamu začne používat dřív, než odebrání potvrdíte, například proto, že jiný člen dá tento typ položce nebo konceptu, zůstane to ve skupině a zpráva po odebrání to uvede. Sadu můžete později odebrat znovu: smaže pak to, co se mezitím přestalo používat.

Typ nebo pole, které skupina měla už před sadou, si ponechá to, co s ním sada propojila. Takový typ dál nabízí pole sady, která zůstala, a takové pole se dál nabízí u typů sady, které zůstaly, a u vlastních typů skupiny, se kterými ho sada propojila. Propojení zrušíte tak, že v dialogu pole zrušíte zaškrtnutí typu v části **Typy položek** (viz [Vlastní pole](../custom-fields/#offer-a-field-on-item-types)). Dokud jsou typy sady ve skupině, karta pak ukazuje **Přidáno zčásti** a **Přidat, co chybí** by propojení vrátilo.

Sadu může přidat nebo odebrat jen **Vlastník** nebo **Správce**. Ostatní členové vidí kartu bez tlačítek. Každé přidání a odebrání se zaznamená do auditního protokolu serveru i s tím, co vytvořilo nebo smazalo. Tento protokol mohou číst lidé, kteří server provozují; členové skupiny ho nevidí.

## Neúspěšné úlohy na pozadí {#failed-background-jobs}

Některé činnosti po spuštění běží na pozadí: export nebo obnovení ze zálohy, náhled nahrané fotky, skenování fotek a souborů, které [přidáte ze souborů](../items/#add-items-from-files) (dávky ve [Schránce](../inbox/)), nebo [dokumentu poslaného z jiného systému](../documents-from-other-systems/), migrace měny. Náhledy a skeny se automaticky zkoušejí několikrát. Když úloha selže definitivně, zastaví se a čeká, až se na ni někdo podívá. Vlastníci a správci tyto úlohy najdou v nastavení skupiny:

1. Otevřete výběr skupiny, zvolte **Nastavení skupiny** a pak otevřete sekci **Data a úložiště**.
2. Karta **Neúspěšné úlohy na pozadí** uvádí zastavené úlohy, od nejnovější, každou s jejím druhem, názvem, časem selhání, počtem pokusů a důvodem selhání.
3. Kliknutím na **Opakovat** vrátíte úlohu do fronty. Ze seznamu zmizí; pokud selže znovu, vrátí se. Totéž udělá opakování skenování z jeho dávky ve Schránce (**Zopakovat nedokončené**).

Obnovení ze zálohy a migraci měny nelze opakovat: obnovení už mohlo zapsat část zálohy a migrace proběhla se směnným kurzem, který jste tehdy potvrdili. Jejich řádek vám místo toho doporučí spustit nové [obnovení](../backup-and-restore/) nebo novou migraci měny a uvede, že neúspěšnou úlohu může ze seznamu odstranit provozovatel vašeho serveru. Neúspěšná migrace měny ze seznamu zmizí sama 90 dní po selhání, pokud provozovatel vašeho serveru nenastavil jinou dobu. Úloha, která selhává znovu a znovu, obvykle vyžaduje zásah provozovatele serveru, který vidí neúspěšné úlohy všech skupin.

Fotka, jejíž náhled definitivně selhal, si ponechá zástupný obrázek: dokud je úloha v seznamu, opětovné otevření fotky další pokus nespustí. Úlohy náhledů se po jednom dni uklidí; potom se náhled zkusí znovu, až se fotka příště zobrazí.

Členové s rolí **Uživatel** nebo **Pozorovatel** tuto kartu nevidí.

## Pozvání lidí e-mailem {#invite-people-by-email}

Lidi zvete ze stránky **Členové**. K odesílání pozvánek musíte být ve skupině **Vlastník** nebo **Správce**.

1. Otevřete stránku **Členové** v části **Skupina** na postranním panelu (pokud je část
   sbalená, rozbalte ji kliknutím na **Skupina**).
2. Klikněte na **Pozvat**.
3. V dialogu **Pozvat do skupiny …** zadejte do pole **E-mailová adresa** adresu dané osoby.
4. V poli **Role** zvolte **Pozorovatel**, **Uživatel** nebo **Správce** (nikoho nelze pozvat rovnou jako vlastníka; viz [Členové a role](#members-and-roles)).
5. Klikněte na **Odeslat pozvánku**. Pozvaný dostane e-mailem odkaz s pozvánkou.

### Odkazy s pozvánkou ke zkopírování {#copy-paste-invite-links}

Pokud chcete někomu předat odkaz sami, místo abyste ho posílali e-mailem, zvolte v dialogu pozvánky **Nebo místo toho vytvořte odkaz s pozvánkou ke zkopírování**. Inventario vytvoří odkaz, který můžete zkopírovat a sdílet, jak chcete: zprávou, v chatu nebo osobně. Kdokoli, kdo otevře platný odkaz, se jeho pomocí může připojit ke skupině s rolí, kterou jste zvolili.

## Členové a role {#members-and-roles}

Každý člen skupiny má jednu **roli**, která určuje, co může dělat. Stránka **Členové** ukazuje všechny ve skupině s jejich rolí a karta **Oprávnění rolí** jednotlivé role vysvětluje. Členové, kteří si nastavili [profilovou fotku](../settings-and-account/#profile-photo), se zobrazují s ní; ostatní se zobrazují se svými iniciálami.

| Role | Co může dělat |
| --- | --- |
| **Vlastník** | Plný přístup včetně smazání skupiny a všech dat. |
| **Správce** | Může spravovat členy, údaje skupiny, umístění a oblasti. |
| **Uživatel** | Může přidávat a odebírat položky (nikoli umístění nebo oblasti). |
| **Pozorovatel** | Může zobrazit všechny položky, ale nemůže provádět žádné změny. |

Kromě položek může **Uživatel** spravovat soubory, štítky, prodejce, typy položek a vlastní pole skupiny. Inventario skrývá akce, které role nemůže použít. Pozorovatel nevidí žádná tlačítka pro přidání, změnu nebo smazání položek, souborů, umístění, oblastí, štítků, prodejců, typů položek ani vlastních polí (tisk štítků funguje dál). Na stránce položky vidí pozorovatel zápůjčky, servisní záznamy, odkazy na spotřební materiál, plány údržby a připomínky položky bez tlačítek, která je zaznamenávají nebo mění; odkaz **Otevřít** u odkazu na spotřební materiál funguje dál. Uživatel nevidí žádná tlačítka pro přidání, změnu nebo smazání umístění a oblastí.

Skupina může mít více než jednoho vlastníka. Stránka **Členové** také nahoře ukazuje rychlé statistiky: **Členové** (celkem), **Správci a vlastníci** a **Čekající pozvánky**.

Každý člen včetně pozorovatelů si může ukládat osobní [uložené pohledy](../items/#saved-views) seznamu položek. Ke sdílení pohledu se skupinou je potřeba role **Uživatel** nebo vyšší a správci a vlastníci mohou měnit nebo mazat jakýkoli sdílený pohled. Sdílený pohled sdílí jen filtr: každý člen vidí položky, ke kterým má sám přístup. Sdílení nepřidá pohled nikomu na postranní panel ani do **Sestav a analýz**; o tom rozhoduje každý člen sám.

:::note
Pokud jste Uživatel nebo Pozorovatel, vidíte seznam členů, ale nevidíte ovládací prvky pro pozvání, změnu role ani odebrání; ty jsou vyhrazené správcům a vlastníkům.
:::

## Změna role člena {#change-a-members-role}

Musíte být **Vlastník** nebo **Správce**.

1. Otevřete stránku **Členové** v části **Skupina** na postranním panelu (pokud je část
   sbalená, rozbalte ji kliknutím na **Skupina**).
2. Najděte člena a otevřete jeho nabídku akcí (tlačítko **⋯** na jeho řádku).
3. V části **Změnit roli** vyberte novou roli.

Platí několik pravidel:

- Povýšit někoho na roli **Vlastník** nebo změnit roli jiného vlastníka mohou jen **vlastníci**. Správci mohou spravovat všechny kromě vlastníků.
- Svou vlastní roli v této nabídce změnit nemůžete.
- **Poslednímu vlastníkovi** nelze roli snížit. Nejprve povyšte na vlastníka někoho jiného, nebo místo toho [smažte skupinu](#delete-a-group). Aplikace to za vás zablokuje a vysvětlí proč.

## Správa čekajících pozvánek {#manage-pending-invites}

Pozvánky, které ještě nebyly přijaty, se zobrazují v části **Odkazy s pozvánkou** na stránce **Členové**, každá označená odznakem **Čeká na vyřízení**. Vlastníci a správci s nimi mohou pracovat přes nabídku **⋯** na řádku každé pozvánky:

- **Odeslat pozvánku znovu**: pošle e-mail s pozvánkou znovu (k dispozici u e-mailových pozvánek).
- **Kopírovat**: zkopíruje odkaz s pozvánkou, abyste ho mohli sdílet jinou cestou.
- **Zrušit**: zruší pozvánku. Odkaz přestane fungovat a pozvaný se jeho pomocí už ke skupině nepřipojí.

Pozvánky, které už byly použity, zrušit nelze.

## Opuštění skupiny {#leave-a-group}

Pokud už nechcete být součástí skupiny, můžete ji opustit.

1. Otevřete výběr skupiny, zvolte **Nastavení skupiny** a pak otevřete sekci **Členové**.
2. V panelu **Opustit skupinu** klikněte na **Opustit skupinu**.

Ztratíte přístup ke všem datům této skupiny, ale později vás mohou pozvat znovu.
Co se stane s vašimi pohledy, připomínkami a koncepty v této skupině, popisuje
část [Co po členovi zůstane](#what-a-member-leaves-behind).

:::caution[Poslední vlastník nemůže odejít]
Skupinu nemůžete opustit, pokud jste jejím **posledním vlastníkem**: skupina by zůstala bez nikoho, kdo by ji mohl spravovat. Nejprve povyšte na vlastníka jiného člena, nebo skupinu smažte. Pokud jste vůbec jediným členem, skupinu místo opuštění smažte.
:::

## Odebrání člena {#remove-a-member}

Vlastníci a správci mohou ze skupiny odebrat jiné lidi. Jiného vlastníka může odebrat jen vlastník.

1. Otevřete stránku **Členové** v části **Skupina** na postranním panelu (pokud je část
   sbalená, rozbalte ji kliknutím na **Skupina**).
2. Otevřete nabídku **⋯** na řádku člena a zvolte **Odebrat**.
3. Potvrďte v dialogu.

Dotyčný okamžitě ztratí přístup k datům skupiny a později ho můžete pozvat znovu. **Posledního vlastníka** odebrat nelze (nejprve povyšte někoho jiného) a na vašem vlastním řádku nabídka akci odebrání nenabízí; k tomu slouží [Opuštění skupiny](#leave-a-group).

### Co po členovi zůstane {#what-a-member-leaves-behind}

Když člen skupinu opustí nebo je odebrán, smaže se ve stejném okamžiku to, co
v ní bylo jeho osobní, a nevrátí se to, ani když je pozván znovu:

- jeho osobní [uložené pohledy](../items/#saved-views) a to, kde si zobrazoval
  pohledy na postranním panelu a v **Sestavách a analýzách**;
- jeho nastavení oznámení pro skupinu;
- [připomínky položek](../warranties-loans-maintenance/#item-reminders), které
  nastavil;
- [koncepty nových položek](../items/#drafts-of-a-new-item), které začal.
  Soubory uložené s konceptem zůstanou ve skupině jako samostatné soubory;
- dávky, které poslal do [Přidat položky ze souborů](../items/#add-items-from-files),
  i s jejich stránkami ke kontrole. Koncepty, které z dávky vytvořil, se smažou
  spolu s jeho ostatními koncepty a soubory zůstanou jako samostatné soubory;
- pozvánky, které poslal a které zatím nikdo nepřijal.

Jeho [API tokeny](../api-tokens/) omezené na tuto skupinu přestanou fungovat;
tokeny pro všechny jeho skupiny fungují dál pro ostatní skupiny.

Zůstane to, co používá zbytek skupiny: položky, soubory, místa, štítky,
prodejci, zápůjčky, záznamy historie a další záznamy, které člen přidal,
pohledy, které sdílel se skupinou (i to, kde si je zobrazují ostatní členové),
a koncepty vytvořené pro [dokumenty, které poslaly jiné systémy](../documents-from-other-systems/).

## Smazání skupiny {#delete-a-group}

Smazání skupiny je trvalé a odstraní **všechna** její umístění, položky, soubory a exporty. Může to udělat jen **Vlastník**.

![Stránka nastavení skupiny se sekcemi pro správu a nebezpečnou zónu](../../../assets/screenshots/group-settings.png)

1. Otevřete výběr skupiny, zvolte **Nastavení skupiny** a pak otevřete sekci **Správa**.
2. V části **Nebezpečná zóna** klikněte na **Smazat skupinu**.
3. V potvrzovacím dialogu zadejte **název skupiny** a své **aktuální heslo** a klikněte na **Trvale smazat**.

Název skupiny chrání před nechtěným kliknutím; heslo chrání před tím, aby skupinu smazal někdo, kdo zneužil vaši relaci.

Mazání začne, jakmile ho potvrdíte. Pokud jiný člen ve stejném okamžiku uloží nastavení skupiny, jeho změna se odmítne a mazání proběhne. Od té chvíle se ke skupině nikdo nepřipojí, ani s pozvánkou, kterou jste poslali dříve.

:::caution[Nelze vrátit zpět]
Smazanou skupinu nelze nijak obnovit. Pokud byste data mohli později potřebovat, nejprve vytvořte [zálohu](../backup-and-restore/). Smazaná skupina nebude v [exportu osobních dat](../settings-and-account/#download-my-data) žádného člena, takže členové, kteří chtějí vlastní kopii, by ji měli mít připravenou dřív, než skupinu smažete.
:::

## Související návody {#related-guides}

- [Umístění a oblasti](../locations-and-areas/): uspořádejte, kde věci ve skupině leží.
- [Nastavení a účet](../settings-and-account/): vaše osobní předvolby a profil.
- [Zálohování a obnovení](../backup-and-restore/): exportujte data skupiny před velkými změnami.
